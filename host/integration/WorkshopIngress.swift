import Foundation
import Combine
import CryptoKit
import Security
import Network

struct WorkshopDatasetBinding: Equatable, Sendable {
    let instanceID: UUID
    let widgetID: String
    let packageVersion: String
    let packageDigest: String
    let datasetID: String
    let schema: Data
    let maxRecords: Int
    var title: String? = nil
    var key: String { instanceID.uuidString + ":" + datasetID }
    func validate() throws {
        guard WorkshopPlatformStorage.validID(datasetID), WorkshopPlatformStorage.validDigest(packageDigest),
              (1...10_000).contains(maxRecords), schema.count <= 65_536 else {
            throw WorkshopPlatformError.invalid("数据集声明或存储额度无效。")
        }
        try JSONDecoder().decode(WorkshopPlatformRecordSchema.self, from: schema).validate()
    }
}

struct WorkshopIngressAppend: Sendable {
    let instanceID: UUID
    let datasetID: String
    let messageID: String
    let record: Data
    static func decodeHTTPBody(_ data: Data) throws -> Self {
        guard data.count <= 131_072,
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys) == ["instanceID", "datasetID", "messageID", "record"],
              let raw = object["instanceID"] as? String, let instance = UUID(uuidString: raw),
              let dataset = object["datasetID"] as? String, let message = object["messageID"] as? String,
              let record = object["record"] as? [String: Any] else {
            throw WorkshopPlatformError.invalid("追加请求格式无效。")
        }
        return Self(instanceID: instance, datasetID: dataset, messageID: message,
                    record: try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]))
    }
}

struct WorkshopIngressReceipt: Codable, Identifiable, Equatable, Sendable {
    var id: String { instanceID.uuidString + ":" + datasetID + ":" + messageID }
    let instanceID: UUID
    let datasetID: String
    let messageID: String
    let packageDigest: String
    let sequence: Int
    let receivedAt: Date
    let record: Data
    let fingerprint: String
    /// New commits carry a stable identity even after a clear and clock rollback.
    /// Synthesized decoding leaves this nil for legacy records without the key.
    var deliveryID: UUID? = UUID()
    var deliveredAt: Date? = nil
    var duplicate = false
}

/// Owns separate append-only datasets. This type never opens or edits a widget
/// state file; the host receives a post-commit callback and refreshes its context.
@MainActor final class WorkshopIngressStore: ObservableObject {
    typealias CommitDelivery = @MainActor (WorkshopIngressReceipt) async -> Bool
    static let maximumDatasetBytes = 4 * 1_024 * 1_024
    private struct Dataset: Codable { var version = 1; let instanceID: UUID; let datasetID: String; var records: [WorkshopIngressReceipt] }
    let directory: URL
    @Published private(set) var bindings: [WorkshopDatasetBinding] = []
    @Published private(set) var message: String?
    var onCommit: CommitDelivery?
    /// The host compares cached bindings with live ownership and package state.
    /// Revocation must not depend on a successful configuration reconciliation.
    var isBindingCurrent: ((WorkshopDatasetBinding) -> Bool)?
    private var delivering = Set<String>()

    init(directory: URL) { self.directory = directory }
    func configure(bindings values: [WorkshopDatasetBinding]) throws {
        guard values.count <= 512, Set(values.map(\.key)).count == values.count else {
            throw WorkshopPlatformError.invalid("数据集数量过多或身份重复。")
        }
        for value in values { try value.validate() }
        bindings = values
    }
    func binding(instanceID: UUID, datasetID: String) -> WorkshopDatasetBinding? {
        guard let binding = bindings.first(where: { $0.instanceID == instanceID && $0.datasetID == datasetID }),
              isBindingCurrent?(binding) ?? true else { return nil }
        return binding
    }
    func records(instanceID: UUID, datasetID: String) throws -> [WorkshopIngressReceipt] {
        guard binding(instanceID: instanceID, datasetID: datasetID) != nil else { throw WorkshopPlatformError.unauthorized }
        return try load(instanceID: instanceID, datasetID: datasetID).records
    }
    func exportDataset(instanceID: UUID, datasetID: String) throws -> Data {
        let formatter = ISO8601DateFormatter()
        let values = try load(instanceID: instanceID, datasetID: datasetID).records.map { receipt -> [String: Any] in
            var value: [String: Any] = ["messageID": receipt.messageID, "sequence": receipt.sequence,
                "receivedAt": formatter.string(from: receipt.receivedAt), "packageDigest": receipt.packageDigest,
                "record": try JSONSerialization.jsonObject(with: receipt.record)]
            if let delivered = receipt.deliveredAt { value["deliveredAt"] = formatter.string(from: delivered) }
            return value
        }
        let data = try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "instanceID": instanceID.uuidString,
            "datasetID": datasetID, "exportedAt": formatter.string(from: Date()), "records": values],
            options: [.sortedKeys])
        guard data.count <= Self.maximumDatasetBytes + 1_048_576 else {
            throw WorkshopPlatformError.storage("数据集导出超过大小限制，原数据保持不变。")
        }
        return data
    }
    /// Trusted host maintenance remains available without activating a widget.
    /// The caller owns user confirmation, token revocation and UI refresh.
    /// Atomic replacement preserves old bytes on write failure. An explicitly
    /// confirmed clear can also recover a corrupt dataset without running code.
    func clearDataset(instanceID: UUID, datasetID: String) throws {
        try persist(Dataset(instanceID: instanceID, datasetID: datasetID, records: []))
        message = nil
    }
    @discardableResult func append(_ request: WorkshopIngressAppend) async throws -> WorkshopIngressReceipt {
        guard let binding = binding(instanceID: request.instanceID, datasetID: request.datasetID),
              WorkshopPlatformStorage.validID(request.messageID) else { throw WorkshopPlatformError.unauthorized }
        let schema = try JSONDecoder().decode(WorkshopPlatformRecordSchema.self, from: binding.schema)
        try schema.validateRecord(request.record)
        let record = try WorkshopPlatformStorage.canonicalJSON(request.record, maximum: 65_536, objectOnly: true)
        let fingerprint = WorkshopPlatformStorage.digest(record)
        var dataset = try load(instanceID: request.instanceID, datasetID: request.datasetID)
        if let stored = dataset.records.first(where: { $0.messageID == request.messageID }) {
            guard stored.fingerprint == fingerprint else {
                throw WorkshopPlatformError.invalid("消息 ID 已用于其它记录，未覆盖原数据。")
            }
            await deliver(stored)
            var duplicate = try load(instanceID: request.instanceID, datasetID: request.datasetID).records.first {
                $0.messageID == stored.messageID && $0.receivedAt == stored.receivedAt && $0.fingerprint == stored.fingerprint
                    && $0.deliveryID == stored.deliveryID
            } ?? stored
            duplicate.duplicate = true
            return duplicate
        }
        guard dataset.records.count < binding.maxRecords, (dataset.records.last?.sequence ?? 0) < Int.max else {
            throw WorkshopPlatformError.storage("此数据集已达记录数量上限，已有记录保持不变。")
        }
        let receipt = WorkshopIngressReceipt(instanceID: request.instanceID, datasetID: request.datasetID,
            messageID: request.messageID, packageDigest: binding.packageDigest, sequence: (dataset.records.last?.sequence ?? 0) + 1,
            receivedAt: Date(), record: record, fingerprint: fingerprint)
        dataset.records.append(receipt)
        try persist(dataset)
        await deliver(receipt)
        return try load(instanceID: request.instanceID, datasetID: request.datasetID).records.first {
            $0.messageID == receipt.messageID && $0.receivedAt == receipt.receivedAt && $0.fingerprint == receipt.fingerprint
                && $0.deliveryID == receipt.deliveryID
        } ?? receipt
    }
    func recoverPending(instanceID: UUID? = nil) async throws {
        for binding in bindings where instanceID == nil || binding.instanceID == instanceID {
            guard self.binding(instanceID: binding.instanceID, datasetID: binding.datasetID) == binding else { continue }
            let dataset = try load(instanceID: binding.instanceID, datasetID: binding.datasetID)
            for record in dataset.records where record.deliveredAt == nil { await deliver(record) }
        }
    }
    private func deliver(_ receipt: WorkshopIngressReceipt) async {
        let commitID = receipt.deliveryID?.uuidString
            ?? receipt.fingerprint + ":" + String(receipt.receivedAt.timeIntervalSinceReferenceDate.bitPattern)
        let deliveryKey = receipt.id + ":" + commitID
        guard receipt.deliveredAt == nil, let onCommit,
              binding(instanceID: receipt.instanceID, datasetID: receipt.datasetID)?.packageDigest == receipt.packageDigest,
              delivering.insert(deliveryKey).inserted else { return }
        defer { delivering.remove(deliveryKey) }
        guard await onCommit(receipt) else { return }
        do {
            var dataset = try load(instanceID: receipt.instanceID, datasetID: receipt.datasetID)
            guard let index = dataset.records.firstIndex(where: { $0.messageID == receipt.messageID }),
                  dataset.records[index] == receipt else { return }
            dataset.records[index].deliveredAt = Date()
            try persist(dataset)
            message = nil
        } catch { message = "记录已保存，通知确认尚未保存；重试通知不会再次追加记录。" }
    }
    private func file(instanceID: UUID, datasetID: String) throws -> URL {
        guard WorkshopPlatformStorage.validID(datasetID) else { throw WorkshopPlatformError.invalid("数据集身份无效。") }
        return directory.appendingPathComponent("datasets", isDirectory: true)
            .appendingPathComponent(instanceID.uuidString, isDirectory: true).appendingPathComponent(datasetID + ".json")
    }
    private func load(instanceID: UUID, datasetID: String) throws -> Dataset {
        let url = try file(instanceID: instanceID, datasetID: datasetID)
        guard let stored = try WorkshopPlatformStorage.read(Dataset.self, from: url, maximum: Self.maximumDatasetBytes) else {
            return Dataset(instanceID: instanceID, datasetID: datasetID, records: [])
        }
        guard stored.version == 1, stored.instanceID == instanceID, stored.datasetID == datasetID,
              stored.records.count <= 10_000, Set(stored.records.map(\.messageID)).count == stored.records.count else {
            throw WorkshopPlatformError.storage("数据集无法读取，原数据已保留。")
        }
        var previous = 0
        for record in stored.records {
            guard record.instanceID == instanceID, record.datasetID == datasetID,
                  WorkshopPlatformStorage.validID(record.messageID), record.sequence > previous,
                  record.record.count <= 65_536, WorkshopPlatformStorage.digest(record.record) == record.fingerprint,
                  WorkshopPlatformStorage.validDigest(record.packageDigest) else {
                throw WorkshopPlatformError.storage("数据集记录无法读取，原数据已保留。")
            }
            previous = record.sequence
        }
        return stored
    }
    private func persist(_ value: Dataset) throws {
        try WorkshopPlatformStorage.write(value, to: file(instanceID: value.instanceID, datasetID: value.datasetID),
                                          maximum: Self.maximumDatasetBytes)
    }
}

struct WorkshopIngressAuthorization: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let instanceID: UUID
    let datasetID: String
    let packageDigest: String
    let operations: [String]
    let createdAt: Date
}
struct WorkshopIngressGrant: Sendable {
    let authorization: WorkshopIngressAuthorization
    let token: String
    let endpoint: String
    var id: UUID { authorization.id }
}

/// Pure authorization core shared by the listener and offline logic tests.
/// Only a token hash is persisted; raw tokens are returned exactly once.
@MainActor final class WorkshopIngressAccess {
    private struct Entry: Codable { let authorization: WorkshopIngressAuthorization; let tokenHash: String }
    private struct Store: Codable { var version = 1; var entries: [Entry] }
    private let file: URL
    private let resolve: @MainActor (UUID, String) -> WorkshopDatasetBinding?
    private var entries: [Entry] = []
    private(set) var message: String?
    private var valid = true
    var authorizations: [WorkshopIngressAuthorization] { entries.map(\.authorization) }
    init(directory: URL, resolve: @escaping @MainActor (UUID, String) -> WorkshopDatasetBinding?) {
        file = directory.appendingPathComponent("ingress-grants-v1.json"); self.resolve = resolve
        do {
            if let stored = try WorkshopPlatformStorage.read(Store.self, from: file, maximum: 65_536) {
                guard stored.version == 1, stored.entries.count <= 32,
                      Set(stored.entries.map { $0.authorization.id }).count == stored.entries.count,
                      stored.entries.allSatisfy({ WorkshopPlatformStorage.validDigest($0.tokenHash)
                          && WorkshopPlatformStorage.validDigest($0.authorization.packageDigest)
                          && WorkshopPlatformStorage.validID($0.authorization.datasetID)
                          && !$0.authorization.name.isEmpty && $0.authorization.name.count <= 80
                          && $0.authorization.operations == ["append"] }) else {
                    throw WorkshopPlatformError.storage("本机接入授权无法读取。")
                }
                entries = stored.entries
            }
        } catch { valid = false; message = "本机接入授权无法读取，未启用任何令牌；原文件已保留。" }
    }
    func createGrant(instanceID: UUID, datasetID: String, name: String, endpoint: String) throws -> WorkshopIngressGrant {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard valid, entries.count < 32, !name.isEmpty, name.count <= 80,
              let binding = resolve(instanceID, datasetID) else { throw WorkshopPlatformError.unauthorized }
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw WorkshopPlatformError.unavailable("无法创建本机连接凭据。")
        }
        let token = Data(bytes).base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let authorization = WorkshopIngressAuthorization(id: UUID(), name: name, instanceID: instanceID,
            datasetID: datasetID, packageDigest: binding.packageDigest, operations: ["append"], createdAt: Date())
        let updated = entries + [Entry(authorization: authorization, tokenHash: WorkshopPlatformStorage.digest(Data(token.utf8)))]
        try persist(updated); entries = updated
        return WorkshopIngressGrant(authorization: authorization, token: token, endpoint: endpoint)
    }
    func revoke(_ id: UUID) throws {
        guard valid else { throw WorkshopPlatformError.unauthorized }
        let updated = entries.filter { $0.authorization.id != id }
        try persist(updated); entries = updated
    }
    func authorize(token: String, instanceID: UUID, datasetID: String, operation: String = "append") throws -> WorkshopIngressAuthorization {
        guard valid, token.utf8.count <= 256, let binding = resolve(instanceID, datasetID) else { throw WorkshopPlatformError.unauthorized }
        let hash = Array(WorkshopPlatformStorage.digest(Data(token.utf8)).utf8)
        guard let entry = entries.first(where: { value in
            let candidate = Array(value.tokenHash.utf8)
            return candidate.count == hash.count && zip(candidate, hash).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
        }), entry.authorization.instanceID == instanceID, entry.authorization.datasetID == datasetID,
            entry.authorization.packageDigest == binding.packageDigest, entry.authorization.operations.contains(operation) else {
            throw WorkshopPlatformError.unauthorized
        }
        return entry.authorization
    }
    private func persist(_ values: [Entry]) throws {
        try WorkshopPlatformStorage.write(Store(entries: values), to: file, maximum: 65_536)
    }
}

enum WorkshopIngressHTTP {
    struct Request { let token: String; let body: Data }
    enum Parse { case incomplete, rejected(Int), ready(Request) }
    static func parse(_ data: Data, port: UInt16) -> Parse {
        guard data.count <= 139_264 else { return .rejected(413) }
        guard let separator = data.range(of: Data("\r\n\r\n".utf8)) else { return data.count > 8_192 ? .rejected(431) : .incomplete }
        guard separator.lowerBound <= 8_192, let header = String(data: data[..<separator.lowerBound], encoding: .utf8) else { return .rejected(400) }
        let lines = header.components(separatedBy: "\r\n")
        guard lines.first == "POST /v1/append HTTP/1.1" else { return .rejected(405) }
        var fields: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { return .rejected(400) }
            let key = String(line[..<colon]).lowercased(), value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty, !key.contains(where: \.isWhitespace), fields[key] == nil else { return .rejected(400) }
            fields[key] = value
        }
        guard fields["origin"] == nil else { return .rejected(403) }
        guard fields["transfer-encoding"] == nil, ["127.0.0.1:\(port)", "localhost:\(port)"].contains(fields["host"] ?? "") else { return .rejected(400) }
        guard fields["content-type"]?.lowercased().hasPrefix("application/json") == true,
              let raw = fields["content-length"], !raw.isEmpty, raw.utf8.allSatisfy({ (48...57).contains($0) }),
              let count = Int(raw), count <= 131_072 else { return .rejected(400) }
        guard let auth = fields["authorization"], auth.hasPrefix("Bearer "), auth.utf8.count <= 256 else { return .rejected(401) }
        let body = data[separator.upperBound...]
        guard body.count >= count else { return .incomplete }
        guard body.count == count else { return .rejected(400) }
        return .ready(Request(token: String(auth.dropFirst(7)), body: Data(body)))
    }
}

/// A user-enabled, in-App loopback listener. Construction never opens a port;
/// there is no launch agent, public bind, cloud service, or browser CORS access.
@MainActor final class WorkshopIngressServer: ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var isRunning = false
    @Published private(set) var status = "未开启"
    @Published private(set) var authorizations: [WorkshopIngressAuthorization] = []
    @Published private(set) var port: UInt16
    var endpoint: String { "http://127.0.0.1:\(port)/v1/append" }
    private let store: WorkshopIngressStore
    private let access: WorkshopIngressAccess
    private var listener: NWListener?
    private var generation = UUID()
    private final class Connection {
        let network: NWConnection
        var data = Data()
        var task: Task<Void, Never>?
        var timeout: Task<Void, Never>?
        init(_ network: NWConnection) { self.network = network }
    }
    private var connections: [UUID: Connection] = [:]
    init(store: WorkshopIngressStore, port: UInt16 = 39727) {
        self.store = store; self.port = port
        access = WorkshopIngressAccess(directory: store.directory) { [weak store] instance, dataset in
            store?.binding(instanceID: instance, datasetID: dataset)
        }
        authorizations = access.authorizations
        if let message = access.message { status = message }
    }
    func createGrant(instanceID: UUID, datasetID: String, name: String) throws -> WorkshopIngressGrant {
        let value = try access.createGrant(instanceID: instanceID, datasetID: datasetID, name: name, endpoint: endpoint)
        authorizations = access.authorizations
        return value
    }
    func revoke(_ id: UUID) throws { try access.revoke(id); authorizations = access.authorizations }
    func setEnabled(_ value: Bool) {
        if !value { stop(); return }
        guard access.message == nil else { status = access.message!; return }
        enabled = true
        guard listener == nil else { return }
        do {
            guard let port = NWEndpoint.Port(rawValue: port), port != .any else { throw WorkshopPlatformError.invalid("本机接收端口无效。") }
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port)
            let listener = try NWListener(using: parameters)
            self.listener = listener; let token = UUID(); generation = token
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self, self.generation == token else { return }
                    switch state {
                    case .ready: self.isRunning = true; self.status = "运行中 · 仅本机 · \(self.port)"
                    case .failed: self.stop(); self.status = "本机端口不可用，请稍后重新启用。"
                    default: break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] network in
                Task { @MainActor in self?.accept(network, generation: token) }
            }
            listener.start(queue: .main); status = "正在启动本机接收"
        } catch { stop(); status = "无法启动本机接收，请检查端口是否被占用。" }
    }
    func stop() {
        enabled = false; generation = UUID(); listener?.cancel(); listener = nil
        for id in Array(connections.keys) { finish(id) }
        isRunning = false; status = "已关闭"
    }
    private func accept(_ network: NWConnection, generation token: UUID) {
        guard enabled, isRunning, generation == token, connections.count < 8 else { network.cancel(); return }
        let id = UUID(), connection = Connection(network); connections[id] = connection
        connection.timeout = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(15)); self?.finish(id) } catch {}
        }
        network.start(queue: .main); receive(id)
    }
    private func receive(_ id: UUID) {
        guard let connection = connections[id] else { return }
        connection.network.receive(minimumIncompleteLength: 1, maximumLength: 8_192) { [weak self] data, _, complete, error in
            Task { @MainActor in
                guard let self, let connection = self.connections[id] else { return }
                if let data { connection.data.append(data) }
                switch WorkshopIngressHTTP.parse(connection.data, port: self.port) {
                case .incomplete: if complete || error != nil { self.finish(id) } else { self.receive(id) }
                case .rejected(let status): self.send(id, status: status, value: ["error": "Request rejected"])
                case .ready(let request):
                    connection.task = Task { @MainActor [weak self] in
                        guard let self, self.enabled else { return }
                        do {
                            let append = try WorkshopIngressAppend.decodeHTTPBody(request.body)
                            _ = try self.access.authorize(token: request.token, instanceID: append.instanceID, datasetID: append.datasetID)
                            let receipt = try await self.store.append(append)
                            self.send(id, status: receipt.deliveredAt == nil ? 202 : 200, value: [
                                "messageID": receipt.messageID, "sequence": receipt.sequence,
                                "duplicate": receipt.duplicate, "committed": true, "deliveryPending": receipt.deliveredAt == nil])
                        } catch WorkshopPlatformError.unauthorized {
                            self.send(id, status: 401, value: ["error": "Unauthorized"])
                        } catch { self.send(id, status: 400, value: ["error": "Record rejected; existing data preserved"] ) }
                    }
                }
            }
        }
    }
    private func send(_ id: UUID, status: Int, value: [String: Any]) {
        guard let connection = connections[id], let body = try? JSONSerialization.data(withJSONObject: value), body.count <= 4_096 else {
            finish(id); return
        }
        let reason = [200: "OK", 202: "Accepted", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 405: "Method Not Allowed",
                      413: "Payload Too Large", 431: "Request Header Fields Too Large"][status] ?? "Error"
        let challenge = status == 401 ? "WWW-Authenticate: Bearer\r\n" : ""
        let wire = Data("HTTP/1.1 \(status) \(reason)\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\nCache-Control: no-store\r\n\(challenge)\r\n".utf8) + body
        connection.network.send(content: wire, completion: .contentProcessed { [weak self] _ in
            Task { @MainActor in self?.finish(id) }
        })
    }
    private func finish(_ id: UUID) {
        guard let connection = connections.removeValue(forKey: id) else { return }
        connection.task?.cancel(); connection.timeout?.cancel(); connection.network.cancel()
    }
}
