import Foundation

enum WorkshopApplicationNetworkPolicy {
    private typealias V = WorkshopApplicationValues
    static func request(_ params: [String: WorkshopJSON], hosts: Set<String>, format: String? = nil) throws -> URLRequest {
        try V.keys(params, ["url", "method", "headers", "body", "timeoutSeconds", "requestID", "_requestID", "id", "format"])
        let address = try V.string(params, "url")
        guard address.utf8.count <= 8192, let url = URL(string: address), url.user == nil, url.password == nil,
              url.scheme == (format == "websocket" ? "wss" : "https"), url.port == nil || url.port == 443,
              let host = url.host?.lowercased(), hosts.contains(host) else { throw V.fail("permission_denied", "网络地址超出已声明的 HTTPS/WSS 域名范围。") }
        let method = try V.string(params, "method", default: "GET").uppercased()
        let allowed = format == "websocket" ? ["GET"] : format == nil ? ["GET", "POST", "PUT", "PATCH", "DELETE"] : ["GET", "POST"]
        guard allowed.contains(method) else { throw V.fail("permission_denied", "HTTP 方法不受支持。") }
        let body = try V.string(params, "body", default: "")
        guard body.utf8.count <= 524288, method != "GET" || body.isEmpty else { throw V.fail("请求内容超过 512 KiB，或 GET 请求带有正文。") }
        let timeout = try V.integer(params, "timeoutSeconds", default: format == nil ? 30 : 3600, range: 1...(format == nil ? 60 : 3600))
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: Double(timeout))
        request.httpMethod = method; request.httpShouldHandleCookies = false
        if !body.isEmpty { request.httpBody = Data(body.utf8) }
        request.setValue("CliperX-Application/1.0", forHTTPHeaderField: "User-Agent")
        let headers = try params["headers"].map { try V.object($0) } ?? [:]
        guard headers.count <= 24 else { throw V.fail("请求头数量过多。") }
        var bytes = 0, names = Set<String>()
        for (name, value) in headers {
            let lower = name.lowercased()
            let forbidden: Set<String> = ["proxy-authorization", "cookie", "set-cookie", "host", "origin", "referer",
                "connection", "content-length", "transfer-encoding", "upgrade", "forwarded", "user-agent"]
            guard name.range(of: "^[A-Za-z0-9!#$%&'*+.^_`|~-]{1,80}$", options: .regularExpression) != nil,
                  !forbidden.contains(lower), !["proxy-", "sec-", "x-forwarded-"].contains(where: lower.hasPrefix),
                  names.insert(lower).inserted, case .string(let text) = value, text.utf8.count <= 4096,
                  !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { throw V.fail("permission_denied", "请求头含凭据、受保护字段或无效内容。") }
            bytes += name.utf8.count + text.utf8.count
            guard bytes <= 16384 else { throw V.fail("请求头超过额度。") }
            request.setValue(text, forHTTPHeaderField: name)
        }
        return request
    }
}

/// Incremental UTF-8 framing. A split multibyte character remains buffered until
/// its complete line arrives; neither HTTP packet boundaries nor chunk sizes are messages.
struct WorkshopApplicationStreamParser {
    let format: String
    private var buffer = Data()
    private var data: [String] = []
    private var event: String?
    private var lastID: String?
    private var eventBytes = 0
    private var firstLine = true
    mutating func append(_ bytes: Data, end: Bool = false) throws -> [[String: WorkshopJSON]] {
        buffer.append(bytes)
        var messages: [[String: WorkshopJSON]] = []
        while let newline = buffer.firstIndex(where: { $0 == 10 || format == "sse" && $0 == 13 }) {
            let next = buffer.index(after: newline)
            if buffer[newline] == 13, next == buffer.endIndex, !end { break }
            let through = format == "sse" && buffer[newline] == 13 && next < buffer.endIndex && buffer[next] == 10 ? next : newline
            var line = Data(buffer.prefix(upTo: newline)); buffer.removeSubrange(...through)
            if line.last == 13 { line.removeLast() }
            try consume(line, into: &messages)
        }
        guard buffer.count <= 65537 else { throw WorkshopApplicationValues.fail("quota_exceeded", "流连接单行超过 64 KiB。") }
        if end, !buffer.isEmpty { let line = buffer; buffer.removeAll(); try consume(line, into: &messages) }
        if end, format == "sse" { data.removeAll(); event = nil; eventBytes = 0 }
        return messages
    }
    private mutating func consume(_ bytes: Data, into messages: inout [[String: WorkshopJSON]]) throws {
        guard bytes.count <= 65536, var line = String(data: bytes, encoding: .utf8) else { throw WorkshopApplicationValues.fail("invalid_stream", "流消息不是有效 UTF-8，或超过 64 KiB。") }
        if firstLine { firstLine = false; if format == "sse", line.hasPrefix("\u{FEFF}") { line.removeFirst() } }
        if format == "ndjson" {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            do { _ = try JSONSerialization.jsonObject(with: bytes, options: .fragmentsAllowed) }
            catch { throw WorkshopApplicationValues.fail("invalid_stream", "NDJSON 消息不是有效 JSON。") }
            messages.append(["data": .string(line)]); return
        }
        if line.isEmpty { flush(into: &messages); return }
        if line.hasPrefix(":") { return }
        let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let field = String(parts[0]); var value = parts.count == 2 ? String(parts[1]) : ""
        if value.hasPrefix(" ") { value.removeFirst() }
        switch field {
        case "data":
            eventBytes += value.utf8.count + (data.isEmpty ? 0 : 1)
            guard eventBytes <= 65536 else { throw WorkshopApplicationValues.fail("quota_exceeded", "SSE 消息超过 64 KiB。") }
            data.append(value)
        case "event":
            guard value.utf8.count <= 1024 else { throw WorkshopApplicationValues.fail("quota_exceeded", "SSE 事件名称过长。") }
            event = value
        case "id":
            guard value.utf8.count <= 1024 else { throw WorkshopApplicationValues.fail("quota_exceeded", "SSE 消息标识过长。") }
            if !value.contains("\0") { lastID = value }
        default: break
        }
    }
    private mutating func flush(into messages: inout [[String: WorkshopJSON]]) {
        if !data.isEmpty {
            var value: [String: WorkshopJSON] = ["data": .string(data.joined(separator: "\n"))]
            if let event, !event.isEmpty { value["event"] = .string(event) }
            if let lastID { value["lastEventID"] = .string(lastID) }
            messages.append(value)
        }
        data.removeAll(); event = nil; eventBytes = 0
    }
}

private final class WorkshopApplicationNetworkDelegate: NSObject, URLSessionTaskDelegate, URLSessionWebSocketDelegate, @unchecked Sendable {
    let opened: @Sendable (Int) -> Void
    init(opened: @escaping @Sendable (Int) -> Void) { self.opened = opened }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        completionHandler(challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }
    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) { opened(webSocketTask.taskIdentifier) }
    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {}
}

private final class WorkshopApplicationNetworkCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?
    var reason: String? { lock.lock(); defer { lock.unlock() }; return value }
    func set(_ reason: String) { lock.lock(); defer { lock.unlock() }; if value == nil { value = reason } }
}

/// One actor per application session. stop closes only the current generation;
/// the next dispatch can establish a fresh session and cannot receive old events.
actor WorkshopApplicationNetwork {
    typealias Emit = @Sendable (String, WorkshopJSON) -> Void
    private typealias V = WorkshopApplicationValues
    private struct Slot {
        let token: UUID
        let generation: UUID
        let format: String
        let cancel: @Sendable () -> Void
        let control: WorkshopApplicationNetworkCancellation
        var emit: Emit?
        var socket: URLSessionWebSocketTask?
        var deadline: Task<Void, Never>?
        var received = 0
        var rateBegan = Date()
        var rateBytes = 0
        var opened = false
    }
    private let hosts: Set<String>
    private let configuration: URLSessionConfiguration
    private var session: URLSession?
    private var slots: [String: Slot] = [:]
    private var generation = UUID()
    private var requestBegan = Date()
    private var requestCount = 0
    private var generationBytes = 0
    private var receivedBytes = 0
    private var sentBytes = 0
    private var requests = 0

    init(allowedHosts: Set<String>, configuration: URLSessionConfiguration = .ephemeral) {
        hosts = Set(allowedHosts.map { $0.lowercased() })
        self.configuration = configuration.copy() as! URLSessionConfiguration
    }

    func dispatch(method: String, params: [String: WorkshopJSON], emit: @escaping Emit) async throws -> WorkshopJSON {
        if ["network.closeStream", "network.cancel"].contains(method) {
            try V.keys(params, ["id"])
            let id = try V.identifier(V.string(params, "id")), existed = slots[id] != nil
            cancel(id, reason: "cancelled")
            return .object(["id": .string(id), "closed": .bool(existed), "cancelled": .bool(existed)])
        }
        if method == "network.sendStream" {
            try V.keys(params, ["id", "data"])
            let id = try V.identifier(V.string(params, "id")), text = try V.string(params, "data")
            guard let slot = slots[id], let socket = slot.socket, text.utf8.count <= 65536 else { throw V.fail("invalid_params", "WebSocket 不存在或单条消息超过 64 KiB。") }
            try account(id, token: slot.token, bytes: text.utf8.count, sent: true)
            try await socket.send(.string(text)); try current(id, token: slot.token)
            return .object(["sent": .bool(true)])
        }
        guard ["network.fetch", "network.openStream"].contains(method) else { throw V.fail("unsupported_method", "网络方法无效。") }
        let format = method == "network.fetch" ? "fetch" : try V.string(params, "format")
        guard ["fetch", "sse", "ndjson", "websocket"].contains(format) else { throw V.fail("流连接格式无效。") }
        let request = try WorkshopApplicationNetworkPolicy.request(params, hosts: hosts, format: format == "fetch" ? nil : format)
        let id = try V.identifier(method == "network.fetch"
            ? V.string(params, "requestID", default: try V.string(params, "_requestID", default: UUID().uuidString.lowercased()))
            : V.string(params, "id"))
        try admit(id, format: format, bodyBytes: request.httpBody?.count ?? 0)
        let token = UUID(), epoch = generation, control = WorkshopApplicationNetworkCancellation()
        let timeout = try V.integer(params, "timeoutSeconds", default: format == "fetch" ? 30 : 3600, range: 1...(format == "fetch" ? 60 : 3600))
        let session = getSession()
        if format == "fetch" {
            let task = Task { try await self.fetch(id, token: token, request: request, session: session) }
            slots[id] = .init(token: token, generation: epoch, format: format, cancel: { task.cancel() }, control: control)
            try account(id, token: token, bytes: request.httpBody?.count ?? 0, sent: true)
            installDeadline(id, token: token, seconds: timeout)
            defer { finish(id, token: token) }
            do {
                let result = try await withTaskCancellationHandler { try await task.value } onCancel: { control.set("cancelled"); task.cancel() }
                try current(id, token: token)
                return result
            }
            catch { throw classified(error, control: control) }
        }
        if format == "websocket" {
            let socket = session.webSocketTask(with: request); socket.maximumMessageSize = 65536
            let task = Task { await self.socketLoop(id, token: token, socket: socket) }
            slots[id] = .init(token: token, generation: epoch, format: format,
                cancel: { socket.cancel(with: .goingAway, reason: nil); task.cancel() }, control: control, emit: emit, socket: socket)
            socket.resume()
        } else {
            let task = Task { await self.stream(id, token: token, request: request, session: session) }
            slots[id] = .init(token: token, generation: epoch, format: format, cancel: { task.cancel() }, control: control, emit: emit)
            try account(id, token: token, bytes: request.httpBody?.count ?? 0, sent: true)
        }
        installDeadline(id, token: token, seconds: timeout)
        return .object(["id": .string(id), "state": .string("connecting")])
    }

    func stop() {
        generation = UUID()
        let old = slots; slots.removeAll()
        for slot in old.values { slot.control.set("cancelled"); slot.deadline?.cancel(); slot.cancel() }
        session?.invalidateAndCancel(); session = nil; generationBytes = 0
    }
    func usage() -> WorkshopJSON { .object(["activeRequests": V.number(slots.count),
        "openStreams": V.number(slots.values.filter { $0.format != "fetch" }.count), "requestCount": V.number(requests),
        "receivedBytes": V.number(receivedBytes), "sentBytes": V.number(sentBytes), "generationBytes": V.number(generationBytes),
        "limits": .object(["connections": V.number(4), "streams": V.number(2), "messageBytes": V.number(65536),
            "fetchBytes": V.number(524288), "connectionBytes": V.number(33554432), "generationBytes": V.number(67108864),
            "bytesPerSecond": V.number(1048576), "requestsPerMinute": V.number(120)])]) }

    private func getSession() -> URLSession {
        if let session { return session }
        let config = configuration.copy() as! URLSessionConfiguration
        config.httpCookieStorage = nil; config.httpShouldSetCookies = false; config.urlCredentialStorage = nil
        config.httpAdditionalHeaders = nil; config.urlCache = nil; config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForResource = 3600
        let epoch = generation
        let delegate = WorkshopApplicationNetworkDelegate { [weak self] taskID in Task { await self?.socketOpened(taskID, epoch: epoch) } }
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        self.session = session; return session
    }
    private func admit(_ id: String, format: String, bodyBytes: Int) throws {
        let now = Date()
        if now.timeIntervalSince(requestBegan) >= 60 || now < requestBegan { requestBegan = now; requestCount = 0 }
        guard slots[id] == nil else { throw V.fail("conflict", "连接标识已在使用。") }
        guard slots.count < 4, format == "fetch" || slots.values.filter({ $0.format != "fetch" }).count < 2,
              requestCount < 120, generationBytes < 67108864, bodyBytes <= 67108864 - generationBytes else { throw V.fail("quota_exceeded", "小应用网络连接或流量额度已满。") }
        requestCount += 1; requests += 1
    }
    private func current(_ id: String, token: UUID) throws {
        guard let slot = slots[id], slot.token == token, slot.generation == generation, slot.control.reason == nil,
              !Task.isCancelled else { throw CancellationError() }
    }
    private func account(_ id: String, token: UUID, bytes: Int, sent: Bool = false) throws {
        try current(id, token: token)
        guard var slot = slots[id] else { throw CancellationError() }
        let now = Date()
        if now.timeIntervalSince(slot.rateBegan) >= 1 || now < slot.rateBegan { slot.rateBegan = now; slot.rateBytes = 0 }
        guard bytes <= 67108864 - generationBytes, bytes <= 33554432 - slot.received,
              bytes <= 1048576 - slot.rateBytes else { throw V.fail("quota_exceeded", "连接超过累计流量或每秒吞吐额度。") }
        slot.received += bytes; slot.rateBytes += bytes; generationBytes += bytes
        if sent { sentBytes += bytes } else { receivedBytes += bytes }
        slots[id] = slot
    }
    private func installDeadline(_ id: String, token: UUID, seconds: Int) {
        slots[id]?.deadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, await self.slots[id]?.token == token else { return }
            await self.cancel(id, reason: "timeout")
        }
    }
    private func cancel(_ id: String, reason: String) { slots[id]?.control.set(reason); slots[id]?.cancel() }
    private func finish(_ id: String, token: UUID) { if slots[id]?.token == token { slots.removeValue(forKey: id)?.deadline?.cancel() } }
    private func classified(_ error: Error, control: WorkshopApplicationNetworkCancellation) -> Error {
        if let reason = control.reason { return V.fail(reason, reason == "timeout" ? "网络请求超过时限。" : "网络请求已取消。") }
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return V.fail("cancelled", "网络请求已取消。") }
        if let error = error as? WorkshopApplicationServiceError { return error }
        return V.fail("network_failed", "网络请求未完成，请检查地址、网络和服务器响应。")
    }
    private func response(_ response: URLResponse) throws -> HTTPURLResponse {
        guard let http = response as? HTTPURLResponse else { throw V.fail("invalid_response", "服务器未返回 HTTP 响应。") }
        return http
    }
    private func headers(_ response: HTTPURLResponse) throws -> WorkshopJSON {
        var result: [String: WorkshopJSON] = [:], bytes = 0
        for (name, value) in response.allHeaderFields {
            let key = String(describing: name), text = String(describing: value)
            if ["authorization", "proxy-authorization", "set-cookie", "set-cookie2", "x-api-key", "api-key"].contains(key.lowercased()) { continue }
            bytes += key.utf8.count + text.utf8.count
            guard bytes <= 16384 else { throw V.fail("quota_exceeded", "响应头超过额度。") }
            result[key] = .string(text)
        }
        return .object(result)
    }
    private func fetch(_ id: String, token: UUID, request: URLRequest, session: URLSession) async throws -> WorkshopJSON {
        try current(id, token: token)
        let (bytes, raw) = try await session.bytes(for: request)
        defer { bytes.task.cancel() }
        let http = try response(raw)
        guard http.expectedContentLength <= 524288 else { throw V.fail("quota_exceeded", "响应正文超过 512 KiB。") }
        var data = Data(), pending = 0
        for try await byte in bytes {
            data.append(byte); pending += 1
            guard data.count <= 524288 else {
                try account(id, token: token, bytes: pending)
                throw V.fail("quota_exceeded", "响应正文超过 512 KiB。")
            }
            if pending == 8192 { try account(id, token: token, bytes: pending); pending = 0; await Task.yield() }
        }
        try account(id, token: token, bytes: pending)
        let result = WorkshopJSON.object(["requestID": .string(id), "status": V.number(http.statusCode), "headers": try headers(http),
            "body": .string(String(decoding: data, as: UTF8.self))])
        _ = try V.encode(result, limit: V.maximumReplyBytes)
        return result
    }
    private func event(_ type: String, id: String, token: UUID, data: [String: WorkshopJSON] = [:]) {
        guard let slot = slots[id], slot.token == token, slot.generation == generation else { return }
        var body = data; body["id"] = .string(id); body["format"] = .string(slot.format)
        slot.emit?(type, .object(body))
    }
    private func opened(_ id: String, token: UUID) {
        guard slots[id]?.token == token, slots[id]?.opened == false else { return }
        slots[id]?.opened = true; event("network.open", id: id, token: token)
    }
    private func socketOpened(_ taskID: Int, epoch: UUID) {
        guard epoch == generation else { return }
        for (id, slot) in slots where slot.generation == epoch && slot.socket?.taskIdentifier == taskID { opened(id, token: slot.token) }
    }
    private func stream(_ id: String, token: UUID, request: URLRequest, session: URLSession) async {
        guard let slot = slots[id] else { return }
        do {
            let (bytes, raw) = try await session.bytes(for: request)
            defer { bytes.task.cancel() }
            let http = try response(raw)
            guard (200...299).contains(http.statusCode) else { throw V.fail("invalid_response", "流连接返回非成功状态。") }
            guard slot.format != "sse" || http.mimeType?.lowercased() == "text/event-stream" else { throw V.fail("invalid_response", "SSE 响应类型无效。") }
            try current(id, token: token); opened(id, token: token)
            var parser = WorkshopApplicationStreamParser(format: slot.format), chunk = Data()
            for try await byte in bytes {
                chunk.append(byte)
                if chunk.count == 8192 || byte == 10 {
                    try account(id, token: token, bytes: chunk.count)
                    for message in try parser.append(chunk) { event("network.message", id: id, token: token, data: message) }
                    chunk.removeAll(keepingCapacity: true); await Task.yield()
                }
            }
            try account(id, token: token, bytes: chunk.count)
            for message in try parser.append(chunk, end: true) { event("network.message", id: id, token: token, data: message) }
            event("network.close", id: id, token: token, data: ["reason": .string("eof")])
        } catch { failureEvent(error, id: id, token: token, control: slot.control) }
        finish(id, token: token)
    }
    private func socketLoop(_ id: String, token: UUID, socket: URLSessionWebSocketTask) async {
        guard let slot = slots[id] else { return }
        do {
            while true {
                let message = try await socket.receive(); try current(id, token: token)
                let data: Data
                switch message { case .string(let text): data = Data(text.utf8); case .data(let bytes): data = bytes; @unknown default: throw V.fail("invalid_stream", "WebSocket 消息类型不受支持。") }
                guard data.count <= 65536, let text = String(data: data, encoding: .utf8) else { throw V.fail("quota_exceeded", "WebSocket 消息不是 64 KiB 以内的 UTF-8 内容。") }
                try account(id, token: token, bytes: data.count); opened(id, token: token)
                event("network.message", id: id, token: token, data: ["data": .string(text)])
            }
        } catch {
            if slot.control.reason == nil, [.normalClosure, .goingAway].contains(socket.closeCode) {
                event("network.close", id: id, token: token, data: ["reason": .string("eof"), "code": V.number(socket.closeCode.rawValue)])
            } else { failureEvent(error, id: id, token: token, control: slot.control) }
        }
        socket.cancel(with: .goingAway, reason: nil); finish(id, token: token)
    }
    private func failureEvent(_ error: Error, id: String, token: UUID, control: WorkshopApplicationNetworkCancellation) {
        let error = classified(error, control: control)
        let code = (error as? WorkshopApplicationServiceError)?.code ?? "network_failed"
        if code != "cancelled" { event("network.error", id: id, token: token, data: ["code": .string(code), "message": .string(error.localizedDescription)]) }
        event("network.close", id: id, token: token, data: ["reason": .string(code)])
    }
}
