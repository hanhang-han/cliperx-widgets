import Foundation

/// Host-owned provenance. These values are never accepted from widget JavaScript.
enum WorkshopInvocationSource: String, Codable, CaseIterable, Sendable {
    case userAction, input, render, deadline, schedule, agent, ingress, ingressRefresh, job, model, application, applicationRefresh, applicationBackground, recovery

    var operationOrigin: String { self == .userAction ? "user" : self == .ingressRefresh ? "ingress" : rawValue }
    var requiresGrant: Bool { [.schedule, .agent, .ingress].contains(self) }
    var isPassiveRefresh: Bool { self == .ingressRefresh || self == .applicationRefresh }
}

struct WorkshopInvocationIdentity: Codable, Equatable, Hashable, Sendable {
    let packageID: String
    let packageVersion: String
    let packageDigest: String
    let instanceID: UUID
}

struct WorkshopInvocationResource: Codable, Equatable, Hashable, Sendable {
    let kind: String
    let id: String
    let instanceID: UUID
}

struct WorkshopInvocationContext: Codable, Equatable, Sendable {
    let identity: WorkshopInvocationIdentity
    let source: WorkshopInvocationSource
    var requestID = UUID()
    var operationID: String? = nil
    var resources: [WorkshopInvocationResource] = []

    var isUserAction: Bool { source == .userAction }
}

/// Installation-owned consent: package updates, another instance and another
/// origin cannot silently reuse it. It is not included in a distributable package.
struct WorkshopInvocationGrant: Codable, Equatable, Sendable {
    var id = UUID()
    let identity: WorkshopInvocationIdentity
    let operationID: String
    let origins: Set<WorkshopInvocationSource>
    var effectTypes: Set<String> = []
    var capabilityIDs: Set<String> = []
    var resources: Set<WorkshopInvocationResource> = []
    var expiresAt: Date? = nil
    var revoked = false
}

enum WorkshopCapabilityAvailability: Equatable, Sendable {
    case unknown
    case available
    case unavailable(String)
}

struct WorkshopInvocationDecision: Codable, Equatable, Sendable {
    enum Status: String, Codable, Sendable { case allowed, unknown, denied, unavailable }
    let status: Status
    let reason: String
    var capabilityID: String? = nil
    var handlerID: String? = nil
    var isAllowed: Bool { status == .allowed }
}

struct WorkshopInvocationFailure: LocalizedError {
    let requestID: UUID
    let decision: WorkshopInvocationDecision
    var errorDescription: String? { "组件调用未获准（\(decision.reason)）。" }
}

/// References actual host entry points; this table does not probe them or ask
/// macOS for access. A caller must supply current availability separately.
struct WorkshopCapabilityRuntimeBinding: Equatable, Sendable {
    let id: String
    let minimumAPI: Int
    let handlerID: String
}

enum WorkshopInvocationPolicy {
    static let bindings: [WorkshopCapabilityRuntimeBinding] = [
        .init(id: "ui.surface", minimumAPI: 7, handlerID: "WorkshopSurfaceNodeView"),
        .init(id: "ui.surface.background", minimumAPI: 16, handlerID: "WorkshopSurfaceBackgroundView"),
        .init(id: "ui.surface.fontDesign", minimumAPI: 16, handlerID: "WorkshopSurfaceNodeView.resolvedFontDesign"),
        .init(id: "ui.surface.input.submit", minimumAPI: 16, handlerID: "WorkshopSurfaceNodeView.content.onSubmit"),
        .init(id: "ui.imageSequence", minimumAPI: 14, handlerID: "WorkshopResourceImage"),
        .init(id: "data.state", minimumAPI: 1, handlerID: "WorkshopStore.evaluateInstance.state"),
        .init(id: "system.storage.capacity", minimumAPI: 1, handlerID: "WorkshopStore.evaluateInstance.metrics.volumeCapacity"),
        .init(id: "ai.model.request", minimumAPI: 15, handlerID: "WorkshopStore.performModelRequest"),
        .init(id: "network.http", minimumAPI: 1, handlerID: "WorkshopHTTP.send"),
        .init(id: "files.access", minimumAPI: 12, handlerID: "WorkshopFilesService"),
        .init(id: "file.read", minimumAPI: 7, handlerID: "WorkshopStore.performSurfaceFile"),
        .init(id: "file.write", minimumAPI: 7, handlerID: "WorkshopStore.performSurfaceFile"),
        .init(id: "image.import", minimumAPI: 9, handlerID: "WorkshopStore.performImageImport"),
        .init(id: "system.metrics", minimumAPI: 1, handlerID: "WorkshopStore.evaluateInstance.metrics+WorkshopCapabilityService.metrics"),
        .init(id: "system.calendar", minimumAPI: 13, handlerID: "WorkshopCapabilityService.calendarContext"),
        .init(id: "system.reminders", minimumAPI: 13, handlerID: "WorkshopCapabilityService.remindersContext"),
        .init(id: "clipboard.read", minimumAPI: 13, handlerID: "ClipboardLibrary.widgetSummary"),
        .init(id: "local.data", minimumAPI: 13, handlerID: "WorkshopLocalDataStore.context"),
        .init(id: "keyboard.usage", minimumAPI: 8, handlerID: "WorkshopKeyboardUsage.context"),
        .init(id: "system.processes", minimumAPI: 13, handlerID: "WorkshopCapabilityService.processSummary"),
        .init(id: "system.network", minimumAPI: 13, handlerID: "WorkshopCapabilityService.networkInfo"),
        .init(id: "system.device", minimumAPI: 13, handlerID: "WorkshopCapabilityService.deviceInfo"),
        .init(id: "system.frontmost", minimumAPI: 13, handlerID: "NSWorkspace.frontmostApplication"),
        .init(id: "platform.datasets", minimumAPI: 17, handlerID: "WorkshopIngressStore"),
        .init(id: "platform.operations", minimumAPI: 17, handlerID: "WorkshopPlatformRuntime"),
        .init(id: "jobs.daily", minimumAPI: 17, handlerID: "WorkshopJobs"),
        .init(id: "local.execution", minimumAPI: 17, handlerID: "WorkshopExecutionService.execute")
    ] + [
        ("application.request", 18, "WorkshopApplicationSession.dispatch"),
        ("clipboard.write", 1, "WorkshopStore.perform"), ("openURL", 1, "WorkshopStore.perform"),
        ("surface.open", 10, "WorkshopStore.evaluateInstance"), ("surface.close", 8, "WorkshopStore.evaluateInstance"),
        ("settings.open", 1, "WorkshopStore.evaluateInstance"), ("tool.open", 5, "WorkshopAIHost.perform"),
        ("notification.authorize", 10, "WorkshopStore.evaluateInstance"), ("notification.post", 10, "WorkshopStore.evaluateInstance"),
        ("context.prepare", 2, "WorkshopAIHost.perform"), ("text.process", 2, "WorkshopAIHost.perform"),
        ("aiUsage.refresh", 2, "WorkshopAIHost.perform"), ("basket.open", 2, "WorkshopAIHost.perform"),
        ("agent.open", 3, "WorkshopAIHost.perform"), ("music.playPause", 3, "WorkshopAIHost.perform"),
        ("music.previous", 3, "WorkshopAIHost.perform"), ("music.next", 3, "WorkshopAIHost.perform"),
        ("power.setMode", 3, "WorkshopStore.evaluateInstance"), ("power.toggleLid", 3, "WorkshopStore.evaluateInstance"),
        ("keyboard.authorize", 8, "WorkshopStore.evaluateInstance"), ("keyboard.setPaused", 8, "WorkshopStore.evaluateInstance"),
        ("keyboard.retry", 8, "WorkshopStore.evaluateInstance"), ("system.volume", 13, "WorkshopSystemActions.perform"),
        ("system.mute", 13, "WorkshopSystemActions.perform"), ("system.darkMode", 13, "WorkshopSystemActions.perform"),
        ("system.brightness", 13, "WorkshopSystemActions.perform"), ("system.openApp", 13, "WorkshopSystemActions.perform"),
        ("shortcut.run", 13, "WorkshopSystemActions.perform")
    ].map { WorkshopCapabilityRuntimeBinding(id: "effect." + $0.0, minimumAPI: $0.1, handlerID: $0.2) }

    /// Store/dispatch boundaries compare provenance with their current target,
    /// not with an identity decoded from the incoming event.
    static func validateIdentity(_ context: WorkshopInvocationContext, expected: WorkshopInvocationIdentity) throws {
        guard context.identity == expected else { throw failure("target-identity-mismatch", context: context) }
    }

    /// Called before evaluating a platform operation, including operations with
    /// no external effects. Existing render/user/deadline paths keep their identity.
    @discardableResult
    static func authorizeOperation(manifest: WorkshopManifest, context: WorkshopInvocationContext,
                                   grants: [WorkshopInvocationGrant] = [], now: Date = .now) throws -> WorkshopInvocationDecision {
        try requireIdentity(manifest: manifest, context: context)
        if context.source.isPassiveRefresh || context.source == .applicationBackground, context.operationID != nil { throw failure("passive-refresh-has-operation", context: context) }
        if let operationID = context.operationID {
            guard manifest.apiVersion >= 17,
                  let operation = manifest.platform?.operations.first(where: { $0.id == operationID }) else {
                throw failure("operation-not-declared", context: context)
            }
            if ![.job, .model, .recovery].contains(context.source),
               !operation.origins.contains(context.source.operationOrigin) {
                throw failure("operation-source-not-allowed", context: context)
            }
        } else if context.source.requiresGrant || context.source == .job {
            throw failure("operation-required", context: context)
        }
        if context.source.requiresGrant, matchingGrants(context, grants: grants, now: now).isEmpty {
            throw failure("operation-not-granted", context: context)
        }
        return .init(status: .allowed, reason: "operation-authorized")
    }

    /// Coarse capability/provenance checks precede the existing payload, native
    /// resource and OS-permission checks; they do not replace those checks.
    @discardableResult
    static func authorizeEffects(_ effects: [WorkshopEffect], manifest: WorkshopManifest,
                                 context: WorkshopInvocationContext, grants: [WorkshopInvocationGrant] = [],
                                 now: Date = .now, executionHandlerAvailable: Bool = false) throws -> [WorkshopInvocationDecision] {
        try authorizeOperation(manifest: manifest, context: context, grants: grants, now: now)
        guard effects.count <= 4 else { throw failure("too-many-effects", context: context) }
        guard effects.isEmpty || ![.render, .model, .job, .recovery, .ingress, .ingressRefresh, .applicationRefresh].contains(context.source) else {
            throw failure("source-effects-forbidden", context: context)
        }
        guard context.source != .application || effects.allSatisfy({ $0.type == "application.request" }) else {
            throw failure("application-callback-effect-forbidden", context: context)
        }
        if context.source == .applicationBackground {
            guard manifest.apiVersion >= 18, manifest.application?.capabilities.contains("background") == true,
                  effects.allSatisfy({ $0.type == "notification.post" }),
                  effects.isEmpty || manifest.permissions.notifications && manifest.application?.capabilities.contains("notifications") == true else {
                throw failure("application-background-effect-forbidden", context: context)
            }
        }
        let operation = context.operationID.flatMap { id in manifest.platform?.operations.first { $0.id == id } }
        return try effects.map { effect in
            guard let capability = capability(forEffect: effect.type) else { throw failure("effect-unknown", context: context, status: .unknown) }
            guard effectDeclared(effect.type, manifest: manifest) else { throw failure("effect-not-declared", context: context) }
            if let operation, !operation.effects.contains(effect.type) {
                throw failure("operation-effect-not-declared", context: context, capability: capability)
            }
            if context.source == .deadline, effect.type != "notification.post" {
                throw failure("deadline-effect-not-allowed", context: context, capability: capability)
            }
            if context.source == .input, effect.type != "files.query" {
                throw failure("input-effect-not-allowed", context: context, capability: capability)
            }
            var requiredResources = Set(context.resources)
            if effect.type == "exec.request" {
                guard let request = try? WorkshopExecRequest.decode(effect.value),
                      operation?.localExecutionTaskID == request.taskID else {
                    throw failure("execution-task-not-declared-for-operation", context: context, capability: capability)
                }
                guard executionHandlerAvailable else {
                    throw failure("execution-handler-not-bound", context: context, capability: capability, status: .unavailable)
                }
                requiredResources.insert(.init(kind: "executionTask", id: request.taskID, instanceID: context.identity.instanceID))
            }
            if context.source.requiresGrant {
                guard !userOnlyEffects.contains(effect.type) else {
                    throw failure("effect-requires-user-action", context: context, capability: capability)
                }
                if effect.type == "model.request", ![.schedule, .agent].contains(context.source) {
                    throw failure("model-source-not-allowed", context: context, capability: capability)
                }
                if effect.type == "model.request" {
                    guard let request = try? WorkshopModelRequest.decode(effect.value) else {
                        throw failure("model-request-invalid", context: context, capability: capability)
                    }
                    requiredResources.insert(.init(kind: "modelSource", id: request.sourceID, instanceID: context.identity.instanceID))
                }
                guard matchingGrants(context, grants: grants, now: now).contains(where: {
                    $0.effectTypes.contains(effect.type) && $0.capabilityIDs.contains(capability)
                        && requiredResources.isSubset(of: $0.resources)
                }) else { throw failure("effect-not-granted", context: context, capability: capability) }
            }
            return .init(status: .allowed, reason: "effect-authorized", capabilityID: capability,
                         handlerID: bindings.first { $0.id == capability }?.handlerID)
        }
    }

    /// Pure query: unknown capability/availability, denied permission, and known
    /// unavailable runtime state are distinct. This never calls a provider.
    static func authorizeSnapshot(_ capabilityID: String, manifest: WorkshopManifest,
                                  context: WorkshopInvocationContext, grants: [WorkshopInvocationGrant] = [],
                                  availability: WorkshopCapabilityAvailability = .unknown,
                                  now: Date = .now) -> WorkshopInvocationDecision {
        guard let binding = bindings.first(where: { $0.id == capabilityID }) else {
            return .init(status: .unknown, reason: "capability-not-registered", capabilityID: capabilityID)
        }
        func result(_ status: WorkshopInvocationDecision.Status, _ reason: String) -> WorkshopInvocationDecision {
            .init(status: status, reason: reason, capabilityID: capabilityID, handlerID: binding.handlerID)
        }
        do { try authorizeOperation(manifest: manifest, context: context, grants: grants, now: now) }
        catch let error as WorkshopInvocationFailure { return result(.denied, error.decision.reason) }
        catch { return result(.denied, "identity-invalid") }
        guard manifest.apiVersion >= binding.minimumAPI, declared(capabilityID, manifest: manifest) else {
            return result(.denied, "capability-not-declared")
        }
        if context.source.requiresGrant,
           !matchingGrants(context, grants: grants, now: now).contains(where: { $0.capabilityIDs.contains(capabilityID) }) {
            return result(.denied, "capability-not-granted")
        }
        switch availability {
        case .unknown: return result(.unknown, "availability-not-checked")
        case .unavailable(let reason): return result(.unavailable, reason)
        case .available: return result(.allowed, "capability-authorized")
        }
    }

    static func authorizeHTTPRequest(_ request: URLRequest, manifest: WorkshopManifest,
                                     context: WorkshopInvocationContext, grants: [WorkshopInvocationGrant] = [],
                                     now: Date = .now) throws {
        guard [.userAction, .render, .schedule, .agent].contains(context.source) else {
            throw failure("http-source-not-allowed", context: context)
        }
        guard let url = request.url, url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host?.lowercased(),
              manifest.permissions.network.contains(host) else { throw failure("http-host-not-declared", context: context) }
        let method = request.httpMethod ?? "GET"
        guard method == "GET" || manifest.apiVersion >= 13 && manifest.permissions.http?.methods.contains(method) == true else {
            throw failure("http-method-not-declared", context: context)
        }
        var scoped = context
        scoped.resources.append(.init(kind: "networkHost", id: host, instanceID: context.identity.instanceID))
        let decision = authorizeSnapshot("network.http", manifest: manifest, context: scoped, grants: grants,
                                         availability: .available, now: now)
        guard decision.isAllowed else { throw WorkshopInvocationFailure(requestID: context.requestID, decision: decision) }
    }

    static func declared(_ capabilityID: String, manifest: WorkshopManifest) -> Bool {
        if capabilityID.hasPrefix("effect.") { return effectDeclared(String(capabilityID.dropFirst(7)), manifest: manifest) }
        let p = manifest.permissions
        switch capabilityID {
        case "ui.surface", "ui.surface.background", "ui.surface.fontDesign", "ui.surface.input.submit", "ui.imageSequence":
            return manifest.presentation?.card == "standard" && manifest.presentation?.workspace == "app"
        case "data.state": return true
        case "system.storage.capacity": return p.systemMetrics
        case "ai.model.request": return p.modelGeneration && manifest.presentation?.workspace == "app"
        case "network.http": return !p.network.isEmpty && !(manifest.sources ?? [:]).isEmpty
        case "files.access": return p.fileAccess
        case "file.read": return p.fileRead
        case "file.write": return p.fileWrite
        case "image.import": return p.imageImport
        case "system.metrics": return p.systemMetrics || !p.metrics.isEmpty
        case "system.calendar": return !p.calendar.isEmpty
        case "system.reminders": return !p.reminders.isEmpty
        case "local.execution": return !(manifest.platform?.localExecution ?? []).isEmpty
        case "clipboard.read": return !p.clipboardRead.isEmpty
        case "local.data": return p.localData
        case "keyboard.usage": return p.keyboardUsage
        case "system.processes": return p.processSummary
        case "system.network": return p.networkInfo
        case "system.device": return p.deviceInfo
        case "system.frontmost": return p.frontmostApp
        case "platform.datasets": return !(manifest.platform?.datasets ?? []).isEmpty
        case "platform.operations": return !(manifest.platform?.operations ?? []).isEmpty
        case "jobs.daily": return !(manifest.platform?.schedules ?? []).isEmpty
        default: return false
        }
    }

    private static func requireIdentity(manifest: WorkshopManifest, context: WorkshopInvocationContext) throws {
        let identity = context.identity
        guard identity.packageID == manifest.id, identity.packageVersion == manifest.version,
              identity.packageDigest.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil else {
            throw failure("package-identity-mismatch", context: context)
        }
        guard context.resources.allSatisfy({ $0.instanceID == identity.instanceID && !$0.kind.isEmpty && !$0.id.isEmpty }) else {
            throw failure("cross-instance-or-invalid-resource", context: context)
        }
    }

    private static func matchingGrants(_ context: WorkshopInvocationContext, grants: [WorkshopInvocationGrant], now: Date) -> [WorkshopInvocationGrant] {
        grants.filter { grant in
            grant.identity == context.identity && grant.operationID == context.operationID
                && grant.origins.contains(context.source) && !grant.revoked
                && (grant.expiresAt == nil || grant.expiresAt! > now)
                && Set(context.resources).isSubset(of: grant.resources)
                && grant.resources.allSatisfy { $0.instanceID == context.identity.instanceID }
        }
    }

    private static func failure(_ reason: String, context: WorkshopInvocationContext, capability: String? = nil,
                                status: WorkshopInvocationDecision.Status = .denied) -> WorkshopInvocationFailure {
        .init(requestID: context.requestID, decision: .init(status: status, reason: reason, capabilityID: capability))
    }

    private static let userOnlyEffects: Set<String> = [
        "application.request", "openURL", "surface.open", "surface.close", "settings.open", "tool.open", "context.prepare", "text.process",
        "basket.open", "agent.open", "file.open", "file.save", "image.open", "notification.authorize",
        "keyboard.authorize", "keyboard.setPaused", "keyboard.retry", "power.toggleLid", "system.openApp", "shortcut.run",
        "files.authorize", "files.revoke", "files.apply", "files.restore", "files.reveal", "files.inspect", "files.system", "files.terminate"
    ]

    private static func capability(forEffect type: String) -> String? {
        if type.hasPrefix("files."), ["authorize", "revoke", "scan", "cancel", "query", "apply", "restore", "reveal", "inspect", "system", "terminate", "engine"].contains(String(type.dropFirst(6))) { return "files.access" }
        switch type {
        case "application.request": return "effect.application.request"
        case "model.request": return "ai.model.request"
        case "file.open": return "file.read"
        case "file.save": return "file.write"
        case "image.open": return "image.import"
        case "exec.request": return "local.execution"
        case "clipboard.write", "openURL", "surface.open", "surface.close", "settings.open", "tool.open", "notification.authorize", "notification.post",
             "context.prepare", "text.process", "aiUsage.refresh", "basket.open", "agent.open", "music.playPause", "music.previous", "music.next",
             "power.setMode", "power.toggleLid", "keyboard.authorize", "keyboard.setPaused", "keyboard.retry",
             "system.volume", "system.mute", "system.darkMode", "system.brightness", "system.openApp", "shortcut.run": return "effect." + type
        default: return nil
        }
    }

    private static func effectDeclared(_ type: String, manifest: WorkshopManifest) -> Bool {
        let p = manifest.permissions, api = manifest.apiVersion
        if type.hasPrefix("files.") { return api >= 12 && p.fileAccess }
        switch type {
        case "application.request": return api >= 18 && manifest.application != nil
        case "model.request": return api >= 15 && p.modelGeneration && manifest.presentation?.workspace == "app"
        case "exec.request": return api >= 17 && !(manifest.platform?.localExecution ?? []).isEmpty
        case "file.open": return api >= 7 && p.fileRead
        case "file.save": return api >= 7 && p.fileWrite
        case "image.open": return api >= 9 && p.imageImport
        case "clipboard.write": return p.clipboardWrite
        case "openURL": return p.openURL
        case "notification.authorize", "notification.post": return api >= 10 && p.notifications
        case "surface.open": return api >= 10 && manifest.presentation?.workspace == "app" && manifest.presentation?.popover == true
        case "surface.close": return api >= 8 && manifest.presentation?.workspace == "app"
        case "settings.open": return !(manifest.settings ?? []).isEmpty || manifest.platform != nil || manifest.application != nil
        case "tool.open": return api >= 5 && manifest.presentation?.workspace == "tool"
        case "context.prepare": return api >= 2 && p.contextPreparation
        case "text.process": return api >= 2 && p.textProcessing
        case "basket.open": return api >= 2 && p.collectionBasket
        case "aiUsage.refresh": return api >= 2 && p.aiUsage
        case "agent.open": return api >= 3 && p.agentConversations
        case "music.playPause", "music.previous", "music.next": return api >= 3 && p.musicControl
        case "power.setMode", "power.toggleLid": return api >= 3 && p.powerManagement
        case "keyboard.authorize", "keyboard.setPaused", "keyboard.retry": return api >= 8 && p.keyboardUsage
        case "shortcut.run": return api >= 13 && p.shortcuts
        case let action where action.hasPrefix("system."): return api >= 13 && p.actions.contains(String(action.dropFirst(7)))
        default: return false
        }
    }
}

/// A cached subset must never be returned to a caller that requested different
/// permission fields. Used by both metrics and calendar snapshots.
struct WorkshopCapabilityFieldCache {
    private var snapshot: (date: Date, fields: Set<String>, values: [String: Any])?
    func values(fields: [String], lifetime: TimeInterval, now: Date = .now) -> [String: Any]? {
        guard let snapshot, snapshot.fields == Set(fields), now.timeIntervalSince(snapshot.date) >= 0,
              now.timeIntervalSince(snapshot.date) < lifetime else { return nil }
        return snapshot.values
    }
    mutating func store(_ values: [String: Any], fields: [String], now: Date = .now) {
        snapshot = (now, Set(fields), values)
    }
    mutating func clear() { snapshot = nil }
}
