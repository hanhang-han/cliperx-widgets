import AppKit
import SwiftUI
import WebKit

/// The session owns this channel; renderer generations attach/detach without
/// allowing an old renderer's teardown to clear a newer receiver.
@MainActor final class WorkshopApplicationEventChannel: ObservableObject {
    var receiver: ((String, WorkshopJSON) -> Void)?
    private var generation: UUID?
    func send(_ type: String, data: WorkshopJSON) { receiver?(type, data) }
    @discardableResult func attach(_ receiver: @escaping (String, WorkshopJSON) -> Void) -> UUID {
        let token = UUID(); generation = token; self.receiver = receiver; return token
    }
    func detach(_ token: UUID) {
        guard generation == token else { return }
        receiver = nil; generation = nil
    }
        }
/// An embedded renderer only. This view never creates a window, reads package
/// files from disk, grants capabilities or opens external URLs.
struct WorkshopWebApplicationView: NSViewRepresentable {
    let files: [String: String]
    let entry: String
    let identity: String
    var isActive = true
    var channel: WorkshopApplicationEventChannel? = nil
    var reloadToken: UUID? = nil
    let handler: @MainActor (String, [String: WorkshopJSON]) async throws -> WorkshopJSON
    var onLifecycle: @MainActor (String) -> Void = { _ in }
    var onError: @MainActor (String?) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> HostView {
        let view = HostView()
        context.coordinator.mount(view)
        context.coordinator.update(self)
        return view
    }
    func updateNSView(_ view: HostView, context: Context) { context.coordinator.update(self) }
    static func dismantleNSView(_ view: HostView, coordinator: Coordinator) { coordinator.dispose() }

    @MainActor final class HostView: NSView {
        var visibilityChanged: (() -> Void)?
        private var closing = false
        var isContentVisible: Bool { window?.isVisible == true && window?.isMiniaturized == false && !closing && !isHiddenOrHasHiddenAncestor }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            closing = false
            if let window {
                for name in [NSWindow.willCloseNotification, NSWindow.didMiniaturizeNotification,
                             NSWindow.didDeminiaturizeNotification, NSWindow.didChangeOcclusionStateNotification] {
                    NotificationCenter.default.addObserver(self, selector: #selector(windowVisibilityChanged(_:)), name: name, object: window)
                }
            }
            visibilityChanged?()
        }
        override func viewDidHide() { super.viewDidHide(); visibilityChanged?() }
        override func viewDidUnhide() { super.viewDidUnhide(); visibilityChanged?() }
        @objc private func windowVisibilityChanged(_ note: Notification) {
            if note.name == NSWindow.willCloseNotification { closing = true }
            else if window?.isVisible == true { closing = false }
            visibilityChanged?()
        }
        deinit { NotificationCenter.default.removeObserver(self) }
    }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        private static var networkRuleList: WKContentRuleList?
        private weak var container: HostView?
        private var webView: WKWebView?
        private var schemeHandler: ResourceHandler?
        private var files: [String: String] = [:]
        private var entry = ""
        private var identity: String?
        private var desiredActive = false
        private var shown = false
        private var disposed = false
        private var failed = false
        private var channel: WorkshopApplicationEventChannel?
        private var channelGeneration: UUID?
        private var reloadToken: UUID?
        private var handler: @MainActor (String, [String: WorkshopJSON]) async throws -> WorkshopJSON = { _, _ in .null }
        private var onLifecycle: @MainActor (String) -> Void = { _ in }
        private var onError: @MainActor (String?) -> Void = { _ in }
        private let sessionID = UUID().uuidString.lowercased()
        private var epoch = UUID().uuidString.lowercased()
        private let requests = WorkshopWebApplicationRequests()
        private var rateLimit = WorkshopWebApplicationRateLimit()
        private var rateLimitReported = false
        private var watchdog: Task<Void, Never>?
        private var responsiveness = WorkshopWebApplicationResponsiveness()
        private var queuedEvents: [String] = []
        private var queuedEventBytes = 0
        private var ready = false
        private var permitsInitialNavigation = false

        func mount(_ view: HostView) {
            container = view
            view.visibilityChanged = { [weak self] in self?.updateVisibility() }
        }
        func update(_ value: WorkshopWebApplicationView) {
            guard !disposed else { return }
            let replacement = identity != value.identity || files != value.files || entry != value.entry
            let reload = reloadToken != value.reloadToken
            if replacement || reload {
                deactivate()
                failed = false
                if replacement, identity != nil { onLifecycle("disposed") }
            }
            if channel !== value.channel { detachChannel() }
            files = value.files; entry = value.entry; identity = value.identity
            channel = value.channel; reloadToken = value.reloadToken; desiredActive = value.isActive
            handler = value.handler; onLifecycle = value.onLifecycle; onError = value.onError
            updateVisibility()
            bindChannel()
        }
        func dispose() {
            guard !disposed else { return }
            disposed = true
            deactivate()
            // Cancel first, even if a host lifecycle callback performs work.
            destroyRenderer()
            container?.visibilityChanged = nil
            onLifecycle("disposed")
            container = nil; files = [:]; handler = { _, _ in .null }
        }
        private func updateVisibility() {
            guard !disposed else { return }
            let visible = desiredActive && container?.isContentVisible == true
            if visible, !shown, !failed {
                shown = true
                onLifecycle("shown")
                createRenderer()
            } else if !visible { deactivate() }
        }
        private func deactivate() {
            let wasShown = shown
            shown = false
            destroyRenderer()
            if wasShown { onLifecycle("hidden") }
        }
        private func detachChannel() {
            if let channelGeneration { channel?.detach(channelGeneration) }
            channelGeneration = nil
        }
        private func destroyRenderer() {
            epoch = UUID().uuidString.lowercased()
            watchdog?.cancel(); watchdog = nil; responsiveness.cancel()
            requests.cancelAll()
            queuedEvents.removeAll(); queuedEventBytes = 0
            ready = false; permitsInitialNavigation = false
            detachChannel()
            schemeHandler?.invalidate(); schemeHandler = nil
            if let webView {
                webView.stopLoading()
                webView.navigationDelegate = nil; webView.uiDelegate = nil
                webView.configuration.userContentController.removeScriptMessageHandler(forName: "cliperx")
                webView.configuration.userContentController.removeAllUserScripts()
                webView.configuration.userContentController.removeAllContentRuleLists()
                webView.removeFromSuperview()
            }
            webView = nil
        }
        private func createRenderer() {
            guard shown, let container, webView == nil else { return }
            do {
                try WorkshopWebApplicationPolicy.validate(files: files, entry: entry)
                guard let identity, !identity.isEmpty, identity.utf8.count <= 1024,
                      let clientURL = Bundle.main.url(forResource: "WorkshopApplicationClient", withExtension: "js") else {
                    throw WorkshopWebApplicationError.invalid("小应用运行资源不可用，请重新安装 App。")
                }
                let client = try String(contentsOf: clientURL, encoding: .utf8)
                guard !client.isEmpty, client.utf8.count <= WorkshopWebApplicationPolicy.maximumFileBytes else {
                    throw WorkshopWebApplicationError.invalid("小应用运行资源无效。")
                }
                epoch = UUID().uuidString.lowercased()
                let configuration = WKWebViewConfiguration()
                configuration.websiteDataStore = .nonPersistent()
                configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
                configuration.preferences.isElementFullscreenEnabled = false
                configuration.defaultWebpagePreferences.allowsContentJavaScript = true
                configuration.allowsAirPlayForMediaPlayback = false
                configuration.mediaTypesRequiringUserActionForPlayback = .all
                let resources = ResourceHandler(files: files)
                configuration.setURLSchemeHandler(resources, forURLScheme: WorkshopWebApplicationPolicy.scheme)
                schemeHandler = resources
                let controller = configuration.userContentController
                controller.add(ScriptProxy(self), name: "cliperx")
                let host = try JSONSerialization.data(withJSONObject: ["sessionID": sessionID, "epoch": epoch], options: [.sortedKeys])
                let bootstrap = "Object.defineProperty(window,'__cliperxHost',{value:Object.freeze(\(String(decoding: host, as: UTF8.self))),writable:false,configurable:false});\n"
                    + client
                // A fresh about:blank/srcdoc frame must not offer a second
                // unguarded JavaScript realm. Only the main frame gets a bridge.
                controller.addUserScript(WKUserScript(source: WorkshopWebApplicationPolicy.permissionGuards, injectionTime: .atDocumentStart, forMainFrameOnly: false))
                controller.addUserScript(WKUserScript(source: bootstrap, injectionTime: .atDocumentStart, forMainFrameOnly: true))
                let view = EmbeddedWebView(frame: .zero, configuration: configuration)
                view.navigationDelegate = self; view.uiDelegate = self
                view.isInspectable = false; view.allowsLinkPreview = false; view.allowsBackForwardNavigationGestures = false
                view.underPageBackgroundColor = .clear
                view.translatesAutoresizingMaskIntoConstraints = false
                container.addSubview(view)
                NSLayoutConstraint.activate([view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                    view.trailingAnchor.constraint(equalTo: container.trailingAnchor), view.topAnchor.constraint(equalTo: container.topAnchor),
                    view.bottomAnchor.constraint(equalTo: container.bottomAnchor)])
                webView = view
                bindChannel()
                onError(nil)
                installNetworkRules(in: view, epoch: epoch)
            } catch { fail("小应用无法加载：" + error.localizedDescription) }
        }
        private func bindChannel() {
            guard shown, channelGeneration == nil else { return }
            channelGeneration = channel?.attach { [weak self] type, data in self?.sendEvent(type, data: data) }
        }
        private func installNetworkRules(in view: WKWebView, epoch expected: String) {
            if let rules = Self.networkRuleList {
                view.configuration.userContentController.add(rules)
                loadEntry(in: view, epoch: expected)
                return
            }
            WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "cliperx-webapp-deny-network-v1",
                encodedContentRuleList: WorkshopWebApplicationPolicy.networkRules) { [weak self, weak view] rules, _ in
                    guard let self, let view, self.webView === view, self.shown, self.epoch == expected else { return }
                    guard let rules else { self.fail("小应用网络隔离规则无法加载，请重新加载。"); return }
                    Self.networkRuleList = rules
                    view.configuration.userContentController.add(rules)
                    self.loadEntry(in: view, epoch: expected)
                }
        }
        private func loadEntry(in view: WKWebView, epoch expected: String) {
            guard shown, webView === view, epoch == expected, let url = try? WorkshopWebApplicationPolicy.entryURL(entry) else { return }
            permitsInitialNavigation = true
            view.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
        }
        private func fail(_ message: String) {
            let wasShown = shown
            shown = false; failed = true
            destroyRenderer()
            if wasShown { onLifecycle("hidden") }
            onError(String(message.prefix(512)))
        }
        private func validFrame(_ frame: WKFrameInfo) -> Bool {
            WorkshopWebApplicationPolicy.permitsFrame(isMainFrame: frame.isMainFrame, originScheme: frame.securityOrigin.protocol,
                originHost: frame.securityOrigin.host, originPort: frame.securityOrigin.port, url: frame.request.url, entry: entry)
        }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard shown, !disposed, message.name == "cliperx", message.webView === webView,
                  validFrame(message.frameInfo) else { return }
            guard rateLimit.admit(at: DispatchTime.now().uptimeNanoseconds) else {
                if !rateLimitReported, let body = message.body as? [String: Any], body["sessionID"] as? String == sessionID,
                   body["epoch"] as? String == epoch, let id = body["id"] as? String, WorkshopWebApplicationPolicy.validID(id) {
                    rateLimitReported = true
                    replyError(id, code: "RESOURCE_LIMIT", message: "请求频率超过每秒 120 次，请稍后重试。")
                }
                return
            }
            rateLimitReported = false
            let request: WorkshopWebApplicationPolicy.Request
            do { request = try WorkshopWebApplicationPolicy.request(message.body, sessionID: sessionID, epoch: epoch) }
            catch {
                if let body = message.body as? [String: Any], body["sessionID"] as? String == sessionID,
                   body["epoch"] as? String == epoch, let id = body["id"] as? String, WorkshopWebApplicationPolicy.validID(id) {
                    replyError(id, code: "INVALID_REQUEST", message: error.localizedDescription)
                }
                return
            }
            ready = true; flushEvents()
            startWatchdog()
            let expected = epoch
            do {
                try requests.submit(request, execute: handler) { [weak self] outcome in
                    guard let self, self.shown, self.epoch == expected else { return }
                    switch outcome {
                    case .success(let result):
                        do { try self.reply(["id": request.id, "result": WorkshopWebApplicationPolicy.object(result)]) }
                        catch { self.replyError(request.id, code: "RESULT_LIMIT", message: "请求结果无效或超过 1 MB。") }
                    case .failure(let error): self.replyError(request.id, code: "HOST_ERROR", message: error.localizedDescription)
                    }
                }
            } catch WorkshopWebApplicationRequests.AdmissionFailure.duplicate {
                replyError(request.id, code: "DUPLICATE_REQUEST", message: "请求 ID 正在使用。")
            } catch { replyError(request.id, code: "RESOURCE_LIMIT", message: "并发请求过多，请稍后重试。") }
        }
        private func reply(_ payload: [String: Any]) throws {
            guard shown, let webView else { return }
            webView.evaluateJavaScript(try WorkshopWebApplicationPolicy.javascript(function: "__cliperxReceive", payload: payload), completionHandler: nil)
        }
        private func replyError(_ id: String, code: String, message: String) {
            try? reply(["id": id, "error": ["code": code, "message": String(message.prefix(512))]])
        }
        private func sendEvent(_ type: String, data: WorkshopJSON) {
            guard shown, !disposed, WorkshopWebApplicationPolicy.validID(type), let webView else { return }
            do {
                let script = try WorkshopWebApplicationPolicy.javascript(function: "__cliperxEvent",
                    payload: ["type": type, "data": WorkshopWebApplicationPolicy.object(data)])
                if ready { webView.evaluateJavaScript(script, completionHandler: nil) }
                else if queuedEvents.count < 64, queuedEventBytes + script.utf8.count <= WorkshopWebApplicationPolicy.maximumMessageBytes {
                    queuedEvents.append(script); queuedEventBytes += script.utf8.count
                }
            } catch { onError("小应用事件超过大小限制。") }
        }
        private func flushEvents() {
            guard ready, shown, let webView else { return }
            let scripts = queuedEvents; queuedEvents.removeAll(); queuedEventBytes = 0
            for script in scripts { webView.evaluateJavaScript(script, completionHandler: nil) }
        }
        private func startWatchdog() {
            guard shown, webView != nil, watchdog == nil else { return }
            let expected = epoch
            watchdog = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    guard self?.pollResponsiveness(epoch: expected) == true else { return }
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                }
            }
        }
        private func pollResponsiveness(epoch expected: String) -> Bool {
            guard shown, epoch == expected, let view = webView else { return false }
            switch responsiveness.poll(at: DispatchTime.now().uptimeNanoseconds) {
            case .probe(let token):
                view.evaluateJavaScript("1") { [weak self, weak view] _, error in
                    guard let self, let view, self.webView === view, self.shown, self.epoch == expected else { return }
                    if error != nil { self.fail("小应用运行已中断，请重新加载。"); return }
                    self.responsiveness.complete(token, at: DispatchTime.now().uptimeNanoseconds)
                }
            case .waiting: break
            case .unresponsive:
                fail("小应用超过 5 秒未响应，已暂停。可以手动重新加载。")
                return false
            }
            return true
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard self.webView === webView, shown, permitsInitialNavigation, action.targetFrame?.isMainFrame == true,
                  action.sourceFrame.isMainFrame, action.request.httpMethod == nil || action.request.httpMethod == "GET",
                  WorkshopWebApplicationPolicy.isEntry(action.request.url, entry: entry) else { decisionHandler(.cancel); return }
            permitsInitialNavigation = false
            decisionHandler(.allow)
        }
        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            decisionHandler(self.webView === webView && shown && response.isForMainFrame && response.canShowMIMEType
                && WorkshopWebApplicationPolicy.isEntry(response.response.url, entry: entry) ? .allow : .cancel)
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard self.webView === webView, shown, WorkshopWebApplicationPolicy.isEntry(webView.url, entry: entry) else { return }
            ready = true; onError(nil); flushEvents(); startWatchdog()
        }
        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            guard self.webView === webView, shown, WorkshopWebApplicationPolicy.isEntry(webView.url, entry: entry) else { return }
            // Start at commit as well: an author's first script may loop before
            // didFinish or its first host request can ever be delivered.
            startWatchdog()
        }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { navigationFailed(webView, error: error) }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { navigationFailed(webView, error: error) }
        private func navigationFailed(_ view: WKWebView, error: Error) {
            guard webView === view, shown, (error as NSError).code != NSURLErrorCancelled else { return }
            fail("小应用加载失败，请重新加载。")
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            guard self.webView === webView, shown else { return }
            fail("小应用运行已中断，请重新加载。")
        }
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }
        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) { completionHandler() }
        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) { completionHandler(false) }
        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) { completionHandler(nil) }
        func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) { completionHandler(nil) }
        func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) { decisionHandler(.deny) }
        @available(macOS 27.0, *)
        func webView(_ webView: WKWebView, requestGeolocationPermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, decisionHandler: @escaping (WKPermissionDecision) -> Void) { decisionHandler(.deny) }


    }

    @MainActor private final class ScriptProxy: NSObject, WKScriptMessageHandler {
        weak var coordinator: Coordinator?
        init(_ coordinator: Coordinator) { self.coordinator = coordinator }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            coordinator?.userContentController(userContentController, didReceive: message)
        }
    }
    @MainActor private final class EmbeddedWebView: WKWebView {
        override func menu(for event: NSEvent) -> NSMenu? { nil }
    }
    @MainActor private final class ResourceHandler: NSObject, WKURLSchemeHandler {
        private var files: [String: String]
        private var active = true
        private var tasks = Set<ObjectIdentifier>()
        init(files: [String: String]) { self.files = files }
        func invalidate() { active = false; files = [:]; tasks.removeAll() }
        func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
            let id = ObjectIdentifier(urlSchemeTask as AnyObject)
            guard active else { urlSchemeTask.didFailWithError(URLError(.cancelled)); return }
            tasks.insert(id)
            defer { tasks.remove(id) }
            do {
                let method = urlSchemeTask.request.httpMethod ?? "GET"
                guard ["GET", "HEAD"].contains(method), let url = urlSchemeTask.request.url else { throw URLError(.unsupportedURL) }
                let resource = try WorkshopWebApplicationPolicy.resource(url, files: files)
                let headers = ["Content-Type": resource.mimeType, "Content-Length": String(resource.data.count), "Cache-Control": "no-store",
                    "Content-Security-Policy": WorkshopWebApplicationPolicy.contentSecurityPolicy, "Permissions-Policy": WorkshopWebApplicationPolicy.permissionsPolicy,
                    "X-Content-Type-Options": "nosniff", "Referrer-Policy": "no-referrer", "Cross-Origin-Resource-Policy": "same-origin"]
                guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers) else { throw URLError(.badServerResponse) }
                urlSchemeTask.didReceive(response)
                guard active, tasks.contains(id) else { return }
                if method != "HEAD" { urlSchemeTask.didReceive(resource.data) }
                guard active, tasks.contains(id) else { return }
                urlSchemeTask.didFinish()
            } catch { if active, tasks.contains(id) { urlSchemeTask.didFailWithError(URLError(.resourceUnavailable)) } }
        }
        func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) { tasks.remove(ObjectIdentifier(urlSchemeTask as AnyObject)) }
    }
}
