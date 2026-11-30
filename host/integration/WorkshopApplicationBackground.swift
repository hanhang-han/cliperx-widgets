import CryptoKit
import Foundation

/// Declarative, bounded GET jobs while the host is running. Job results never
/// write application state, and callbacks carry host-owned revision identities.
@MainActor final class WorkshopApplicationBackground {
    struct Binding: Codable, Equatable, Sendable {
        let identity: WorkshopInvocationIdentity
        let id: String
        let key: String
        let revision: UUID
        var storageKey: String { identity.instanceID.uuidString.lowercased() + "." + id }
    }
    struct Update: Sendable {
        let binding: Binding
        let deliveryID: UUID
        var value: WorkshopJSON { .object(["id": .string(binding.id), "key": .string(binding.key)]) }
        var deliveryKey: String {
            WorkshopApplicationBackground.digest("application-background\0" + binding.storageKey + "\0" + binding.identity.packageDigest + "\0" + deliveryID.uuidString)
        }
    }
    typealias Authorize = @MainActor (Binding, URL) -> Bool
    typealias Deliver = @MainActor (Update) async throws -> Void
    private typealias V = WorkshopApplicationValues
    private struct Entry: Codable {
        let binding: Binding
        let intervalSeconds: Int
        let url: String
        var response: WorkshopJSON?
        var fetchedAt: Date?
        var nextRunAt: Date
        var lastError: String?
        var pending: UUID?
    }
    private struct Notice: Codable {
        let identity: WorkshopInvocationIdentity
        let dedupe: String
        let createdAt: Date
    }
    private struct Document: Codable {
        var version = 1
        var jobs: [String: Entry] = [:]
        var paused = Set<UUID>()
        var attempts: [UUID: Date] = [:]
        var notices: [UUID: Notice] = [:]
    }
    private struct Runner {
        let token: UUID
        let revision: UUID
        let network: WorkshopApplicationNetwork
        let task: Task<Void, Never>
    }
    private let directory: URL
    private let authorize: Authorize
    private let deliver: Deliver
    private let configuration: URLSessionConfiguration
    private let now: @MainActor () -> Date
    private var document = Document()
    private var runners: [String: Runner] = [:]
    private var delivering = Set<UUID>()
    private var blocked = Set<String>()
    private var forcedPaused = Set<UUID>()
    private var started = false
    private var readable = true
    private(set) var error: String?
    private static let maximumDocumentBytes = 16 * 1024 * 1024

    init(directory: URL, authorize: @escaping Authorize, deliver: @escaping Deliver,
         configuration: URLSessionConfiguration = .ephemeral, now: @escaping @MainActor () -> Date = Date.init) {
        self.directory = directory.resolvingSymlinksInPath().standardizedFileURL
        self.authorize = authorize; self.deliver = deliver
        self.configuration = configuration.copy() as! URLSessionConfiguration; self.now = now
        do {
            let file = self.directory.appendingPathComponent("background-v1.json")
            if FileManager.default.fileExists(atPath: file.path) {
                try checkPath(file, directory: false)
                let handle = try FileHandle(forReadingFrom: file); defer { try? handle.close() }
                let bytes = try handle.read(upToCount: Self.maximumDocumentBytes + 1) ?? Data()
                guard bytes.count <= Self.maximumDocumentBytes else { throw V.fail("quota_exceeded", "后台观察数据超过限额。") }
                document = try JSONDecoder().decode(Document.self, from: bytes)
                try validate(document)
            }
        } catch { readable = false; self.error = "后台观察数据不可用，原文件已保留。" }
    }

    func start() {
        guard readable, !started else { return }
        started = true; reconcile()
    }
    func stop() {
        started = false
        for key in Array(runners.keys) { cancelRunner(key) }
    }
    func reconcile() {
        guard readable else { return }
        var invalid = Set<String>()
        for (key, entry) in document.jobs {
            if !allowed(entry) { cancelRunner(key); blocked.insert(key); invalid.insert(key) }
            else if started, !isPaused(entry.binding.identity.instanceID), !blocked.contains(key) { launch(key) }
        }
        if !invalid.isEmpty {
            var next = document; for key in invalid { next.jobs[key] = nil }
            do { try save(next); document = next; invalid.forEach { blocked.remove($0) } }
            catch { self.error = "旧后台观察已停止，但清理配置未能保存。" }
        }
    }
    func isPaused(_ instance: UUID) -> Bool { forcedPaused.contains(instance) || document.paused.contains(instance) }
    func setPaused(_ instance: UUID, _ value: Bool) throws {
        try available()
        if value {
            forcedPaused.insert(instance)
            for (key, entry) in document.jobs where entry.binding.identity.instanceID == instance { cancelRunner(key) }
        }
        var next = document
        if value { next.paused.insert(instance) } else { next.paused.remove(instance) }
        try save(next); document = next; forcedPaused.remove(instance)
        if !value { reconcile() }
    }

    func configure(identity: WorkshopInvocationIdentity, params: [String: WorkshopJSON]) throws -> WorkshopJSON {
        try available(); try Task.checkCancellation()
        try V.keys(params, ["id", "key", "intervalSeconds", "request"])
        let id = try V.identifier(V.string(params, "id")), key = try V.string(params, "key")
        guard !key.isEmpty, key.utf8.count <= 240, !key.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { throw V.fail("观察key无效。") }
        let interval = try V.integer(params, "intervalSeconds", default: 1800, range: 900...86400)
        let request = try V.object(params["request"]); try V.keys(request, ["url", "method"])
        let address = try V.string(request, "url")
        guard try V.string(request, "method", default: "GET") == "GET" else { throw V.fail("后台观察只支持GET JSON。") }
        let binding = Binding(identity: identity, id: id, key: key, revision: UUID())
        guard let url = URL(string: address), authorize(binding, url) else { throw V.fail("permission_denied", "后台观察未获当前实例授权。") }
        _ = try WorkshopApplicationNetworkPolicy.request(["url": .string(address), "method": .string("GET")], hosts: Set([url.host?.lowercased() ?? ""]))
        let old = document.jobs[binding.storageKey]
        guard old != nil || document.jobs.count < 32,
              !document.jobs.values.contains(where: { $0.binding.identity.instanceID == identity.instanceID && $0.binding.id != id }) else {
            throw V.fail("quota_exceeded", "每实例最多一个后台观察，宿主最多32个。")
        }
        if let old, old.binding.identity == identity, old.binding.key == key, old.url == address, old.intervalSeconds == interval, !blocked.contains(binding.storageKey) {
            if started { launch(binding.storageKey) }; return json(old)
        }
        let sameRequest = old?.binding.identity == identity && old?.binding.key == key && old?.url == address
        let earliest = document.attempts[identity.instanceID].map { $0.addingTimeInterval(60) } ?? now()
        let entry = Entry(binding: binding, intervalSeconds: interval, url: address,
            response: sameRequest ? old?.response : nil, fetchedAt: sameRequest ? old?.fetchedAt : nil,
            nextRunAt: sameRequest ? old!.nextRunAt : max(now(), earliest), lastError: nil, pending: sameRequest ? old?.pending : nil)
        var next = document; next.jobs[binding.storageKey] = entry
        try save(next)
        cancelRunner(binding.storageKey); document = next; blocked.remove(binding.storageKey)
        if started, !isPaused(identity.instanceID) { launch(binding.storageKey) }
        return json(entry)
    }
    func remove(identity: WorkshopInvocationIdentity, id: String) throws -> WorkshopJSON {
        try available(); let id = try V.identifier(id), key = identity.instanceID.uuidString.lowercased() + "." + id
        guard let entry = document.jobs[key], entry.binding.identity == identity else { return .object(["removed": .bool(false)]) }
        cancelRunner(key); blocked.insert(key)
        var next = document; next.jobs[key] = nil
        try save(next); document = next; blocked.remove(key)
        return .object(["removed": .bool(true)])
    }
    func invalidate(_ instance: UUID) {
        let keys = document.jobs.filter { $0.value.binding.identity.instanceID == instance }.map(\.key)
        guard !keys.isEmpty else { return }
        for key in keys { cancelRunner(key); blocked.insert(key) }
        var next = document; for key in keys { next.jobs[key] = nil }
        do { try save(next); document = next; keys.forEach { blocked.remove($0) } }
        catch { self.error = "后台观察已停止，但移除配置未能保存。" }
    }
    func invalidatePackage(_ packageID: String) {
        let instances = Set(document.jobs.values.filter { $0.binding.identity.packageID == packageID }.map { $0.binding.identity.instanceID })
        for instance in instances { invalidate(instance) }
    }
    func status(identity: WorkshopInvocationIdentity, id: String? = nil) throws -> WorkshopJSON {
        try available()
        let entries = document.jobs.values.filter { $0.binding.identity == identity && allowed($0) }
        if let id { return entries.first(where: { $0.binding.id == id }).map(json) ?? .null }
        return .object(["jobs": .object(Dictionary(uniqueKeysWithValues: entries.map { ($0.binding.id, json($0)) }))])
    }
    func pendingKeys(identity: WorkshopInvocationIdentity) -> Set<String> {
        guard readable else { return [] }
        return Set(document.jobs.values.compactMap { entry in
            guard entry.binding.identity == identity, let pending = entry.pending else { return nil }
            return Update(binding: entry.binding, deliveryID: pending).deliveryKey
        })
    }
    func currentUpdate(identity: WorkshopInvocationIdentity, id: String, deliveryID: UUID) -> Update? {
        let key = identity.instanceID.uuidString.lowercased() + "." + id
        guard started, let entry = document.jobs[key], entry.binding.identity == identity, entry.pending == deliveryID, allowed(entry),
              !isPaused(identity.instanceID), !blocked.contains(key) else { return nil }
        return .init(binding: entry.binding, deliveryID: deliveryID)
    }
    func isCurrent(_ update: Update) -> Bool {
        currentUpdate(identity: update.binding.identity, id: update.binding.id, deliveryID: update.deliveryID)?.binding == update.binding
    }
    func retryPending(_ instance: UUID) {
        for entry in document.jobs.values where entry.binding.identity.instanceID == instance {
            guard entry.pending != nil else { continue }
            cancelRunner(entry.binding.storageKey); if started { launch(entry.binding.storageKey) }
        }
    }

    /// Claim before posting: retries and host restarts never repeat a stable event.
    /// The notification payload receives only the random lookup token, never city state.
    func claimNotification(_ update: Update, id: String) throws -> UUID? {
        try available(); guard isCurrent(update) else { throw CancellationError() }
        let dedupe = Self.digest(update.binding.identity.packageDigest + "\0" + update.binding.storageKey + "\0" + update.binding.key + "\0" + id)
        if document.notices.values.contains(where: { $0.dedupe == dedupe }) { return nil }
        var next = document
        next.notices = next.notices.filter { now().timeIntervalSince($0.value.createdAt) < 30 * 86400 }
        guard next.notices.count < 8192 else { throw V.fail("quota_exceeded", "通知去重记录已满。") }
        let token = UUID(); next.notices[token] = Notice(identity: update.binding.identity, dedupe: dedupe, createdAt: now())
        try save(next); document = next; return token
    }
    func notificationIdentity(_ token: UUID) -> WorkshopInvocationIdentity? { readable ? document.notices[token]?.identity : nil }

    private func launch(_ key: String) {
        guard runners[key] == nil, let entry = document.jobs[key], allowed(entry), !isPaused(entry.binding.identity.instanceID), !blocked.contains(key) else { return }
        let network = WorkshopApplicationNetwork(allowedHosts: Set([URL(string: entry.url)!.host!.lowercased()]), configuration: configuration)
        let revision = entry.binding.revision, token = UUID()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.run(key, revision: revision, token: token, network: network)
        }
        runners[key] = Runner(token: token, revision: revision, network: network, task: task)
    }
    private func cancelRunner(_ key: String) {
        guard let runner = runners.removeValue(forKey: key) else { return }
        runner.task.cancel(); Task { await runner.network.stop() }
    }
    private func run(_ key: String, revision: UUID, token: UUID, network: WorkshopApplicationNetwork) async {
        defer {
            if runners[key]?.token == token { runners[key] = nil }
            Task { await network.stop() }
        }
        while started, !Task.isCancelled, let entry = document.jobs[key], entry.binding.revision == revision,
              allowed(entry), !isPaused(entry.binding.identity.instanceID), !blocked.contains(key) {
            if let pending = entry.pending { await attemptDelivery(.init(binding: entry.binding, deliveryID: pending)) }
            guard !Task.isCancelled, let current = document.jobs[key], current.binding.revision == revision else { return }
            let delay = current.nextRunAt.timeIntervalSince(now())
            if delay > 0 {
                do { try await Task.sleep(for: .seconds(min(86400, delay))) } catch { return }
                continue
            }
            do {
                var next = document
                next.attempts[current.binding.identity.instanceID] = now()
                next.jobs[key]?.nextRunAt = now().addingTimeInterval(Double(current.intervalSeconds))
                try save(next); document = next
                let result = try await network.dispatch(method: "network.fetch", params: ["url": .string(current.url), "method": .string("GET"), "timeoutSeconds": .number(30)]) { _, _ in }
                try Task.checkCancellation()
                guard let latest = document.jobs[key], latest.binding.revision == revision, allowed(latest), !isPaused(latest.binding.identity.instanceID) else { return }
                try validateResponse(result)
                var committed = document
                committed.jobs[key]?.response = result; committed.jobs[key]?.fetchedAt = now()
                committed.jobs[key]?.lastError = nil; committed.jobs[key]?.pending = UUID()
                try save(committed); document = committed
            } catch is CancellationError { return }
            catch {
                guard let latest = document.jobs[key], latest.binding.revision == revision else { return }
                var next = document
                next.jobs[key]?.lastError = String(error.localizedDescription.prefix(300))
                next.jobs[key]?.nextRunAt = now().addingTimeInterval(Double(latest.intervalSeconds))
                do { try save(next); document = next } catch { self.error = "后台观察结果未能保存。"; return }
            }
        }
    }
    private func attemptDelivery(_ update: Update) async {
        guard started, isCurrent(update), !delivering.contains(update.deliveryID) else { return }
        delivering.insert(update.deliveryID); defer { delivering.remove(update.deliveryID) }
        do {
            try await deliver(update); try Task.checkCancellation()
            guard isCurrent(update) else { return }
            var next = document; next.jobs[update.binding.storageKey]?.pending = nil
            try save(next); document = next
        } catch is CancellationError {}
        catch {
            guard isCurrent(update) else { return }
            var next = document; next.jobs[update.binding.storageKey]?.lastError = String(error.localizedDescription.prefix(300))
            do { try save(next); document = next } catch { self.error = "后台回调状态未能保存。" }
        }
    }

    private func json(_ entry: Entry) -> WorkshopJSON {
        .object(["id": .string(entry.binding.id), "key": .string(entry.binding.key), "intervalSeconds": .number(Double(entry.intervalSeconds)),
            "response": entry.response ?? .null, "fetchedAt": entry.fetchedAt.map { .number($0.timeIntervalSince1970 * 1000) } ?? .null,
            "nextRunAt": .number(entry.nextRunAt.timeIntervalSince1970 * 1000), "lastError": entry.lastError.map(WorkshopJSON.string) ?? .null,
            "paused": .bool(isPaused(entry.binding.identity.instanceID))])
    }
    private func allowed(_ entry: Entry) -> Bool { URL(string: entry.url).map { authorize(entry.binding, $0) } == true }
    private func available() throws { guard readable else { throw V.fail("storage_unavailable", error ?? "后台观察数据不可用。") } }
    private func validateResponse(_ value: WorkshopJSON) throws {
        let response = try V.object(value)
        guard case .number(let status) = response["status"], (200...299).contains(status),
              case .string(let body) = response["body"], body.utf8.count <= 131072 else { throw V.fail("invalid_response", "后台观察需要2xx且128 KiB以内的JSON响应。") }
        let object = try JSONSerialization.jsonObject(with: Data(body.utf8), options: [.fragmentsAllowed])
        var nodes = 0
        func visit(_ object: Any, depth: Int) throws {
            nodes += 1; guard depth <= 32, nodes <= 20000 else { throw V.fail("quota_exceeded", "后台JSON层级或项目过多。") }
            if let values = object as? [String: Any] { for child in values.values { try visit(child, depth: depth + 1) } }
            else if let values = object as? [Any] { for child in values { try visit(child, depth: depth + 1) } }
        }
        try visit(object, depth: 0); try V.validate(value, limit: 262144)
    }
    private func validate(_ value: Document) throws {
        guard value.version == 1, value.jobs.count <= 32, value.paused.count <= 256, value.attempts.count <= 256, value.notices.count <= 8192 else { throw V.fail("storage_unavailable", "后台观察配置版本或数量无效。") }
        var instances = Set<UUID>()
        for (key, entry) in value.jobs {
            guard key == entry.binding.storageKey, instances.insert(entry.binding.identity.instanceID).inserted,
                  (900...86400).contains(entry.intervalSeconds), !entry.binding.key.isEmpty, entry.binding.key.utf8.count <= 240 else { throw V.fail("storage_unavailable", "后台观察配置不一致。") }
            _ = try V.identifier(entry.binding.id)
            guard let url = URL(string: entry.url), let host = url.host else { throw V.fail("storage_unavailable", "后台地址无效。") }
            _ = try WorkshopApplicationNetworkPolicy.request(["url": .string(entry.url), "method": .string("GET")], hosts: [host.lowercased()])
            if let response = entry.response { try validateResponse(response) }
        }
    }
    private func save(_ value: Document) throws {
        try available(); try validate(value)
        let bytes = try V.encode(value, limit: Self.maximumDocumentBytes)
        if !FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
        try checkPath(directory, directory: true)
        let file = directory.appendingPathComponent("background-v1.json"), temp = directory.appendingPathComponent(".write-" + UUID().uuidString)
        if FileManager.default.fileExists(atPath: file.path) { try checkPath(file, directory: false) }
        defer { try? FileManager.default.removeItem(at: temp) }
        guard FileManager.default.createFile(atPath: temp.path, contents: bytes, attributes: [.posixPermissions: 0o600]) else { throw V.fail("storage_unavailable", "后台配置无法保存。") }
        if FileManager.default.fileExists(atPath: file.path) { _ = try FileManager.default.replaceItemAt(file, withItemAt: temp) }
        else { try FileManager.default.moveItem(at: temp, to: file) }
    }
    private func checkPath(_ url: URL, directory: Bool) throws {
        let expected: FileAttributeType = directory ? .typeDirectory : .typeRegular
        guard try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == expected,
              url.resolvingSymlinksInPath().standardizedFileURL.path == url.standardizedFileURL.path else { throw V.fail("permission_denied", "后台存储不能通过链接访问。") }
    }
    private nonisolated static func digest(_ value: String) -> String { SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined() }
}
