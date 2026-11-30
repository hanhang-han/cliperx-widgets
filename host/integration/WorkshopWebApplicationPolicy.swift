import Foundation

enum WorkshopWebApplicationError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { switch self { case .invalid(let message): message } }
}

/// Pure transport/resource checks. Capability grants and business operations
/// remain in the host application session, outside the web process.
enum WorkshopWebApplicationPolicy {
    static let scheme = "cliperx-app"
    static let host = "bundle"
    static let maximumFiles = WorkshopWebFiles.maximumFiles
    static let maximumFileBytes = WorkshopWebFiles.maximumFileBytes
    static let maximumBundleBytes = WorkshopWebFiles.maximumTotalBytes
    static let maximumMessageBytes = WorkshopApplicationBridgeRequest.maximumBytes
    static let maximumPendingRequests = 64
    static let contentSecurityPolicy = "default-src 'none'; script-src 'unsafe-inline' cliperx-app:; style-src 'unsafe-inline' cliperx-app:; img-src cliperx-app: data: blob:; font-src cliperx-app: data:; connect-src 'none'; frame-src 'none'; child-src 'none'; worker-src 'none'; object-src 'none'; media-src 'none'; form-action 'none'; base-uri 'none'; frame-ancestors 'none'; prefetch-src 'none'"
    static let permissionsPolicy = "accelerometer=(), autoplay=(), camera=(), clipboard-read=(), clipboard-write=(), display-capture=(), encrypted-media=(), fullscreen=(), geolocation=(), gyroscope=(), hid=(), idle-detection=(), local-fonts=(), magnetometer=(), microphone=(), midi=(), payment=(), picture-in-picture=(), publickey-credentials-create=(), publickey-credentials-get=(), screen-wake-lock=(), serial=(), usb=(), web-share=(), xr-spatial-tracking=()"
    static let permissionGuards = #"""
    (() => {
      const denied = () => Promise.reject(new DOMException('Use the CliperX host capability.', 'NotAllowedError'));
      const lock = (object, key, value) => { try { Object.defineProperty(object, key, {value, writable:false, configurable:false}); } catch (_) {} };
      for (const key of ['RTCPeerConnection','webkitRTCPeerConnection','WebTransport','WebSocket','EventSource','XMLHttpRequest','Worker','SharedWorker']) lock(window,key,undefined);
      lock(window,'fetch',denied); lock(Navigator.prototype,'sendBeacon',() => false);
      lock(Navigator.prototype,'serviceWorker',undefined);
      lock(window,'open',() => null); lock(window,'print',() => {});
      const geo = Object.freeze({getCurrentPosition:(_ok,fail) => queueMicrotask(() => fail?.({code:1,message:'Permission denied'})),watchPosition:(_ok,fail) => {queueMicrotask(() => fail?.({code:1,message:'Permission denied'})); return 0;},clearWatch:() => {}});
      lock(Navigator.prototype,'geolocation',geo);
      lock(Navigator.prototype,'clipboard',Object.freeze({read:denied,readText:denied,write:denied,writeText:denied}));
      if (window.MediaDevices) for (const key of ['getUserMedia','getDisplayMedia']) lock(MediaDevices.prototype,key,denied);
      if (window.Notification) lock(Notification,'requestPermission',() => Promise.resolve('denied'));
    })();
    """#
    // The response CSP is mandatory. A second WebKit content blocker also
    // prevents browser networking outside the in-memory resource namespace.
    static let networkRules = #"[{"trigger":{"url-filter":".*"},"action":{"type":"block"}},{"trigger":{"url-filter":"^cliperx-app://bundle/"},"action":{"type":"ignore-previous-rules"}},{"trigger":{"url-filter":"^data:","resource-type":["image","font"]},"action":{"type":"ignore-previous-rules"}},{"trigger":{"url-filter":"^blob:","resource-type":["image","font"]},"action":{"type":"ignore-previous-rules"}}]"#
    static let methodCapabilities = WorkshopApplicationBridgeRequest.methodCapabilities
    private static let mimeTypes = ["html": "text/html; charset=utf-8", "js": "text/javascript; charset=utf-8",
        "css": "text/css; charset=utf-8", "svg": "image/svg+xml; charset=utf-8", "json": "application/json; charset=utf-8"]

    struct Resource { let data: Data; let mimeType: String }
    struct Request { let id: String; let method: String; let params: [String: WorkshopJSON] }

    static func validPath(_ path: String) -> Bool {
        WorkshopWebFiles.validPath(path)
    }
    static func validate(files: [String: String], entry: String) throws {
        guard !files.isEmpty, files.count <= maximumFiles, validPath(entry),
              (entry as NSString).pathExtension.lowercased() == "html", files[entry] != nil else {
            throw WorkshopWebApplicationError.invalid("小应用入口或资源清单无效。")
        }
        var bytes = 0
        for (path, text) in files {
            guard validPath(path), text.utf8.count <= maximumFileBytes, !text.contains("\0") else {
                throw WorkshopWebApplicationError.invalid("小应用资源路径或文件大小无效。")
            }
            bytes += text.utf8.count
            guard bytes <= maximumBundleBytes else { throw WorkshopWebApplicationError.invalid("小应用资源超过总大小限制。") }
        }
    }
    static func entryURL(_ entry: String) throws -> URL {
        guard validPath(entry), (entry as NSString).pathExtension.lowercased() == "html" else {
            throw WorkshopWebApplicationError.invalid("小应用入口无效。")
        }
        var components = URLComponents()
        components.scheme = scheme; components.host = host; components.path = "/" + entry
        guard let url = components.url else { throw WorkshopWebApplicationError.invalid("小应用入口无效。") }
        return url
    }
    static func resourcePath(_ url: URL) throws -> String {
        guard let value = URLComponents(url: url, resolvingAgainstBaseURL: false),
              value.scheme?.lowercased() == scheme, value.host?.lowercased() == host,
              value.user == nil, value.password == nil, value.port == nil,
              value.query == nil, value.fragment == nil else {
            throw WorkshopWebApplicationError.invalid("小应用只能读取自己的随包资源。")
        }
        let encoded = value.percentEncodedPath, lower = encoded.lowercased()
        guard encoded.hasPrefix("/"), !lower.contains("%2f"), !lower.contains("%5c"),
              let decoded = encoded.removingPercentEncoding, decoded.hasPrefix("/") else {
            throw WorkshopWebApplicationError.invalid("小应用资源路径无效。")
        }
        let path = String(decoded.dropFirst())
        guard validPath(path) else { throw WorkshopWebApplicationError.invalid("小应用资源路径无效。") }
        return path
    }
    static func resource(_ url: URL, files: [String: String]) throws -> Resource {
        let path = try resourcePath(url)
        guard let text = files[path], text.utf8.count <= maximumFileBytes,
              let type = mimeTypes[(path as NSString).pathExtension.lowercased()] else {
            throw WorkshopWebApplicationError.invalid("小应用资源不存在。")
        }
        return Resource(data: Data(text.utf8), mimeType: type)
    }
    static func isEntry(_ url: URL?, entry: String) -> Bool {
        guard let url, let path = try? resourcePath(url) else { return false }
        return path == entry
    }
    static func permitsFrame(isMainFrame: Bool, originScheme: String, originHost: String, originPort: Int,
                             url: URL?, entry: String) -> Bool {
        isMainFrame && originScheme == scheme && originHost == host && originPort == 0 && isEntry(url, entry: entry)
    }
    static func validID(_ value: String) -> Bool {
        WorkshopSurfaceNode.validID(value)
    }
    static func request(_ body: Any, sessionID: String, epoch: String) throws -> Request {
        var remaining = 32_768
        guard validJSON(body, depth: 0, remaining: &remaining), let object = body as? [String: Any],
              Set(object.keys).isSubset(of: ["sessionID", "epoch", "id", "method", "params"]),
              object["params"] is [String: Any], JSONSerialization.isValidJSONObject(object) else {
            throw WorkshopWebApplicationError.invalid("小应用请求身份、方法或参数无效。")
        }
        let data = try JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes])
        guard data.count <= maximumMessageBytes else { throw WorkshopWebApplicationError.invalid("小应用请求超过 1 MB。") }
        let request = try WorkshopApplicationBridgeRequest.decode(data)
        guard request.sessionID == sessionID, request.epoch == epoch else {
            throw WorkshopWebApplicationError.invalid("小应用请求属于已失效的会话。")
        }
        return Request(id: request.id, method: request.method, params: request.params)
    }
    static func javascript(function: String, payload: [String: Any]) throws -> String {
        guard ["__cliperxReceive", "__cliperxEvent"].contains(function), JSONSerialization.isValidJSONObject(payload) else {
            throw WorkshopWebApplicationError.invalid("小应用回调无效。")
        }
        let bytes = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes])
        guard bytes.count <= maximumMessageBytes else { throw WorkshopWebApplicationError.invalid("小应用回调超过 1 MB。") }
        let json = String(decoding: bytes, as: UTF8.self)
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028").replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        return "window.\(function)?.(\(json));"
    }
    static func object(_ value: WorkshopJSON) throws -> Any {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.withoutEscapingSlashes]
        return try JSONSerialization.jsonObject(with: encoder.encode(value), options: [.fragmentsAllowed])
    }
    private static func validJSON(_ value: Any, depth: Int, remaining: inout Int) -> Bool {
        guard depth <= 32, remaining > 0 else { return false }
        remaining -= 1
        if let object = value as? [String: Any] {
            for (key, child) in object {
                guard key.utf8.count <= maximumMessageBytes, validJSON(child, depth: depth + 1, remaining: &remaining) else { return false }
            }
            return true
        }
        if let array = value as? [Any] {
            for child in array { guard validJSON(child, depth: depth + 1, remaining: &remaining) else { return false } }
            return true
        }
        if let text = value as? String { return text.utf8.count <= maximumMessageBytes }
        if let number = value as? NSNumber { return number.doubleValue.isFinite }
        return value is NSNull
    }
}

/// A rolling monotonic window also bounds fast, synchronous bridge methods.
/// It is not reset when documents are hidden or reloaded in the same session.
struct WorkshopWebApplicationRateLimit {
    static let maximumPerSecond = 120
    private var admitted: [UInt64] = []
    private var lastSeen: UInt64?
    mutating func admit(at now: UInt64) -> Bool {
        guard lastSeen.map({ now >= $0 }) ?? true else { return false }
        lastSeen = now
        admitted.removeAll { now - $0 >= 1_000_000_000 }
        guard admitted.count < Self.maximumPerSecond else { return false }
        admitted.append(now)
        return true
    }
}

/// A recovery signal, not a CPU or memory quota. At most one JavaScript probe
/// may be outstanding; expired or cancelled probes cannot acknowledge a new one.
struct WorkshopWebApplicationResponsiveness {
    enum Action { case probe(UUID), waiting, unresponsive }
    static let timeoutNanoseconds: UInt64 = 5_000_000_000
    private var outstanding: (id: UUID, startedAt: UInt64)?
    private var failed = false
    mutating func poll(at now: UInt64) -> Action {
        if failed { return .unresponsive }
        if let outstanding {
            if now >= outstanding.startedAt, now - outstanding.startedAt >= Self.timeoutNanoseconds {
                failed = true; return .unresponsive
            }
            return .waiting
        }
        let id = UUID(); outstanding = (id, now)
        return .probe(id)
    }
    @discardableResult mutating func complete(_ id: UUID, at now: UInt64) -> Bool {
        guard !failed, let outstanding, outstanding.id == id, now >= outstanding.startedAt,
              now - outstanding.startedAt < Self.timeoutNanoseconds else { return false }
        self.outstanding = nil
        return true
    }
    mutating func cancel() { outstanding = nil; failed = false }
}

/// Native pending calls are bounded and cancel synchronously. A late result
/// cannot consume a newer call reusing its ID after the document was destroyed.
@MainActor final class WorkshopWebApplicationRequests {
    enum AdmissionFailure: Error { case duplicate, limit }
    typealias Handler = @MainActor (String, [String: WorkshopJSON]) async throws -> WorkshopJSON
    private struct Pending { let token: UUID; let task: Task<Void, Never> }
    private var pending: [String: Pending] = [:]
    var count: Int { pending.count }

    func submit(_ request: WorkshopWebApplicationPolicy.Request, execute: @escaping Handler,
                deliver: @escaping @MainActor (Result<WorkshopJSON, Error>) -> Void) throws {
        guard pending[request.id] == nil else { throw AdmissionFailure.duplicate }
        guard pending.count < WorkshopWebApplicationPolicy.maximumPendingRequests else { throw AdmissionFailure.limit }
        let token = UUID()
        let task = Task { @MainActor [weak self] in
            guard !Task.isCancelled else { return }
            let outcome: Result<WorkshopJSON, Error>
            do { outcome = .success(try await execute(request.method, request.params)) }
            catch { outcome = .failure(error) }
            guard let self, !Task.isCancelled, self.pending[request.id]?.token == token else { return }
            self.pending[request.id] = nil
            deliver(outcome)
        }
        pending[request.id] = Pending(token: token, task: task)
    }
    func cancelAll() {
        let tasks = pending.values.map(\.task)
        pending.removeAll()
        for task in tasks { task.cancel() }
    }
    deinit { for value in pending.values { value.task.cancel() } }
}
