import Foundation
import Combine
import CryptoKit

enum WorkshopPlatformError: LocalizedError {
    case invalid(String), storage(String), unavailable(String), unauthorized
    var errorDescription: String? {
        switch self {
        case .invalid(let value), .storage(let value), .unavailable(let value): value
        case .unauthorized: "此连接未获准执行该实例的数据操作。"
        }
    }
}

/// These files contain private host data, never component package contents.
enum WorkshopPlatformStorage {
    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    static func validID(_ value: String) -> Bool {
        value.range(of: #"^[A-Za-z][A-Za-z0-9_.-]{0,119}$"#, options: .regularExpression) != nil
    }
    static func validDigest(_ value: String) -> Bool {
        value.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil
    }
    static func canonicalJSON(_ data: Data, maximum: Int, objectOnly: Bool = false) throws -> Data {
        guard data.count <= maximum else { throw WorkshopPlatformError.invalid("任务或记录超过大小限制。") }
        let object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        guard !objectOnly || object is [String: Any] else { throw WorkshopPlatformError.invalid("输入必须是 JSON 对象。") }
        let canonical = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .fragmentsAllowed])
        guard canonical.count <= maximum else { throw WorkshopPlatformError.invalid("任务或记录超过大小限制。") }
        return canonical
    }
    static func read<T: Decodable>(_ type: T.Type, from url: URL, maximum: Int) throws -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? maximum + 1
        guard size <= maximum else { throw WorkshopPlatformError.storage("本地平台记录超过大小限制，原文件已保留。") }
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }
    static func write<T: Encodable>(_ value: T, to url: URL, maximum: Int) throws {
        let bytes = try JSONEncoder().encode(value)
        guard bytes.count <= maximum else { throw WorkshopPlatformError.storage("本地平台存储已满，已有记录保持不变。") }
        let fm = FileManager.default, parent = url.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let temporary = parent.appendingPathComponent(UUID().uuidString + ".tmp")
        defer { try? fm.removeItem(at: temporary) }
        guard fm.createFile(atPath: temporary.path, contents: bytes, attributes: [.posixPermissions: 0o600]) else {
            throw WorkshopPlatformError.storage("无法保存平台记录，请检查可用空间与文件权限。")
        }
        if fm.fileExists(atPath: url.path) {
            _ = try fm.replaceItemAt(url, withItemAt: temporary, backupItemName: nil, options: [.usingNewMetadataOnly])
        } else { try fm.moveItem(at: temporary, to: url) }
    }
}

enum WorkshopJobOrigin: String, Codable, Sendable { case user, schedule, agent, ingress }
enum WorkshopJobStatus: String, Codable, Sendable {
    case queued, running, succeeded, failed, cancelled, interrupted
    var isTerminal: Bool { self != .queued && self != .running }
}

/// An executor can fail with a useful structured result (for example a CLI's
/// nonzero exit code and stderr). The host supplies a safe display message;
/// result bytes are independently validated before they become durable.
struct WorkshopJobExecutionFailure: LocalizedError, Sendable {
    let message: String
    let result: Data
    var errorDescription: String? { message }
}

struct WorkshopJobRequest: Codable, Equatable, Sendable {
    let requestID: String
    let instanceID: UUID
    let widgetID: String
    let packageVersion: String
    let packageDigest: String
    let operationID: String
    let origin: WorkshopJobOrigin
    var input: Data = Data("{}".utf8)
    var periodID: String? = nil
    var scheduleID: String? = nil

    func validated() throws -> Self {
        guard WorkshopPlatformStorage.validID(requestID), WorkshopPlatformStorage.validID(operationID),
              !widgetID.isEmpty, widgetID.utf8.count <= 120, !packageVersion.isEmpty, packageVersion.count <= 64,
              WorkshopPlatformStorage.validDigest(packageDigest), (periodID?.utf8.count ?? 0) <= 256,
              scheduleID == nil || WorkshopPlatformStorage.validID(scheduleID!) else {
            throw WorkshopPlatformError.invalid("任务身份或参数无效。")
        }
        guard origin != .schedule || (periodID != nil && scheduleID != nil) else {
            throw WorkshopPlatformError.invalid("计划任务缺少逻辑周期。")
        }
        var result = self
        result.input = try WorkshopPlatformStorage.canonicalJSON(input, maximum: 32_768, objectOnly: true)
        return result
    }
}

struct WorkshopJobReceipt: Codable, Identifiable, Equatable, Sendable {
    var id: String { instanceID.uuidString + ":" + requestID }
    let requestID: String
    let instanceID: UUID
    let widgetID: String
    let packageVersion: String
    let packageDigest: String
    let operationID: String
    let origin: WorkshopJobOrigin
    let periodID: String?
    let scheduleID: String?
    let requestFingerprint: String
    let createdAt: Date
    var updatedAt: Date
    var status: WorkshopJobStatus
    var result: Data?
    var error: String?
    var deliveredAt: Date?

    init(request: WorkshopJobRequest, now: Date) throws {
        requestID = request.requestID; instanceID = request.instanceID; widgetID = request.widgetID
        packageVersion = request.packageVersion; packageDigest = request.packageDigest
        operationID = request.operationID; origin = request.origin; periodID = request.periodID; scheduleID = request.scheduleID
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        requestFingerprint = WorkshopPlatformStorage.digest(try encoder.encode(request))
        createdAt = now; updatedAt = now; status = .queued
    }
}

/// Host execution and delivery both remain outside this queue. In particular,
/// accepting a model request is not job success: Execution awaits its result.
@MainActor final class WorkshopJobCoordinator: ObservableObject {
    typealias Execution = @MainActor (WorkshopJobRequest) async throws -> Data
    typealias Delivery = @MainActor (WorkshopJobReceipt) async -> Bool
    private struct Store: Codable { var version = 1; var receipts: [WorkshopJobReceipt] }
    private struct Work {
        let request: WorkshopJobRequest
        let execute: Execution
        let deliver: Delivery
        let token: UUID
    }
    static let maximumReceipts = 1_024
    static let maximumStoreBytes = 8 * 1_024 * 1_024
    static let maximumResultBytes = 1_048_576
    @Published private(set) var receipts: [WorkshopJobReceipt] = []
    @Published private(set) var pendingCommitIDs = Set<String>()
    @Published private(set) var message: String?
    private let file: URL
    private var storageValid = true
    private var work: [String: Work] = [:]
    private var running: [String: Task<Void, Never>] = [:]
    private var delivering = Set<String>()
    private var scheduledDeliveries = Set<String>()
    private var uncommitted: [String: WorkshopJobReceipt] = [:]
    private let maximumConcurrent = 4

    init(directory: URL) {
        file = directory.appendingPathComponent("jobs-v1.json")
        do {
            if let store = try WorkshopPlatformStorage.read(Store.self, from: file, maximum: Self.maximumStoreBytes) {
                guard store.version == 1, store.receipts.count <= Self.maximumReceipts,
                      Set(store.receipts.map(\.id)).count == store.receipts.count,
                      store.receipts.allSatisfy({ value in
                          guard WorkshopPlatformStorage.validID(value.requestID), WorkshopPlatformStorage.validID(value.operationID),
                                WorkshopPlatformStorage.validDigest(value.packageDigest), WorkshopPlatformStorage.validDigest(value.requestFingerprint),
                                !value.widgetID.isEmpty, value.widgetID.utf8.count <= 120, !value.packageVersion.isEmpty,
                                value.packageVersion.count <= 64, (value.error?.utf8.count ?? 0) <= 2_048,
                                (value.periodID?.utf8.count ?? 0) <= 256,
                                value.scheduleID == nil || WorkshopPlatformStorage.validID(value.scheduleID!) else { return false }
                          if let output = value.result {
                              guard value.status == .succeeded || value.status == .failed,
                                    (try? WorkshopPlatformStorage.canonicalJSON(output, maximum: Self.maximumResultBytes)) != nil else { return false }
                          } else if value.status == .succeeded { return false }
                          return value.origin != .schedule || (value.periodID != nil && value.scheduleID != nil)
                      }) else {
                    throw WorkshopPlatformError.storage("任务回执无法读取，原文件已保留。")
                }
                receipts = store.receipts
            }
        } catch { storageValid = false; message = "任务回执无法读取，原文件已保留；未重新执行历史任务。" }
    }

    @discardableResult func submit(_ input: WorkshopJobRequest, execute: @escaping Execution,
                                   deliver: @escaping Delivery) throws -> WorkshopJobReceipt {
        guard storageValid else { throw WorkshopPlatformError.storage(message ?? "任务存储不可用。") }
        let request = try input.validated(), proposed = try WorkshopJobReceipt(request: request, now: Date())
        if let existing = receipts.first(where: { $0.id == proposed.id }) {
            guard existing.requestFingerprint == proposed.requestFingerprint else {
                throw WorkshopPlatformError.invalid("请求 ID 已被其它任务内容使用。重新执行请创建新的请求 ID。")
            }
            if existing.status.isTerminal, existing.deliveredAt == nil, scheduledDeliveries.insert(existing.id).inserted {
                Task { [weak self] in
                    guard let self else { return }
                    defer { self.scheduledDeliveries.remove(existing.id) }
                    try? await self.retryDelivery(requestID: existing.requestID, instanceID: existing.instanceID, deliver: deliver)
                }
            }
            return existing
        }
        guard receipts.count < Self.maximumReceipts else {
            throw WorkshopPlatformError.storage("任务回执数量已达上限；已有请求仍受去重保护，未启动新任务。")
        }
        let admitted = receipts + [proposed]
        // Reserve the largest permitted result before starting paid or external
        // work. A nearly full receipt file must reject admission, rather than
        // accept a job whose result can never fit into its storage budget.
        let pending = admitted.filter { !$0.status.isTerminal }.count
        let reserved = pending * (((Self.maximumResultBytes + 2) / 3) * 4 + 2_048) + admitted.count * 128
        guard try JSONEncoder().encode(Store(receipts: admitted)).count + reserved <= Self.maximumStoreBytes else {
            throw WorkshopPlatformError.storage("任务结果存储额度不足，未启动新任务；已有回执已保留。")
        }
        try commit(admitted)
        work[proposed.id] = Work(request: request, execute: execute, deliver: deliver, token: UUID())
        drain()
        return proposed
    }

    func receipt(requestID: String, instanceID: UUID) -> WorkshopJobReceipt? {
        receipts.first { $0.requestID == requestID && $0.instanceID == instanceID }
    }

    /// An explicit user export of committed history. It does not prune the
    /// receipt ledger or make any consumed request ID executable again.
    func exportReceipts(instanceID: UUID) throws -> Data {
        guard storageValid else { throw WorkshopPlatformError.storage(message ?? "任务存储不可用，未导出空历史覆盖原数据。") }
        let formatter = ISO8601DateFormatter()
        let values = try receipts.filter { $0.instanceID == instanceID }.map { receipt -> [String: Any] in
            var value: [String: Any] = ["requestID": receipt.requestID, "instanceID": receipt.instanceID.uuidString,
                "widgetID": receipt.widgetID, "packageVersion": receipt.packageVersion, "packageDigest": receipt.packageDigest,
                "operationID": receipt.operationID, "origin": receipt.origin.rawValue, "status": receipt.status.rawValue,
                "createdAt": formatter.string(from: receipt.createdAt), "updatedAt": formatter.string(from: receipt.updatedAt)]
            if let result = receipt.result { value["result"] = try JSONSerialization.jsonObject(with: result, options: [.fragmentsAllowed]) }
            if let error = receipt.error { value["error"] = error }
            if let period = receipt.periodID { value["periodID"] = period }
            if let schedule = receipt.scheduleID { value["scheduleID"] = schedule }
            if let delivered = receipt.deliveredAt { value["deliveredAt"] = formatter.string(from: delivered) }
            if pendingCommitIDs.contains(receipt.id) { value["pendingCommit"] = true }
            return value
        }
        let data = try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "instanceID": instanceID.uuidString,
            "exportedAt": formatter.string(from: Date()), "jobs": values], options: [.sortedKeys])
        guard data.count <= Self.maximumStoreBytes + 1_048_576 else {
            throw WorkshopPlatformError.storage("任务历史导出超过大小限制，未删除任何回执。")
        }
        return data
    }

    func recover(deliver: @escaping Delivery) async throws {
        var recovered = receipts
        for index in recovered.indices where !recovered[index].status.isTerminal && work[recovered[index].id] == nil {
            recovered[index].status = .interrupted; recovered[index].updatedAt = Date()
            recovered[index].error = "上次运行已中断，不会自动重新调用模型或重复执行操作。"
        }
        if recovered != receipts { try commit(recovered) }
        for receipt in receipts where receipt.status.isTerminal && receipt.deliveredAt == nil {
            try await retryDelivery(requestID: receipt.requestID, instanceID: receipt.instanceID, deliver: deliver)
        }
    }

    func cancel(requestID: String, instanceID: UUID, deliver: @escaping Delivery) async throws {
        guard var receipt = receipt(requestID: requestID, instanceID: instanceID), !receipt.status.isTerminal else { return }
        receipt.status = .cancelled; receipt.updatedAt = Date(); receipt.error = "任务已取消。"
        work.removeValue(forKey: receipt.id)
        running.removeValue(forKey: receipt.id)?.cancel()
        do {
            try replace(receipt)
            uncommitted[receipt.id] = nil; pendingCommitIDs.remove(receipt.id)
        } catch {
            // Revocation/cancellation must stop execution even if the disk is
            // unavailable. Its terminal notification still waits for a commit.
            uncommitted[receipt.id] = receipt; pendingCommitIDs.insert(receipt.id)
            message = "取消已发出，但回执尚未保存；请恢复存储后重试投递。"
            throw error
        }
        try await retryDelivery(requestID: requestID, instanceID: instanceID, deliver: deliver)
        drain()
    }

    func cancelAll(instanceID: UUID, deliver: @escaping Delivery) async throws {
        let targets = receipts.filter { $0.instanceID == instanceID && !$0.status.isTerminal }
        guard !targets.isEmpty else { return }
        var values = receipts
        for index in values.indices where values[index].instanceID == instanceID && !values[index].status.isTerminal {
            values[index].status = .cancelled; values[index].updatedAt = Date(); values[index].error = "任务已取消。"
        }
        // Stop the entire instance before yielding. A storage failure must not
        // leave a model/CLI running after the user revokes this instance.
        for value in targets {
            work[value.id] = nil; running.removeValue(forKey: value.id)?.cancel()
        }
        do {
            try commit(values)
            for value in targets { uncommitted[value.id] = nil; pendingCommitIDs.remove(value.id) }
        } catch {
            for value in values where value.instanceID == instanceID && targets.contains(where: { $0.id == value.id }) {
                uncommitted[value.id] = value; pendingCommitIDs.insert(value.id)
            }
            message = "实例任务已停止，但取消回执尚未保存；请恢复存储后重试投递。"
            throw error
        }
        for value in targets {
            try await retryDelivery(requestID: value.requestID, instanceID: instanceID, deliver: deliver)
        }
        drain()
    }

    /// Revoke execution synchronously before the host performs fallible
    /// configuration writes. This does not deliver callbacks or drain queues.
    /// An optional request ID limits revocation to exactly one instance job.
    /// Existing pending terminal results are preserved rather than discarded.
    func interrupt(instanceID: UUID, requestID: String? = nil) {
        let targets = receipts.filter { $0.instanceID == instanceID && !$0.status.isTerminal
            && (requestID == nil || $0.requestID == requestID) }
        let targetIDs = Set(targets.map(\.id))
        for id in work.keys.filter({ work[$0]?.request.instanceID == instanceID
            && (requestID == nil || work[$0]?.request.requestID == requestID) }) {
            work[id] = nil
            running.removeValue(forKey: id)?.cancel()
        }
        for id in targetIDs { running.removeValue(forKey: id)?.cancel() }
        guard !targets.isEmpty else { return }
        var values = receipts
        for index in values.indices where targetIDs.contains(values[index].id) {
            if let pending = uncommitted[values[index].id], pending.status.isTerminal {
                values[index] = pending
            } else {
                values[index].status = .interrupted; values[index].updatedAt = Date()
                values[index].error = "组件已停用或执行环境已撤销，任务已停止，未自动重发。"
            }
        }
        do {
            try commit(values)
            for id in targetIDs { uncommitted[id] = nil; pendingCommitIDs.remove(id) }
            if uncommitted.isEmpty { message = nil }
        } catch {
            for value in values where targetIDs.contains(value.id) {
                uncommitted[value.id] = value; pendingCommitIDs.insert(value.id)
            }
            message = "任务已停止，但中断回执尚未保存；请恢复存储后重试投递。"
        }
    }

    func retryDelivery(requestID: String, instanceID: UUID, deliver: @escaping Delivery) async throws {
        let id = instanceID.uuidString + ":" + requestID
        guard delivering.insert(id).inserted else { return }
        defer { delivering.remove(id) }
        if let pending = uncommitted[id] {
            try replace(pending); uncommitted[id] = nil; pendingCommitIDs.remove(id)
        }
        guard let stored = receipt(requestID: requestID, instanceID: instanceID), stored.status.isTerminal,
              stored.deliveredAt == nil else { return }
        // The durable terminal receipt is the delivery idempotency key. A host
        // delivery implementation must commit its own event journal by that key.
        if await deliver(stored), var current = receipt(requestID: requestID, instanceID: instanceID),
           current.status == stored.status, current.deliveredAt == nil {
            current.deliveredAt = Date(); current.updatedAt = Date()
            try replace(current)
        }
        if uncommitted.isEmpty { message = nil }
    }

    func shutdown() {
        for task in running.values { task.cancel() }
        running.removeAll(); work.removeAll()
        var values = receipts
        for index in values.indices where !values[index].status.isTerminal {
            values[index].status = .interrupted; values[index].updatedAt = Date()
            values[index].error = "App 已退出或任务执行环境已停止，未自动重发。"
        }
        do { try commit(values) } catch { message = "中断状态尚未保存；下次恢复会将未完成任务标为中断。" }
    }

    private func drain() {
        guard storageValid else { return }
        let busyInstances = Set(running.keys.compactMap { key in work[key]?.request.instanceID })
        var occupied = busyInstances
        for receipt in receipts {
            guard running.count < maximumConcurrent else { break }
            guard receipt.status == .queued, running[receipt.id] == nil, !occupied.contains(receipt.instanceID),
                  let item = work[receipt.id] else { continue }
            occupied.insert(receipt.instanceID)
            let task = Task { @MainActor [weak self] in
                guard let self else { return }
                await self.run(item)
            }
            running[receipt.id] = task
        }
    }

    private func run(_ item: Work) async {
        let id = item.request.instanceID.uuidString + ":" + item.request.requestID
        guard work[id]?.token == item.token, !Task.isCancelled,
              var receipt = receipt(requestID: item.request.requestID, instanceID: item.request.instanceID), receipt.status == .queued else { return }
        do {
            receipt.status = .running; receipt.updatedAt = Date(); try replace(receipt)
        } catch {
            running[id] = nil; work[id] = nil; message = "任务运行状态无法保存，未执行任务。"; return
        }
        do {
            let output = try await item.execute(item.request)
            try Task.checkCancellation()
            receipt.result = try WorkshopPlatformStorage.canonicalJSON(output, maximum: Self.maximumResultBytes)
            receipt.status = .succeeded
        } catch is CancellationError { receipt.status = .cancelled; receipt.error = "任务已取消。" }
        catch let failure as WorkshopJobExecutionFailure {
            receipt.status = .failed
            do {
                receipt.result = try WorkshopPlatformStorage.canonicalJSON(failure.result, maximum: Self.maximumResultBytes)
                let message = String(failure.message.prefix(512)).trimmingCharacters(in: .whitespacesAndNewlines)
                receipt.error = message.isEmpty ? "本机任务执行失败，请查看输出。" : message
            } catch {
                receipt.result = nil
                receipt.error = "任务执行失败，返回的输出无效或超过大小限制。"
            }
        }
        catch { receipt.status = .failed; receipt.error = "任务执行失败，请检查来源或配置；已有记录已保留。" }
        guard work[id]?.token == item.token, !Task.isCancelled else { return }
        receipt.updatedAt = Date()
        running[id] = nil; work[id] = nil
        do {
            try replace(receipt)
            try await retryDelivery(requestID: receipt.requestID, instanceID: receipt.instanceID, deliver: item.deliver)
        } catch {
            if self.receipt(requestID: receipt.requestID, instanceID: receipt.instanceID)?.status.isTerminal != true {
                uncommitted[id] = receipt
                pendingCommitIDs.insert(id)
            }
            message = "任务结果或投递确认尚未保存，可重试投递；不会重新执行任务。"
        }
        drain()
    }

    private func replace(_ receipt: WorkshopJobReceipt) throws {
        var values = receipts
        guard let index = values.firstIndex(where: { $0.id == receipt.id }) else {
            throw WorkshopPlatformError.storage("任务回执不存在。")
        }
        values[index] = receipt
        try commit(values)
    }
    private func commit(_ values: [WorkshopJobReceipt]) throws {
        guard storageValid else { throw WorkshopPlatformError.storage(message ?? "任务存储不可用。") }
        try WorkshopPlatformStorage.write(Store(receipts: values), to: file, maximum: Self.maximumStoreBytes)
        receipts = values
    }
}

struct WorkshopDailySchedule: Codable, Identifiable, Equatable, Sendable {
    var id: String
    let instanceID: UUID
    let widgetID: String
    let packageVersion: String
    let packageDigest: String
    let operationID: String
    var title: String? = nil
    var hour: Int
    var minute: Int
    var timeZoneID: String
    var enabled = false
    var enabledAt: Date? = nil
    var lastPeriodID: String? = nil
    var lastSubmittedAt: Date? = nil
    var key: String { instanceID.uuidString + ":" + id }

    func validate() throws {
        guard WorkshopPlatformStorage.validID(id), WorkshopPlatformStorage.validID(operationID),
              WorkshopPlatformStorage.validDigest(packageDigest), (0...23).contains(hour), (0...59).contains(minute),
              TimeZone(identifier: timeZoneID) != nil, (title?.count ?? 0) <= 120 else {
            throw WorkshopPlatformError.invalid("每日计划的时间、时区或身份无效。")
        }
    }
    func latestDue(now: Date) throws -> (periodID: String, date: Date) {
        try validate()
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: timeZoneID)!
        let today = calendar.startOfDay(for: now)
        func due(_ day: Date) -> Date? {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day,
                          matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward)
        }
        guard let todayDue = due(today), let previous = calendar.date(byAdding: .day, value: -1, to: today),
              let selected = todayDue <= now ? todayDue : due(previous), selected <= now else {
            throw WorkshopPlatformError.invalid("无法计算此时区的每日计划。")
        }
        let fields = calendar.dateComponents([.year, .month, .day], from: selected)
        let day = String(format: "%04d-%02d-%02d", fields.year!, fields.month!, fields.day!)
        return (timeZoneID + ":" + day, selected)
    }
}

/// App-running-only daily schedules. It submits the latest elapsed logical
/// period once, rather than replaying every missed day after sleep or exit.
@MainActor final class WorkshopDailyScheduler: ObservableObject {
    typealias Submit = @MainActor (WorkshopJobRequest) throws -> WorkshopJobReceipt
    private struct Store: Codable { var version = 1; var schedules: [WorkshopDailySchedule] }
    @Published private(set) var schedules: [WorkshopDailySchedule] = []
    @Published private(set) var message: String?
    private let file: URL
    private let submit: Submit
    private var active = false
    private var storageValid = true
    private var timer: Task<Void, Never>?
    init(directory: URL, submit: @escaping Submit) {
        file = directory.appendingPathComponent("daily-schedules-v1.json"); self.submit = submit
        do {
            if let store = try WorkshopPlatformStorage.read(Store.self, from: file, maximum: 262_144) {
                guard store.version == 1, store.schedules.count <= 128,
                      Set(store.schedules.map(\.key)).count == store.schedules.count else {
                    throw WorkshopPlatformError.storage("计划配置无效。")
                }
                for schedule in store.schedules { try schedule.validate() }
                schedules = store.schedules
            }
        } catch { storageValid = false; message = "每日计划无法读取，未启动任何计划；原文件已保留。" }
    }
    func configure(_ declarations: [WorkshopDailySchedule]) throws {
        guard declarations.count <= 128, Set(declarations.map(\.key)).count == declarations.count else {
            throw WorkshopPlatformError.invalid("每日计划数量过多或身份重复。")
        }
        let values = try declarations.map { declaration -> WorkshopDailySchedule in
            try declaration.validate()
            var value = declaration; value.enabled = false; value.enabledAt = nil; value.lastPeriodID = nil; value.lastSubmittedAt = nil
            if let old = schedules.first(where: { $0.key == value.key && $0.packageDigest == value.packageDigest
                && $0.operationID == value.operationID && $0.timeZoneID == value.timeZoneID
                && $0.hour == value.hour && $0.minute == value.minute }) {
                value.enabled = old.enabled; value.enabledAt = old.enabledAt
                value.lastPeriodID = old.lastPeriodID; value.lastSubmittedAt = old.lastSubmittedAt
            }
            return value
        }
        try persist(values); refreshTimer()
    }
    func setEnabled(id: String, instanceID: UUID, enabled: Bool, now: Date = Date()) throws {
        var values = schedules
        guard let index = values.firstIndex(where: { $0.id == id && $0.instanceID == instanceID }) else {
            throw WorkshopPlatformError.invalid("每日计划不存在。")
        }
        if enabled && !values[index].enabled { values[index].enabledAt = now }
        values[index].enabled = enabled
        try persist(values); refreshTimer()
    }
    func start() { active = true; refreshTimer() }
    func stop() { active = false; timer?.cancel(); timer = nil }
    func tick(now: Date = Date()) throws {
        guard active, storageValid else { return }
        for value in schedules where value.enabled {
            let due = try value.latestDue(now: now)
            guard due.periodID != value.lastPeriodID else { continue }
            guard value.enabledAt.map({ due.date >= $0 }) ?? true,
                  value.lastSubmittedAt.map({ due.date > $0 }) ?? true else { continue }
            let requestID = "daily_" + WorkshopPlatformStorage.digest(Data((value.key + ":" + value.packageDigest + ":" + due.periodID).utf8))
            let request = WorkshopJobRequest(requestID: requestID, instanceID: value.instanceID, widgetID: value.widgetID,
                packageVersion: value.packageVersion, packageDigest: value.packageDigest, operationID: value.operationID,
                origin: .schedule, periodID: due.periodID, scheduleID: value.id)
            _ = try submit(request)
            var values = schedules
            guard let index = values.firstIndex(where: { $0.key == value.key && $0.packageDigest == value.packageDigest && $0.enabled }) else { continue }
            values[index].lastPeriodID = due.periodID; values[index].lastSubmittedAt = now
            // If this write fails, Jobs' deterministic request ID still prevents
            // a second execution when this same logical period is retried.
            try persist(values)
        }
    }
    private func persist(_ values: [WorkshopDailySchedule]) throws {
        guard storageValid else { throw WorkshopPlatformError.storage(message ?? "每日计划不可用。") }
        try WorkshopPlatformStorage.write(Store(schedules: values), to: file, maximum: 262_144)
        schedules = values
    }
    private func refreshTimer() {
        timer?.cancel(); timer = nil
        guard active, storageValid, schedules.contains(where: \.enabled) else { return }
        timer = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                do { try self.tick() } catch { self.message = "每日计划尚未提交或保存，将在 App 运行时重试。" }
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
            }
        }
    }
}
