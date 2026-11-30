import AppKit
import Combine
import Foundation

/// The host owns installations, credentials and invocation provenance. Package
/// declarations describe a request; only these private controls enable it.
@MainActor final class WorkshopPlatformRuntime: ObservableObject {
    private struct Configuration: Codable {
        var digest: String
        var modelSourceID: String?
        var customModel: WorkshopInstanceModelBinding?
        var grants: [WorkshopInvocationGrant] = []
        var programs: [String: WorkshopExecutionBinding] = [:]
        var applicationEnabled: Bool? = nil
    }
    private struct Document: Codable {
        var version = 1
        var instances: [String: Configuration] = [:]
        var ingressEnabled = false
    }
    @Published private(set) var message: String?
    @Published private(set) var revision = 0
    @Published private(set) var ingressEnabled = false
    @Published private(set) var configurationNeedsSave = false
    let jobs: WorkshopJobCoordinator
    let ingress: WorkshopIngressStore
    let ingressServer: WorkshopIngressServer
    private weak var store: WidgetWorkshopStore?
    private let root: URL
    private var document = Document()
    private var readable = true
    private var started = false
    private var lastTopology: String?
    private var blockedInstances = Set<UUID>()
    private var blockedScheduleKeys = Set<String>()
    private var privateConfigurationDirty = false
    private func updatePendingSave() { configurationNeedsSave = privateConfigurationDirty || !blockedScheduleKeys.isEmpty }
    private var subscriptions = Set<AnyCancellable>()
    lazy var scheduler = WorkshopDailyScheduler(directory: root) { [weak self] request in
        guard let self else { throw WorkshopPlatformError.unavailable("组件任务服务不可用。") }
        return try self.submit(request)
    }

    init(store: WidgetWorkshopStore, directory: URL) {
        self.store = store; root = directory
        jobs = WorkshopJobCoordinator(directory: directory)
        ingress = WorkshopIngressStore(directory: directory)
        ingressServer = WorkshopIngressServer(store: ingress)
        do {
            document = try WorkshopPlatformStorage.read(Document.self,
                from: directory.appendingPathComponent("configuration-v1.json"), maximum: 1_048_576) ?? Document()
            guard document.version == 1, document.instances.count <= 256 else {
                throw WorkshopPlatformError.storage("组件任务配置无效，原文件已保留。")
            }
        } catch { readable = false; message = error.localizedDescription }
        ingress.isBindingCurrent = { [weak self] binding in
            guard let self, self.readable, let instance = self.currentInstance(binding.instanceID),
                  let identity = try? self.identity(instance), identity.packageDigest == binding.packageDigest,
                  let definition = self.store?.manifest(binding.widgetID)?.platform,
                  definition.datasets?.contains(where: { $0.id == binding.datasetID }) == true else { return false }
            return identity.packageID == binding.widgetID && identity.packageVersion == binding.packageVersion
        }
        ingress.onCommit = { [weak self] receipt in await self?.deliverIngress(receipt) ?? false }
        jobs.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &subscriptions)
        scheduler.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &subscriptions)
        ingressServer.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &subscriptions)
        store.$revision.dropFirst().sink { [weak self] _ in Task { @MainActor in self?.reconcileIfStarted() } }.store(in: &subscriptions)
        IslandWidgetPreferences.shared.$configuration.dropFirst().sink { [weak self] _ in Task { @MainActor in self?.reconcileIfStarted() } }.store(in: &subscriptions)
    }

    func applicationEnabled(for instance: WidgetInstance) -> Bool {
        guard readable, !blockedInstances.contains(instance.id), let config = try? configuration(instance),
              config.applicationEnabled == true, let current = try? identity(instance), config.digest == current.packageDigest else { return false }
        return true
    }
    func setApplicationEnabled(_ enabled: Bool, instance: WidgetInstance) throws {
        guard store?.manifest(instance.kind.pluginID)?.application != nil else { throw WorkshopPlatformError.unauthorized }
        var config = try configuration(instance); config.applicationEnabled = enabled
        if !enabled { store?.stopApplication(instance.id) }
        try save(config, instance: instance, revoking: !enabled)
        store?.applicationConfigurationChanged()
        revision &+= 1
    }

    func start() {
        guard !started, readable else { return }
        started = true
        store?.startApplicationBackground()
        do {
            try reconcile()
            scheduler.start()
            if document.ingressEnabled { ingressServer.setEnabled(true); ingressEnabled = true }
            Task { [weak self] in
                guard let self else { return }
                do {
                    try await self.jobs.recover(deliver: self.delivery)
                    try await self.ingress.recoverPending()
                }
                catch { self.message = error.localizedDescription }
            }
        } catch { started = false; scheduler.stop(); message = error.localizedDescription }
    }
    func stop() { store?.stopAllApplications(); WorkshopExecutionService.shutdownForHostExit(); started = false; scheduler.stop(); jobs.shutdown(); ingressServer.setEnabled(false); ingressEnabled = false }

    func reconcile() throws {
        guard readable, let store else { throw WorkshopPlatformError.storage(message ?? "组件平台配置不可用。") }
        store.reconcileApplicationBackground()
        let topology = IslandWidgetPreferences.shared.configuration.widgets.compactMap { instance -> String? in
            guard let identity = try? store.invocationIdentity(instance) else { return nil }
            return instance.id.uuidString + ":" + identity.packageDigest + ":" + String(store.disabled.contains(instance.kind.pluginID))
        }.sorted().joined(separator: "|")
        guard lastTopology != topology else { return }
        var schedules: [WorkshopDailySchedule] = []
        var datasets: [WorkshopDatasetBinding] = []
        for instance in IslandWidgetPreferences.shared.configuration.widgets {
            guard !store.disabled.contains(instance.kind.pluginID), let manifest = store.manifest(instance.kind.pluginID),
                  let definition = manifest.platform, let identity = try? store.invocationIdentity(instance) else { continue }
            for value in definition.schedules ?? [] {
                schedules.append(.init(id: value.id, instanceID: instance.id, widgetID: manifest.id,
                    packageVersion: manifest.version, packageDigest: identity.packageDigest, operationID: value.operationID,
                    title: value.title, hour: value.hour, minute: value.minute, timeZoneID: value.timeZone))
            }
            for value in definition.datasets ?? [] {
                datasets.append(.init(instanceID: instance.id, widgetID: manifest.id, packageVersion: manifest.version,
                    packageDigest: identity.packageDigest, datasetID: value.id, schema: try JSONEncoder().encode(value.recordSchema),
                    maxRecords: value.maxRecords))
            }
        }
        // Revocation and cancellation cannot depend on a successful disk write
        // of the independent schedule configuration.
        let invalidInstances = Set(jobs.receipts.filter { receipt in
            !receipt.status.isTerminal && currentInstance(receipt.instanceID).flatMap({ try? identity($0) })?.packageDigest != receipt.packageDigest
        }.map(\.instanceID))
        for id in invalidInstances { jobs.interrupt(instanceID: id) }
        try ingress.configure(bindings: [])
        try ingress.configure(bindings: datasets)
        do { try scheduler.configure(schedules) }
        catch { scheduler.stop(); throw error }
        lastTopology = topology
        revision &+= 1
    }

    func grants(for instance: WidgetInstance) -> [WorkshopInvocationGrant] {
        guard readable, !blockedInstances.contains(instance.id), let identity = try? store?.invocationIdentity(instance),
              let config = document.instances[instance.id.uuidString], config.digest == identity.packageDigest else { return [] }
        return config.grants
    }
    func modelSourceID(for instance: WidgetInstance) -> String? { readable ? document.instances[instance.id.uuidString]?.modelSourceID : nil }
    func availableModelSources(for instance: WidgetInstance) -> [WorkshopModelSource] {
        var values = WorkshopModelBridge.sources()
        if readable, let binding = document.instances[instance.id.uuidString]?.customModel, binding.instanceID == instance.id {
            values.append(binding.source)
        }
        return values
    }
    func modelSources(for instance: WidgetInstance) -> [WorkshopModelSource] {
        availableModelSources(for: instance).filter { $0.id == modelSourceID(for: instance) }
    }
    func setModelSource(_ id: String?, instance: WidgetInstance) throws {
        guard id == nil || availableModelSources(for: instance).contains(where: { $0.id == id }) else {
            throw WorkshopPlatformError.unavailable("所选模型来源已变化，请重新选择。")
        }
        var config = try configuration(instance)
        guard config.modelSourceID != id else { return }
        config.modelSourceID = id
        config.grants.removeAll { $0.effectTypes.contains("model.request") }
        cancelModelJobs(instance)
        try save(config, instance: instance, revoking: true)
        try pauseModelSchedules(instance)
    }
    func operationEnabled(_ operationID: String, source: WorkshopInvocationSource, instance: WidgetInstance) -> Bool {
        grants(for: instance).contains { $0.operationID == operationID && $0.origins.contains(source) && !$0.revoked && ($0.expiresAt == nil || $0.expiresAt! > Date()) }
    }
    func setOperationEnabled(_ operationID: String, source: WorkshopInvocationSource, instance: WidgetInstance, enabled: Bool) throws {
        guard let manifest = store?.manifest(instance.kind.pluginID),
              let operation = manifest.platform?.operations.first(where: { $0.id == operationID }),
              operation.origins.contains(source.operationOrigin), source.requiresGrant else {
            throw WorkshopPlatformError.invalid("组件没有声明此来源的业务操作。")
        }
        var config = try configuration(instance)
        config.grants.removeAll { $0.operationID == operationID && $0.origins.contains(source) }
        if enabled {
            var resources = Set<WorkshopInvocationResource>()
            if operation.modelGeneration {
                guard let model = modelSources(for: instance).first else {
                    throw WorkshopPlatformError.unavailable("请先选择当前实例的模型来源。")
                }
                resources.insert(.init(kind: "modelSource", id: model.id, instanceID: instance.id))
            }
            if let task = operation.localExecutionTaskID {
                guard config.programs[task] != nil else { throw WorkshopPlatformError.unavailable("请先为本机任务选择程序并确认高级连接器权限。") }
                resources.insert(.init(kind: "executionTask", id: task, instanceID: instance.id))
            }
            config.grants.append(.init(identity: try ownerIdentity(instance), operationID: operationID, origins: [source],
                effectTypes: Set(operation.effects), capabilityIDs: Set(WorkshopInvocationPolicy.bindings.map(\.id)), resources: resources))
        }
        if !enabled {
            for receipt in jobs.receipts where receipt.instanceID == instance.id && receipt.operationID == operationID
                && receipt.origin.rawValue == source.operationOrigin && !receipt.status.isTerminal { interruptReceipt(receipt) }
        }
        try save(config, instance: instance, revoking: !enabled)
    }
    func isScheduleEnabled(_ schedule: WorkshopDailySchedule) -> Bool {
        !blockedScheduleKeys.contains(schedule.key) && (scheduler.schedules.first { $0.key == schedule.key }?.enabled ?? false)
    }
    private func pauseSchedules(_ schedules: [WorkshopDailySchedule]) throws {
        for schedule in schedules {
            blockedScheduleKeys.insert(schedule.key)
            for receipt in jobs.receipts where receipt.instanceID == schedule.instanceID && receipt.scheduleID == schedule.id
                && !receipt.status.isTerminal { interruptReceipt(receipt) }
        }
        updatePendingSave(); revision &+= 1
        for schedule in schedules {
            try scheduler.setEnabled(id: schedule.id, instanceID: schedule.instanceID, enabled: false)
            blockedScheduleKeys.remove(schedule.key); updatePendingSave()
        }
    }
    func setScheduleEnabled(_ schedule: WorkshopDailySchedule, instance: WidgetInstance, enabled: Bool) throws {
        guard schedule.instanceID == instance.id else { throw WorkshopPlatformError.unauthorized }
        if enabled {
            let wasGranted = operationEnabled(schedule.operationID, source: .schedule, instance: instance)
            try setOperationEnabled(schedule.operationID, source: .schedule, instance: instance, enabled: true)
            do { try scheduler.setEnabled(id: schedule.id, instanceID: instance.id, enabled: true) }
            catch {
                if !wasGranted { try? setOperationEnabled(schedule.operationID, source: .schedule, instance: instance, enabled: false) }
                throw error
            }
            blockedScheduleKeys.remove(schedule.key); updatePendingSave()
        } else {
            try pauseSchedules([schedule])
            let otherEnabled = scheduler.schedules.contains { $0.instanceID == instance.id && $0.operationID == schedule.operationID && isScheduleEnabled($0) }
            if !otherEnabled { try setOperationEnabled(schedule.operationID, source: .schedule, instance: instance, enabled: false) }
        }
        revision &+= 1
    }

    func bindProgram(_ program: URL, task: WorkshopLocalExecutionTask, instance: WidgetInstance, acknowledgesUnrestrictedAccess: Bool) throws {
        var config = try configuration(instance)
        config.programs[task.id] = try .make(programURL: program, task: task, identity: ownerIdentity(instance),
                                           acknowledgesUnrestrictedAccess: acknowledgesUnrestrictedAccess)
        let operations = executionOperations(taskID: task.id, instance: instance)
        config.grants.removeAll { operations.contains($0.operationID) }
        interruptExecution(taskID: task.id, instance: instance)
        try save(config, instance: instance, revoking: true)
        try pauseExecution(taskID: task.id, instance: instance)
    }
    func hasProgram(taskID: String, instance: WidgetInstance) -> Bool { (try? configuration(instance).programs[taskID]) != nil }
    func removeProgram(taskID: String, instance: WidgetInstance) throws {
        var config = try configuration(instance); config.programs[taskID] = nil
        let operations = executionOperations(taskID: taskID, instance: instance)
        config.grants.removeAll { operations.contains($0.operationID) }
        interruptExecution(taskID: taskID, instance: instance)
        try save(config, instance: instance, revoking: true); try pauseExecution(taskID: taskID, instance: instance)
    }

    @discardableResult func run(operationID: String, instance: WidgetInstance) throws -> WorkshopJobReceipt {
        let identity = try identity(instance)
        return try submit(.init(requestID: "job-" + UUID().uuidString.lowercased(), instanceID: instance.id,
            widgetID: identity.packageID, packageVersion: identity.packageVersion, packageDigest: identity.packageDigest,
            operationID: operationID, origin: .user))
    }
    @discardableResult func submit(_ request: WorkshopJobRequest) throws -> WorkshopJobReceipt {
        let (instance, _) = try authorize(request)
        return try jobs.submit(request, execute: { [weak self] request in
            guard let self, let store = self.store else { throw CancellationError() }
            let (_, context) = try self.authorize(request)
            return try await store.performPlatformOperation(request, instance: instance, context: context) { effects in
                let (_, freshContext) = try self.authorize(request)
                let result = try await self.execute(effects, instance: instance, context: freshContext)
                _ = try self.authorize(request)
                return result
            }
        }, deliver: delivery)
    }
    /// A native control already evaluated its handler. Queue its prepared effect
    /// instead of evaluating the same user event a second time.
    func submitPrepared(_ effect: WorkshopEffect, instance: WidgetInstance, context: WorkshopInvocationContext) throws {
        guard let operationID = context.operationID else { throw WorkshopPlatformError.unauthorized }
        let identity = try identity(instance)
        let value = try JSONEncoder().encode(effect)
        let input = try JSONSerialization.data(withJSONObject: ["effect": try JSONSerialization.jsonObject(with: value)])
        let requestID = effect.type == "model.request" ? try WorkshopModelRequest.decode(effect.value).requestID
            : try WorkshopExecRequest.decode(effect.value).requestID
        let request = WorkshopJobRequest(requestID: requestID, instanceID: instance.id,
            widgetID: identity.packageID, packageVersion: identity.packageVersion, packageDigest: identity.packageDigest,
            operationID: operationID, origin: .user, input: input)
        _ = try jobs.submit(request, execute: { [weak self] _ in
            guard let self else { throw CancellationError() }
            return try await self.execute([effect], instance: instance, context: context)
        }, deliver: delivery)
    }
    func execute(_ effects: [WorkshopEffect], instance: WidgetInstance, context: WorkshopInvocationContext) async throws -> Data {
        guard let manifest = store?.manifest(instance.kind.pluginID), effects.count <= 1 else {
            throw WorkshopPlatformError.invalid("一个平台任务最多发起一次模型或程序执行。")
        }
        try WorkshopInvocationPolicy.validateIdentity(context, expected: identity(instance))
        try WorkshopInvocationPolicy.authorizeEffects(effects, manifest: manifest, context: context,
            grants: grants(for: instance), executionHandlerAvailable: true)
        guard let effect = effects.first else { return Data("{}".utf8) }
        let result: Data
        switch effect.type {
        case "model.request":
            let request = try WorkshopModelRequest.decode(effect.value)
            guard modelSources(for: instance).contains(where: { $0.id == request.sourceID }) else {
                throw WorkshopPlatformError.unavailable("模型来源没有绑定到当前实例，或端点/模型已变化。")
            }
            let generate = try modelGenerator(for: request, instance: instance)
            let text: String
            do { text = try await generate() }
            catch is CancellationError { throw CancellationError() }
            catch { throw WorkshopPlatformError.unavailable("模型任务未完成，请检查所选来源、账户与网络；已有记录保持不变。") }
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.utf8.count <= WorkshopModelRequest.maximumOutputBytes else {
                throw WorkshopPlatformError.invalid("模型结果为空或超过任务输出上限。")
            }
            result = try JSONSerialization.data(withJSONObject: ["kind": "model", "requestID": request.requestID,
                "sourceID": request.sourceID, "text": text])
        case "exec.request":
            let request = try WorkshopExecRequest.decode(effect.value)
            guard let task = manifest.platform?.localExecution?.first(where: { $0.id == request.taskID }),
                  let binding = try configuration(instance).programs[task.id] else {
                throw WorkshopPlatformError.unavailable("本机任务尚未绑定已确认的程序。")
            }
            result = try await WorkshopExecutionService.shared.execute(task: task, binding: binding,
                identity: context.identity, requestID: request.requestID)
            if let value = try JSONSerialization.jsonObject(with: result) as? [String: Any],
               let exitCode = value["exitCode"] as? Int, exitCode != 0 {
                throw WorkshopJobExecutionFailure(message: "程序已退出（状态码 \(exitCode)）。", result: result)
            }
        default: throw WorkshopPlatformError.invalid("此操作不是异步模型或本机任务。")
        }
        try Task.checkCancellation()
        try WorkshopInvocationPolicy.validateIdentity(context, expected: identity(instance))
        try WorkshopInvocationPolicy.authorizeEffects(effects, manifest: manifest, context: context,
            grants: grants(for: instance), executionHandlerAvailable: true)
        return result
    }

    func cancel(_ receipt: WorkshopJobReceipt) {
        Task { do { try await jobs.cancel(requestID: receipt.requestID, instanceID: receipt.instanceID, deliver: delivery) }
               catch { message = error.localizedDescription } }
    }
    func retryDelivery(_ receipt: WorkshopJobReceipt) {
        Task { do { try await jobs.retryDelivery(requestID: receipt.requestID, instanceID: receipt.instanceID, deliver: delivery) }
               catch { message = error.localizedDescription } }
    }
    private var delivery: WorkshopJobCoordinator.Delivery {
        { [weak self] receipt in await self?.store?.deliverPlatformJob(receipt) ?? false }
    }
    private func authorize(_ request: WorkshopJobRequest) throws -> (WidgetInstance, WorkshopInvocationContext) {
        guard readable, !blockedInstances.contains(request.instanceID) else { throw WorkshopPlatformError.unauthorized }
        guard let instance = currentInstance(request.instanceID), let manifest = store?.manifest(instance.kind.pluginID),
              !store!.disabled.contains(manifest.id) else { throw WorkshopPlatformError.unauthorized }
        let identity = try identity(instance)
        guard identity.packageID == request.widgetID, identity.packageVersion == request.packageVersion,
              identity.packageDigest == request.packageDigest else { throw WorkshopPlatformError.unauthorized }
        let source: WorkshopInvocationSource
        switch request.origin { case .user: source = .userAction; case .schedule: source = .schedule; case .agent: source = .agent; case .ingress: source = .ingress }
        if request.origin == .schedule {
            guard scheduler.schedules.contains(where: { $0.instanceID == request.instanceID && $0.id == request.scheduleID
                && $0.operationID == request.operationID && isScheduleEnabled($0) && $0.packageDigest == request.packageDigest }) else {
                throw WorkshopPlatformError.unauthorized
            }
        }
        let context = WorkshopInvocationContext(identity: identity, source: source, operationID: request.operationID)
        try WorkshopInvocationPolicy.authorizeOperation(manifest: manifest, context: context, grants: grants(for: instance))
        return (instance, context)
    }
    private func currentInstance(_ id: UUID) -> WidgetInstance? { IslandWidgetPreferences.shared.configuration.widgets.first { $0.id == id } }
    private func requireOwnedInstance(_ instance: WidgetInstance) throws {
        guard currentInstance(instance.id)?.kind.pluginID == instance.kind.pluginID else { throw WorkshopPlatformError.unauthorized }
    }
    private func ownerIdentity(_ instance: WidgetInstance) throws -> WorkshopInvocationIdentity {
        try requireOwnedInstance(instance)
        guard let store else { throw WorkshopPlatformError.unauthorized }
        return try store.invocationIdentity(instance)
    }
    private func identity(_ instance: WidgetInstance) throws -> WorkshopInvocationIdentity {
        guard let store, !blockedInstances.contains(instance.id), currentInstance(instance.id)?.kind.pluginID == instance.kind.pluginID,
              !store.disabled.contains(instance.kind.pluginID) else { throw WorkshopPlatformError.unauthorized }
        return try store.invocationIdentity(instance)
    }
    private func reconcileIfStarted() {
        guard started else { return }
        do { try reconcile() } catch { message = error.localizedDescription }
    }
    private func configuration(_ instance: WidgetInstance) throws -> Configuration {
        guard readable else { throw WorkshopPlatformError.storage(message ?? "平台配置不可用。") }
        let current = try ownerIdentity(instance)
        if let saved = document.instances[instance.id.uuidString], saved.digest == current.packageDigest { return saved }
        return Configuration(digest: current.packageDigest, modelSourceID: document.instances[instance.id.uuidString]?.modelSourceID,
                             customModel: document.instances[instance.id.uuidString]?.customModel)
    }
    private func save(_ config: Configuration, instance: WidgetInstance, revoking: Bool = false) throws {
        guard readable else { throw WorkshopPlatformError.storage(message ?? "平台配置不可用。") }
        var next = document; next.instances[instance.id.uuidString] = config
        guard next.instances.count <= 256 else { throw WorkshopPlatformError.storage("组件实例配置超过上限。") }
        if revoking { document = next; blockedInstances.insert(instance.id) }
        do { try WorkshopPlatformStorage.write(next, to: root.appendingPathComponent("configuration-v1.json"), maximum: 1_048_576) }
        catch {
            if revoking {
                jobs.interrupt(instanceID: instance.id); store?.cancelInstanceModelRequests(instance.id)
                privateConfigurationDirty = true; updatePendingSave()
                message = "本次运行已停止该实例的后台能力，但撤销配置未能保存；请修复磁盘后重试保存。"
                revision &+= 1
            }
            throw error
        }
        document = next; blockedInstances.removeAll(); privateConfigurationDirty = false; updatePendingSave(); revision &+= 1
    }
}

extension WorkshopPlatformRuntime {
    func setIngressEnabled(_ enabled: Bool) throws {
        guard readable else { throw WorkshopPlatformError.storage(message ?? "接入配置不可用。") }
        var next = document; next.ingressEnabled = enabled
        if !enabled { ingressServer.stop(); ingressEnabled = false; document = next }
        do { try WorkshopPlatformStorage.write(next, to: root.appendingPathComponent("configuration-v1.json"), maximum: 1_048_576) }
        catch {
            if !enabled { privateConfigurationDirty = true; updatePendingSave(); message = "本机接入已在本次运行关闭，但关闭配置未能保存。"; revision &+= 1 }
            throw error
        }
        document = next; blockedInstances.removeAll(); privateConfigurationDirty = false; updatePendingSave()
        ingressServer.setEnabled(enabled); ingressEnabled = enabled; revision &+= 1
    }
    func createIngressGrant(instance: WidgetInstance, datasetID: String, name: String) throws -> WorkshopIngressGrant {
        try reconcile()
        guard let manifest = store?.manifest(instance.kind.pluginID), manifest.platform?.datasets?.contains(where: { $0.id == datasetID }) == true else {
            throw WorkshopPlatformError.unauthorized
        }
        for operation in manifest.platform?.operations ?? [] where operation.origins.contains("ingress") {
            try setOperationEnabled(operation.id, source: .ingress, instance: instance, enabled: true)
        }
        return try ingressServer.createGrant(instanceID: instance.id, datasetID: datasetID, name: name)
    }
    func revokeIngress(_ id: UUID) throws { try ingressServer.revoke(id); revision &+= 1 }
    func datasetContext(instance: WidgetInstance) throws -> [String: Any] {
        try reconcile()
        guard let definition = store?.manifest(instance.kind.pluginID)?.platform else { return [:] }
        var result: [String: Any] = [:], budget = 262_144 - 8192
        for dataset in definition.datasets ?? [] {
            let records = try ingress.records(instanceID: instance.id, datasetID: dataset.id)
            var values: [[String: Any]] = []
            for record in records.suffix(100).reversed() {
                let value: [String: Any] = ["messageID": record.messageID,
                    "receivedAt": ISO8601DateFormatter().string(from: record.receivedAt),
                    "record": try JSONSerialization.jsonObject(with: record.record)]
                let size = try JSONSerialization.data(withJSONObject: value).count
                guard size + 128 <= budget else { break }
                budget -= size + 128; values.insert(value, at: 0)
            }
            result[dataset.id] = ["records": values, "totalCount": records.count, "truncated": values.count < records.count]
        }
        return result
    }
    private func deliverIngress(_ receipt: WorkshopIngressReceipt) async -> Bool {
        guard let instance = currentInstance(receipt.instanceID), let store,
              let manifest = store.manifest(instance.kind.pluginID),
              let identity = try? identity(instance), identity.packageDigest == receipt.packageDigest else { return false }
        let operations = manifest.platform?.operations.filter { $0.origins.contains("ingress") } ?? []
        if operations.isEmpty {
            return await store.refreshFromIngress(instance: instance,
                deliveryKey: Self.ingressDeliveryKey(receipt, operationID: "render"))
        }
        var accepted = true
        for operation in operations {
            let context = WorkshopInvocationContext(identity: identity, source: .ingress, operationID: operation.id)
            do {
                try WorkshopInvocationPolicy.authorizeOperation(manifest: manifest, context: context, grants: grants(for: instance))
                let value = try JSONSerialization.data(withJSONObject: ["datasetID": receipt.datasetID,
                    "messageID": receipt.messageID, "sequence": receipt.sequence])
                let event = WorkshopSurfaceEvent(id: operation.eventID, value: String(decoding: value, as: UTF8.self),
                    source: "dataset." + receipt.datasetID, origin: "ingress", operationID: operation.id)
                let delivered = await store.sendPlatformEvent(event, instance: instance, context: context,
                    deliveryKey: Self.ingressDeliveryKey(receipt, operationID: operation.id))
                accepted = accepted && delivered
            } catch { message = error.localizedDescription; accepted = false }
        }
        return accepted
    }
    /// MCP clients must additionally hold the existing write-capable client
    /// authorization. This list only exposes explicitly enabled operations.
    func agentOperations() -> [[String: Any]] {
        guard readable, let store else { return [] }
        return IslandWidgetPreferences.shared.configuration.widgets.flatMap { instance -> [[String: Any]] in
            guard let manifest = store.manifest(instance.kind.pluginID), !store.disabled.contains(manifest.id) else { return [] }
            return (manifest.platform?.operations ?? []).filter {
                operationEnabled($0.id, source: .agent, instance: instance)
            }.map { ["instanceID": instance.id.uuidString, "widgetID": manifest.id,
                     "operationID": $0.id, "title": $0.title ?? $0.id] }
        }
    }
    func agentInvoke(instanceID: UUID, operationID: String, requestID: String, input: Data = Data("{}".utf8)) throws -> WorkshopJobReceipt {
        guard let instance = currentInstance(instanceID) else { throw WorkshopPlatformError.unauthorized }
        let identity = try identity(instance)
        return try submit(.init(requestID: requestID, instanceID: instanceID, widgetID: identity.packageID,
            packageVersion: identity.packageVersion, packageDigest: identity.packageDigest, operationID: operationID, origin: .agent, input: input))
    }
}

extension WorkshopPlatformRuntime {
    static func agentRequestID(clientID: UUID, request: String) -> String {
        "agent-" + clientID.uuidString.lowercased().replacingOccurrences(of: "-", with: "") + "-"
            + WorkshopPlatformStorage.digest(Data(request.utf8)).prefix(32)
    }
    func agentReceipt(instanceID: UUID, requestID: String) -> WorkshopJobReceipt? {
        guard let instance = currentInstance(instanceID), let identity = try? identity(instance),
              let receipt = jobs.receipt(requestID: requestID, instanceID: instanceID), receipt.origin == .agent,
              identity.packageDigest == receipt.packageDigest,
              operationEnabled(receipt.operationID, source: .agent, instance: instance) else { return nil }
        return receipt
    }
    func cancelAgentJobs(clientID: UUID) {
        let prefix = "agent-" + clientID.uuidString.lowercased().replacingOccurrences(of: "-", with: "") + "-"
        for receipt in jobs.receipts where receipt.origin == .agent && receipt.requestID.hasPrefix(prefix) && !receipt.status.isTerminal {
            cancel(receipt)
        }
    }
}

extension WorkshopPlatformRuntime {
    func configureOwnModel(instance: WidgetInstance, endpoint: String, model: String, apiKey: String) throws {
        var config = try configuration(instance)
        let previous = config.customModel
        let binding = try WorkshopInstanceModelBinding.make(instanceID: instance.id, endpoint: endpoint, model: model, apiKey: apiKey)
        config.customModel = binding; config.modelSourceID = binding.sourceID
        config.grants.removeAll { $0.effectTypes.contains("model.request") }
        cancelModelJobs(instance)
        let oldSelection = document.instances[instance.id.uuidString]?.modelSourceID
        do { try save(config, instance: instance, revoking: true) }
        catch {
            document.instances[instance.id.uuidString]?.customModel = previous
            document.instances[instance.id.uuidString]?.modelSourceID = oldSelection
            try? binding.removeCredential()
            throw error
        }
        try pauseModelSchedules(instance)
        if let previous { do { try previous.removeCredential() } catch { message = "新来源已保存，旧来源凭据未能清理，请在 Keychain 中检查。" } }
    }
    func removeOwnModel(instance: WidgetInstance) throws {
        var config = try configuration(instance)
        guard let previous = config.customModel else { return }
        config.customModel = nil
        if config.modelSourceID == previous.sourceID { config.modelSourceID = nil }
        config.grants.removeAll { $0.effectTypes.contains("model.request") }
        cancelModelJobs(instance)
        try save(config, instance: instance, revoking: true); try pauseModelSchedules(instance)
        do { try previous.removeCredential() }
        catch { message = "实例模型来源已撤销，原凭据未能从 Keychain 清理。" }
    }
    func hasOwnModel(instance: WidgetInstance) -> Bool { document.instances[instance.id.uuidString]?.customModel != nil }
    private func pauseModelSchedules(_ instance: WidgetInstance) throws {
        let operations = Set((store?.manifest(instance.kind.pluginID)?.platform?.operations ?? []).filter(\.modelGeneration).map(\.id))
        try pauseSchedules(scheduler.schedules.filter { $0.instanceID == instance.id && operations.contains($0.operationID) })
    }
    private func cancelModelJobs(_ instance: WidgetInstance) {
        store?.cancelInstanceModelRequests(instance.id)
        let operations = Set((store?.manifest(instance.kind.pluginID)?.platform?.operations ?? []).filter(\.modelGeneration).map(\.id))
        for receipt in jobs.receipts where receipt.instanceID == instance.id && operations.contains(receipt.operationID) && !receipt.status.isTerminal { interruptReceipt(receipt) }
    }
    func programDescription(taskID: String, instance: WidgetInstance) -> String? {
        (try? configuration(instance).programs[taskID])?.programPath
    }
}

extension WorkshopPlatformRuntime {
    private func executionOperations(taskID: String, instance: WidgetInstance) -> Set<String> {
        Set((store?.manifest(instance.kind.pluginID)?.platform?.operations ?? []).filter { $0.localExecutionTaskID == taskID }.map(\.id))
    }
    private func pauseExecution(taskID: String, instance: WidgetInstance) throws {
        let operations = executionOperations(taskID: taskID, instance: instance)
        try pauseSchedules(scheduler.schedules.filter { $0.instanceID == instance.id && operations.contains($0.operationID) })
        for receipt in jobs.receipts where receipt.instanceID == instance.id && operations.contains(receipt.operationID)
            && !receipt.status.isTerminal { interruptReceipt(receipt) }
    }
}

extension WorkshopPlatformRuntime {
    func modelGenerator(for request: WorkshopModelRequest, instance: WidgetInstance) throws -> WorkshopModelRequestCoordinator.Generator {
        _ = try identity(instance)
        guard modelSources(for: instance).contains(where: { $0.id == request.sourceID }) else {
            throw WorkshopPlatformError.unavailable("模型来源没有绑定到当前实例，或端点/模型已变化。")
        }
        if let binding = try configuration(instance).customModel, binding.sourceID == request.sourceID {
            guard binding.instanceID == instance.id else { throw WorkshopPlatformError.unauthorized }
            return try binding.generator(for: request)
        }
        return WorkshopModelBridge.generator(for: request)
    }
}

extension WorkshopPlatformRuntime {
    func identityDigest(instance: WidgetInstance) throws -> String { try ownerIdentity(instance).packageDigest }
    func exportDataset(instance: WidgetInstance, datasetID: String) throws -> Data {
        try requireOwnedInstance(instance)
        return try ingress.exportDataset(instanceID: instance.id, datasetID: datasetID)
    }
    func clearDataset(instance: WidgetInstance, datasetID: String) throws {
        try requireOwnedInstance(instance)
        for grant in ingressServer.authorizations where grant.instanceID == instance.id && grant.datasetID == datasetID {
            try ingressServer.revoke(grant.id)
        }
        try ingress.clearDataset(instanceID: instance.id, datasetID: datasetID)
        Task { [weak self] in await self?.store?.refresh(instance: instance) }
        revision &+= 1
    }
    func exportJobs(instance: WidgetInstance) throws -> Data {
        try requireOwnedInstance(instance)
        return try jobs.exportReceipts(instanceID: instance.id)
    }
}

extension WorkshopPlatformRuntime {
    static func jobDeliveryKey(_ receipt: WorkshopJobReceipt) -> String {
        WorkshopPlatformStorage.digest(Data(("job:" + receipt.id + ":" + receipt.packageDigest + ":" + receipt.requestFingerprint).utf8))
    }
    static func ingressDeliveryKey(_ receipt: WorkshopIngressReceipt, operationID: String) -> String {
        let identity = receipt.deliveryID?.uuidString ?? (receipt.fingerprint + ":" + String(receipt.receivedAt.timeIntervalSinceReferenceDate.bitPattern))
        let value = "ingress:" + receipt.instanceID.uuidString + ":" + receipt.datasetID + ":" + receipt.packageDigest + ":" + identity + ":" + operationID
        return WorkshopPlatformStorage.digest(Data(value.utf8))
    }
    func pendingDeliveryKeys(instance: WidgetInstance) throws -> Set<String> {
        var keys = Set(jobs.receipts.filter { $0.instanceID == instance.id && $0.deliveredAt == nil }.map(Self.jobDeliveryKey))
        guard let definition = store?.manifest(instance.kind.pluginID)?.platform else { return keys }
        let operations = definition.operations.filter { $0.origins.contains("ingress") }.map(\.id)
        for dataset in definition.datasets ?? [] {
            for receipt in try ingress.records(instanceID: instance.id, datasetID: dataset.id) where receipt.deliveredAt == nil {
                for operation in operations.isEmpty ? ["render"] : operations { keys.insert(Self.ingressDeliveryKey(receipt, operationID: operation)) }
            }
        }
        return keys
    }
    func interruptPackage(_ id: String) {
        let ids = Set(jobs.receipts.filter { $0.widgetID == id && !$0.status.isTerminal }.map(\.instanceID))
        for instanceID in ids { jobs.interrupt(instanceID: instanceID) }
    }
}

extension WorkshopPlatformRuntime {
    private func interruptReceipt(_ receipt: WorkshopJobReceipt) {
        jobs.interrupt(instanceID: receipt.instanceID, requestID: receipt.requestID)
        Task { [weak self] in
            guard let self else { return }
            do { try await self.jobs.retryDelivery(requestID: receipt.requestID, instanceID: receipt.instanceID, deliver: self.delivery) }
            catch { self.message = error.localizedDescription }
        }
    }
    private func interruptExecution(taskID: String, instance: WidgetInstance) {
        let operations = executionOperations(taskID: taskID, instance: instance)
        for receipt in jobs.receipts where receipt.instanceID == instance.id && operations.contains(receipt.operationID)
            && !receipt.status.isTerminal { interruptReceipt(receipt) }
    }
    func retryConfigurationSave() throws {
        guard readable, configurationNeedsSave else { return }
        try WorkshopPlatformStorage.write(document, to: root.appendingPathComponent("configuration-v1.json"), maximum: 1_048_576)
        blockedInstances.removeAll(); privateConfigurationDirty = false; updatePendingSave()
        try pauseSchedules(scheduler.schedules.filter { blockedScheduleKeys.contains($0.key) })
        blockedScheduleKeys.formIntersection(Set(scheduler.schedules.map(\.key))); updatePendingSave(); message = nil
        lastTopology = nil
        try reconcile()
        if started { scheduler.start() }
        revision &+= 1
    }
}
