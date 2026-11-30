import AppKit
import Combine
import Foundation
import UniformTypeIdentifiers

/// One host-owned application instance. Web documents and native actions use
/// the same capability dispatcher; neither can manufacture host provenance.
@MainActor final class WorkshopApplicationSession: ObservableObject {
    let instance: WidgetInstance
    let digest: String
    let channel = WorkshopApplicationEventChannel()
    @Published private(set) var isActive = false
    @Published private(set) var activeOwner: UUID?
    @Published private(set) var suspended = false
    @Published private(set) var route = "/"
    @Published private(set) var navigationDepth = 1
    @Published var error: String?
    @Published var reloadToken = UUID()
    private weak var store: WidgetWorkshopStore?
    private let package: WorkshopPackage?
    private let storage: WorkshopApplicationStorage
    private let network: WorkshopApplicationNetwork
    private var location: WorkshopApplicationLocation?
    private var routes = ["/"]
    private var timers: [String: Task<Void, Never>] = [:]
    private var subscriptions = Set<String>()
    private var requests = Set<UUID>()
    private var networkStop: Task<Void, Never>?
    private var visible = false
    private let defaultOwner = UUID()
    private var rendererVisible = true
    private var rendererPhase: String?
    private var bridgeTasks: [UUID: Task<WorkshopJSON, Error>] = [:]
    private var disposed = false
    private var generation = UUID()
    private var openPanel: NSOpenPanel?
    private var savePanel: NSSavePanel?
    private var requestCount = 0
    private var requestWindow = ProcessInfo.processInfo.systemUptime
    private var requestsInWindow = 0
    private var emittedCount = 0
    private var lastEventWindow = Date()
    private var eventsInWindow = 0
    private var nativeTasks: [UUID: Task<Void, Never>] = [:]

    init(instance: WidgetInstance, store: WidgetWorkshopStore, directory: URL) {
        self.instance = instance; self.store = store
        package = store.package(instance.kind.pluginID)
        digest = (try? store.invocationIdentity(instance).packageDigest) ?? ""
        storage = WorkshopApplicationStorage(directory: directory)
        network = WorkshopApplicationNetwork(allowedHosts: Set(package?.manifest.permissions.network ?? []))
        suspended = store.applicationBackgroundIsPaused(instance.id)
    }
    var callbackGeneration: UUID { generation }
    var isDisposed: Bool { disposed }
    var isWeb: Bool { package?.manifest.application?.runtime == "web" }
    var files: [String: String] { package?.webFiles ?? [:] }
    var entry: String { package?.manifest.application?.entry ?? "index.html" }
    var identity: String { instance.id.uuidString + ":" + digest }
    var enabled: Bool { store?.platform.applicationEnabled(for: instance) == true }
    var declaredCapabilities: [String] { package?.manifest.application?.capabilities ?? [] }

    /// A card can read committed application state while its Web renderer is closed.
    /// This does not grant an unmounted renderer permission to perform bridge work.
    var canProjectState: Bool {
        guard !disposed, let store, declaredCapabilities.contains("state"), enabled,
              let current = try? store.invocationIdentity(instance), current.packageDigest == digest,
              !store.disabled.contains(instance.kind.pluginID) else { return false }
        return IslandWidgetPreferences.shared.configuration.widgets.contains {
            $0.id == instance.id && $0.kind.pluginID == instance.kind.pluginID
        }
    }
    func stateProjection() async throws -> WorkshopJSON? {
        try Task.checkCancellation()
        guard canProjectState else { return nil }
        let state = try await storage.dispatch(instanceID: instance.id, method: "state.get", params: [:])
        try Task.checkCancellation()
        guard canProjectState else { return nil }
        return state
    }
    func backgroundProjection() throws -> WorkshopJSON? {
        guard !disposed, declaredCapabilities.contains("background"), declaredCapabilities.contains("network"), enabled, let store,
              let current = try? store.invocationIdentity(instance), current.packageDigest == digest,
              !store.disabled.contains(instance.kind.pluginID),
              IslandWidgetPreferences.shared.configuration.widgets.contains(where: { $0.id == instance.id && $0.kind.pluginID == instance.kind.pluginID }) else { return nil }
        return try store.applicationBackgroundStatus(instance: instance, id: nil)
    }
    func prepareNotificationRoute() {
        routes = ["/"]; route = "/"; navigationDepth = 1
        emit("notifications.opened", data: .object(["path": .string("/")]))
    }
    func receiveBackgroundUpdate(_ value: WorkshopJSON) {
        guard !disposed, enabled else { return }
        channel.send("background.updated", data: value)
    }

    private func validate() throws {
        try Task.checkCancellation()
        guard !disposed, !suspended, let store, enabled,
              let current = try? store.invocationIdentity(instance), current.packageDigest == digest,
              !store.disabled.contains(instance.kind.pluginID),
              IslandWidgetPreferences.shared.configuration.widgets.contains(where: { $0.id == instance.id && $0.kind.pluginID == instance.kind.pluginID }) else {
            throw WorkshopPlatformError.unauthorized
        }
    }
    func wantsRenderer(_ owner: UUID) -> Bool {
        !disposed && visible && activeOwner == owner && !suspended && enabled
    }
    func isOwnerActive(_ owner: UUID) -> Bool { activeOwner == owner && isActive }
    func setVisible(_ value: Bool, owner: UUID? = nil) {
        guard !disposed else { return }
        let owner = owner ?? defaultOwner
        if value {
            if activeOwner != owner {
                cancelTransientWork()
                activeOwner = owner
                rendererPhase = nil; rendererVisible = true
            }
            visible = true
        } else {
            guard activeOwner == owner else { return }
            visible = false; activeOwner = nil
        }
        updateActivity()
    }
    private func updateActivity() {
        let active = visible && rendererVisible && !suspended && enabled && !disposed
        guard active != isActive else { return }
        if active {
            isActive = true
            emit("lifecycle", data: .object(["phase": .string("shown")]))
        } else {
            isActive = false
            cancelTransientWork()
        }
    }
    func setSuspended(_ value: Bool) {
        if !value, isWeb, error != nil { reload(); return }
        if !value, error != nil { error = nil }
        suspended = value
        if declaredCapabilities.contains("background") {
            store?.setApplicationBackgroundPaused(value, instance: instance)
            suspended = value || store?.applicationBackgroundIsPaused(instance.id) == true
        }
        updateActivity()
    }
    func lifecycle(_ phase: String, owner: UUID? = nil) {
        if let owner {
            guard activeOwner == owner, rendererPhase != phase else { return }
            rendererPhase = phase
            if phase == "hidden" || phase == "disposed" { rendererVisible = false; updateActivity() }
            else if phase == "shown" || phase == "ready" { rendererVisible = true; updateActivity() }
        }
        emit("lifecycle", data: .object(["phase": .string(phase)]))
    }
    func reload() {
        cancelTransientWork(); error = nil; suspended = false; rendererVisible = true; rendererPhase = nil; reloadToken = UUID()
        if declaredCapabilities.contains("background") {
            store?.setApplicationBackgroundPaused(false, instance: instance)
            suspended = store?.applicationBackgroundIsPaused(instance.id) == true
        }
        updateActivity()
        emit("lifecycle", data: .object(["phase": .string("reload")]))
    }
    func rendererFailed(_ message: String?) {
        if error != message { error = message }
        if message != nil, !suspended { setSuspended(true) }
    }
    func stop() {
        guard !disposed else { return }
        emit("lifecycle", data: .object(["phase": .string("disposed")]))
        disposed = true; visible = false; activeOwner = nil; isActive = false
        cancelTransientWork(); channel.receiver = nil
    }
    private func cancelTransientWork() {
        generation = UUID()
        store?.cancelApplicationCallbacks(instance.id)
        bridgeTasks.values.forEach { $0.cancel() }; bridgeTasks.removeAll(); requests.removeAll()
        timers.values.forEach { $0.cancel() }; timers.removeAll()
        nativeTasks.values.forEach { $0.cancel() }; nativeTasks.removeAll()
        location?.cancel()
        openPanel?.cancel(nil); openPanel = nil
        savePanel?.cancel(nil); savePanel = nil
        networkStop = Task { await network.stop() }
    }
    func dispatch(_ method: String, params: [String: WorkshopJSON]) async throws -> WorkshopJSON {
        try validate()
        guard bridgeTasks.count < 16 else { throw WorkshopPlatformError.unavailable("此应用同时进行的请求过多。") }
        let id = UUID()
        let work = Task { @MainActor in try await self.performDispatch(method, params: params) }
        bridgeTasks[id] = work
        defer { bridgeTasks[id] = nil }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }
    private func performDispatch(_ method: String, params: [String: WorkshopJSON]) async throws -> WorkshopJSON {
        try validate()
        guard let manifest = package?.manifest else { throw WorkshopPlatformError.unauthorized }
        let request = WorkshopApplicationBridgeRequest(id: "bridge-" + UUID().uuidString.lowercased(), method: method, params: params)
        try request.validate(manifest: manifest)
        let now = ProcessInfo.processInfo.systemUptime
        if now - requestWindow >= 1 { requestWindow = now; requestsInWindow = 0 }
        guard requestsInWindow < 120 else {
            rendererFailed("应用调用超过每秒120次，已暂停。请降低调用频率后恢复。")
            throw WorkshopPlatformError.unavailable("应用调用频率超过限制。")
        }
        requestsInWindow += 1
        guard requests.count < 16 else { throw WorkshopPlatformError.unavailable("此应用同时进行的请求过多。") }
        let token = generation, requestID = UUID()
        requests.insert(requestID); requestCount += 1
        defer { requests.remove(requestID) }
        let result: WorkshopJSON
        switch method {
        case "state.get", "state.set", "records.list", "records.get", "records.create", "records.update", "records.remove",
             "attachments.list", "attachments.read", "attachments.write", "attachments.remove":
            result = try await storage.dispatch(instanceID: instance.id, method: method, params: params)
        case "attachments.choose": result = try await chooseAttachment(params)
        case "attachments.export": result = try await exportAttachment(params)
        case "background.configure", "background.remove", "background.status":
            guard let store else { throw WorkshopPlatformError.unauthorized }
            if method != "background.status", !isActive { throw WorkshopPlatformError.unavailable("请在打开的应用中配置后台观察。") }
            if method == "background.configure" { result = try store.configureApplicationBackground(instance: instance, params: params) }
            else {
                try WorkshopApplicationValues.keys(params, ["id"])
                if method == "background.remove" { result = try store.removeApplicationBackground(instance: instance, id: string(params, "id")) }
                else { result = try store.applicationBackgroundStatus(instance: instance, id: params["id"].map { try WorkshopApplicationValues.string(["id": $0], "id") }) }
            }
        case "notifications.status", "notifications.authorize":
            try WorkshopApplicationValues.keys(params, [])
            guard package?.manifest.permissions.notifications == true, let store else { throw WorkshopPlatformError.unauthorized }
            if method == "notifications.authorize", !isActive { throw WorkshopPlatformError.unavailable("通知授权需要前台显式操作。") }
            result = await store.applicationNotificationStatus(instance: instance, authorize: method == "notifications.authorize")
        case "location.current":
            try WorkshopApplicationValues.keys(params, [])
            guard isActive else { throw WorkshopPlatformError.unavailable("请在打开的应用中使用当前位置。") }
            let service = location ?? WorkshopApplicationLocation()
            location = service
            result = try await service.current()
        case let name where name.hasPrefix("network."):
            guard isActive else { throw WorkshopPlatformError.unavailable("应用隐藏或已暂停，网络连接未启动。") }
            await networkStop?.value
            try validate()
            guard token == generation, isActive else { throw CancellationError() }
            let networkParams = try prepareNetworkParameters(method: method, params: params)
            result = try await network.dispatch(method: method, params: networkParams) { [weak self] type, value in
                Task { @MainActor [weak self] in
                    guard let self, self.generation == token, (try? self.validate()) != nil, self.isActive else { return }
                    self.emit(type, data: value)
                }
            }
        case "navigation.openExternal":
            try WorkshopApplicationValues.keys(params, ["url"])
            guard isActive, package?.manifest.permissions.openURL == true else { throw WorkshopPlatformError.unauthorized }
            let url = try WorkshopApplicationExternalURL.validate(WorkshopApplicationValues.string(params, "url"))
            guard NSWorkspace.shared.open(url) else { throw WorkshopPlatformError.unavailable("系统未能打开该网页。") }
            result = .object(["opened": .bool(true)])
        case "navigation.push", "navigation.replace", "navigation.back", "navigation.get":
            result = try navigate(method, params: params)
        case "timers.set": result = try setTimer(params)
        case "timers.clear":
            let id = try string(params, "id"); timers.removeValue(forKey: id)?.cancel(); result = .null
        case "events.subscribe":
            try WorkshopApplicationValues.keys(params, ["name"])
            let name = try eventName(params)
            guard subscriptions.count < 32 || subscriptions.contains(name) else { throw WorkshopPlatformError.invalid("事件订阅超过32个。") }
            subscriptions.insert(name); result = .null
        case "events.unsubscribe":
            try WorkshopApplicationValues.keys(params, ["name"])
            subscriptions.remove(try eventName(params)); result = .null
        case "events.emit":
            try WorkshopApplicationValues.keys(params, ["name", "data"])
            let name = try eventName(params)
            guard name.hasPrefix("app.") else { throw WorkshopPlatformError.invalid("作者事件必须以 app. 开头。") }
            emit(name, data: params["data"] ?? .null); result = .null
        case "resources.usage": result = try await hostUsage()
        case "resources.suspend":
            try WorkshopApplicationValues.keys(params, ["suspended"])
            if let flag = params["suspended"] { guard case .bool(true) = flag else { throw WorkshopPlatformError.invalid("只有宿主可以恢复应用。") } }
            setSuspended(true); return .object(["suspended": .bool(true)])
        default: throw WorkshopPlatformError.invalid("此应用方法尚未提供。")
        }
        try validate()
        guard token == generation else { throw CancellationError() }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.withoutEscapingSlashes]
        guard try encoder.encode(result).count <= 1_048_576 else {
            throw WorkshopPlatformError.invalid("应用响应超过1 MiB，请分页读取或使用流连接。")
        }
        if method == "state.set" {
            // Persistence has succeeded. Card projection is independent and must
            // never turn this acknowledgement into a failed/retried write.
            store?.applicationStateDidChange(instance: instance, digest: digest)
        }
        return result
    }
    func hostUsage() async throws -> WorkshopJSON {
        .object(["active": .bool(isActive), "suspended": .bool(suspended), "requests": .number(Double(requests.count)),
            "requestCount": .number(Double(requestCount)), "timers": .number(Double(timers.count)),
            "events": .number(Double(emittedCount)), "storage": try await storage.usage(instanceID: instance.id),
            "network": await network.usage(), "executionPolicy": .string("foreground-only"),
            "cpuMemoryAccounting": .string("unavailable")])
    }
    private func prepareNetworkParameters(method: String, params: [String: WorkshopJSON]) throws -> [String: WorkshopJSON] {
        guard method == "network.fetch" || method == "network.openStream" else { return params }
        guard let manifest = package?.manifest, case .string(let raw) = params["url"], let url = URL(string: raw),
              ["https", "wss"].contains(url.scheme?.lowercased() ?? ""), let host = url.host?.lowercased(),
              manifest.permissions.network.contains(host), url.user == nil, url.password == nil, url.port == nil || url.port == 443 else {
            throw WorkshopPlatformError.invalid("请求目标没有声明或不是受支持的安全地址。")
        }
        guard case .object(let headers) = params["headers"] else { return params }
        let allowed = Set(manifest.permissions.http?.secrets ?? [])
        var result = params, resolved = headers
        let pattern = try NSRegularExpression(pattern: #"\{\{secret\.([A-Za-z][A-Za-z0-9_]{0,39})\}\}"#)
        for (name, value) in headers {
            guard case .string(var text) = value else { continue }
            let matches = pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
            for match in matches.reversed() {
                guard let keyRange = Range(match.range(at: 1), in: text), let tokenRange = Range(match.range, in: text) else { continue }
                let key = String(text[keyRange])
                guard allowed.contains(key), let secret = WorkshopSecrets.value(widgetID: manifest.id, key: key, instanceID: instance.id) else {
                    throw WorkshopPlatformError.invalid("请先在组件配置中保存所声明的网络凭据。")
                }
                text.replaceSubrange(tokenRange, with: secret)
            }
            guard !text.contains("{{secret.") else { throw WorkshopPlatformError.invalid("网络凭据引用无效。") }
            resolved[name] = .string(text)
        }
        result["headers"] = .object(resolved)
        return result
    }
    private func navigate(_ method: String, params: [String: WorkshopJSON]) throws -> WorkshopJSON {
        try WorkshopApplicationValues.keys(params, method == "navigation.push" || method == "navigation.replace" ? ["path"] : [])
        if method == "navigation.push" || method == "navigation.replace" {
            let path = try string(params, "path")
            guard path.hasPrefix("/"), !path.hasPrefix("//"), path.utf8.count <= 512,
                  !path.contains(":"), !path.contains("\\"), !path.split(separator: "/").contains(".."), !path.unicodeScalars.contains(where: { $0.value < 32 }) else {
                throw WorkshopPlatformError.invalid("应用路由必须是相对应用路径。")
            }
            if method == "navigation.push" {
                guard routes.count < 32 else { throw WorkshopPlatformError.invalid("导航层数超过32层。") }
                routes.append(path)
            } else { routes[routes.count - 1] = path }
        } else if method == "navigation.back", routes.count > 1 { routes.removeLast() }
        route = routes.last ?? "/"; navigationDepth = routes.count
        let result: WorkshopJSON = .object(["path": .string(route), "depth": .number(Double(routes.count))])
        if method != "navigation.get" { emit("navigation", data: result) }
        return result
    }
    func back() { _ = try? navigate("navigation.back", params: [:]) }
    private func setTimer(_ params: [String: WorkshopJSON]) throws -> WorkshopJSON {
        try WorkshopApplicationValues.keys(params, ["id", "milliseconds", "repeats"])
        guard isActive else { throw WorkshopPlatformError.unavailable("应用隐藏或已暂停，计时器未启动。") }
        let id = try string(params, "id")
        guard id.range(of: "^[A-Za-z0-9][A-Za-z0-9_.-]{0,119}$", options: .regularExpression) != nil, timers.count < 16 || timers[id] != nil,
              case .number(let milliseconds) = params["milliseconds"], milliseconds.isFinite,
              (100...86_400_000).contains(milliseconds) else { throw WorkshopPlatformError.invalid("计时器范围为100毫秒到24小时，每实例最多16个。") }
        let repeats: Bool
        if case .bool(let value) = params["repeats"] { repeats = value } else { repeats = false }
        if repeats, milliseconds < 1000 { throw WorkshopPlatformError.invalid("重复计时器间隔至少1秒。") }
        timers[id]?.cancel()
        let token = generation
        timers[id] = Task { @MainActor [weak self] in
            repeat {
                do { try await Task.sleep(for: .milliseconds(milliseconds)); try Task.checkCancellation() } catch { return }
                guard let self, self.isActive, self.generation == token, (try? self.validate()) != nil else { return }
                self.emit("timer", data: .object(["id": .string(id), "now": .string(ISO8601DateFormatter().string(from: Date()))]))
                if !repeats { self.timers[id] = nil; return }
            } while !Task.isCancelled
        }
        return .object(["id": .string(id)])
    }
    private func emit(_ type: String, data: WorkshopJSON) {
        guard !disposed else { return }
        if Date().timeIntervalSince(lastEventWindow) >= 1 { lastEventWindow = Date(); eventsInWindow = 0 }
        if type != "lifecycle", eventsInWindow >= 64 {
            error = "应用事件超过每秒64条，已暂停计时器和连接。请降低事件频率后恢复。"
            suspended = true; isActive = false; cancelTransientWork()
            if declaredCapabilities.contains("background") { store?.setApplicationBackgroundPaused(true, instance: instance) }
            return
        }
        if type != "lifecycle" { eventsInWindow += 1 }
        emittedCount += 1
        if type.hasPrefix("app."), !subscriptions.contains(type) { return }
        channel.send(type, data: data)
        if !isWeb, enabled, type != "lifecycle" || isActive {
            store?.deliverApplicationEvent(instance: instance, type: type, data: data, digest: digest)
        }
    }
    func performNative(_ request: WorkshopApplicationBridgeRequest, requiresVisible: Bool = false) {
        guard !requiresVisible || isActive else { return }
        guard nativeTasks.count < 16 else { error = "此应用的待处理操作过多。"; return }
        let id = UUID()
        nativeTasks[id] = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.nativeTasks[id] = nil }
            guard !requiresVisible || self.isActive else { return }
            let response: WorkshopJSON
            do {
                let result = try await self.dispatch(request.method, params: request.params)
                response = .object(["id": .string(request.id), "result": result])
            } catch is CancellationError { return }
            catch {
                response = .object(["id": .string(request.id), "error": .object(["code": .string("application_error"), "message": .string(error.localizedDescription)])])
            }
            guard !Task.isCancelled, (try? self.validate()) != nil else { return }
            self.store?.deliverApplicationResult(instance: self.instance, response: response, digest: self.digest)
        }
    }
    private func string(_ params: [String: WorkshopJSON], _ key: String) throws -> String {
        guard case .string(let value) = params[key], !value.isEmpty else { throw WorkshopPlatformError.invalid("缺少应用参数：" + key) }
        return value
    }
    private func eventName(_ params: [String: WorkshopJSON]) throws -> String {
        let name = try string(params, "name")
        guard name.utf8.count <= 120, name.range(of: "^[A-Za-z][A-Za-z0-9_.-]*$", options: .regularExpression) != nil else {
            throw WorkshopPlatformError.invalid("事件名称无效。")
        }
        return name
    }
    private func chooseAttachment(_ params: [String: WorkshopJSON]) async throws -> WorkshopJSON {
        try WorkshopApplicationValues.keys(params, [])
        guard isActive, openPanel == nil else { throw WorkshopPlatformError.unavailable("请在打开的应用中选择附件。") }
        let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        openPanel = panel
        defer { if openPanel === panel { openPanel = nil } }
        let response = await withCheckedContinuation { continuation in panel.begin { continuation.resume(returning: $0) } }
        try validate(); try Task.checkCancellation()
        guard response == .OK, let url = panel.url else { throw CancellationError() }
        let scope = url.startAccessingSecurityScopedResource(); defer { if scope { url.stopAccessingSecurityScopedResource() } }
        let file = try FileHandle(forReadingFrom: url); defer { try? file.close() }
        let bytes = try file.read(upToCount: 524_289) ?? Data()
        guard bytes.count <= 524_288 else { throw WorkshopPlatformError.invalid("单个桥接附件最多512 KiB。") }
        return try await storage.dispatch(instanceID: instance.id, method: "attachments.write", params: ["name": .string(url.lastPathComponent),
            "mimeType": .string(UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"), "base64": .string(bytes.base64EncodedString())])
    }
    private func exportAttachment(_ params: [String: WorkshopJSON]) async throws -> WorkshopJSON {
        try WorkshopApplicationValues.keys(params, ["ref"])
        guard isActive, savePanel == nil else { throw WorkshopPlatformError.unavailable("请在打开的应用中导出附件。") }
        let token = generation
        let value = try await storage.dispatch(instanceID: instance.id, method: "attachments.read", params: params)
        try validate()
        guard token == generation, isActive, savePanel == nil else { throw CancellationError() }
        guard case .object(let object) = value, case .string(let base64) = object["base64"], let data = Data(base64Encoded: base64) else {
            throw WorkshopPlatformError.invalid("附件内容不可用。")
        }
        let panel = NSSavePanel(); if case .string(let name) = object["name"] { panel.nameFieldStringValue = name }
        savePanel = panel; defer { if savePanel === panel { savePanel = nil } }
        let response = await withCheckedContinuation { continuation in panel.begin { continuation.resume(returning: $0) } }
        try validate(); try Task.checkCancellation()
        guard response == .OK, let url = panel.url else { throw CancellationError() }
        try data.write(to: url, options: .atomic)
        return .object(["exported": .bool(true)])
    }
}

/// Browser handoff only; this never grants Web documents navigation or network access.
enum WorkshopApplicationExternalURL {
    static func validate(_ value: String) throws -> URL {
        guard value.utf8.count <= 8192, let url = URL(string: value), url.scheme == "https",
              url.user == nil, url.password == nil, let host = url.host,
              WorkshopManifest.validNetworkHost(host) else { throw WorkshopPlatformError.invalid("外部网页地址无效。") }
        return url
    }
}
