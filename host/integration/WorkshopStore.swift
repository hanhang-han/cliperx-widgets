import UniformTypeIdentifiers
import AppKit
import Combine
import CryptoKit
import Darwin
import Foundation

private final class WorkshopRedirectPolicy: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let hosts: Set<String>
    let localOrigin: URL?
    init(hosts: Set<String>, localOrigin: URL?) { self.hosts = hosts; self.localOrigin = localOrigin }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let allowed = request.url.map { WorkshopHTTP.isAllowed($0, hosts: hosts, localOrigin: localOrigin) } ?? false
        completionHandler(allowed ? request : nil)
    }
}

enum WorkshopHTTP {
    static let githubHosts: Set<String> = ["github.com", "api.github.com", "raw.githubusercontent.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"]

    static func isAllowed(_ url: URL, hosts: Set<String>, localOrigin: URL?) -> Bool {
        guard url.user == nil, url.password == nil else { return false }
        if let origin = localOrigin, ["localhost", "127.0.0.1", "::1"].contains(origin.host ?? ""),
           url.scheme == origin.scheme, url.host == origin.host, url.port == origin.port { return true }
        return url.scheme == "https" && (url.port == nil || url.port == 443) && hosts.contains(url.host?.lowercased() ?? "")
    }

    static func get(_ url: URL, hosts: Set<String>, limit: Int, accept: String? = nil, localOrigin: URL? = nil) async throws -> Data {
        guard isAllowed(url, hosts: hosts, localOrigin: localOrigin) else { throw WorkshopError.invalid("下载地址超出授权范围。") }
        var request = URLRequest(url: url)
        request.setValue("CliperX-Widgets/0.1", forHTTPHeaderField: "User-Agent")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        if let accept { request.setValue(accept, forHTTPHeaderField: "Accept") }
        return try await send(request, hosts: hosts, limit: limit, localOrigin: localOrigin)
    }

    static func send(_ request: URLRequest, hosts: Set<String>, limit: Int, localOrigin: URL? = nil) async throws -> Data {
        guard let url = request.url, isAllowed(url, hosts: hosts, localOrigin: localOrigin) else { throw WorkshopError.invalid("下载地址超出授权范围。") }
        let policy = WorkshopRedirectPolicy(hosts: hosts, localOrigin: localOrigin)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        let session = URLSession(configuration: configuration, delegate: policy, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = request
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("CliperX-Widgets/0.1", forHTTPHeaderField: "User-Agent")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              response.expectedContentLength <= Int64(limit) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 410 { throw WorkshopError.invalid("该组件版本已撤销，请安装其他版本。") }
            throw WorkshopError.invalid("服务器未返回有效内容（HTTP \(status)），或下载超过大小限制。")
        }
        var data = Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count < limit else { throw WorkshopError.invalid("下载超过大小限制。") }
            data.append(byte)
        }
        return data
    }
}

private final class WorkshopProcessControl: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    func launch(_ process: Process) throws {
        lock.lock()
        defer { lock.unlock() }
        guard !cancelled else { throw CancellationError() }
        try process.run()
        self.process = process
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let running = process
        lock.unlock()
        if let running, running.isRunning { running.terminate() }
    }
}

actor WorkshopExecutor {
    static let shared = WorkshopExecutor()

    func evaluate(script: String, context: [String: Any], action: String?, event: WorkshopSurfaceEvent? = nil, apiVersion: Int = 1) async throws -> WorkshopResult {
        var payload: [String: Any] = ["script": script, "context": context, "action": action as Any? ?? NSNull(), "apiVersion": apiVersion]
        if let event { payload["event"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(event)) }
        let input = try JSONSerialization.data(withJSONObject: payload)
        guard input.count <= (apiVersion >= 7 ? 6_291_456 : 524288) else { throw WorkshopError.invalid("组件输入超过大小限制。") }
        guard let executable = Bundle.main.executableURL?.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Helpers/CliperXWidgetRunner"), FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw WorkshopError.invalid("组件运行器尚未安装，请更新灵剪。")
        }
        let control = WorkshopProcessControl()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await Task.detached(priority: .utility) {
                let process = Process()
                process.executableURL = executable
                process.environment = ["PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8"]
                let inputPipe = Pipe(), outputPipe = Pipe()
                guard fcntl(inputPipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else {
                    throw WorkshopError.invalid("组件输入管道无法初始化。")
                }
                process.standardInput = inputPipe
                process.standardOutput = outputPipe
                process.standardError = FileHandle.nullDevice
                try control.launch(process)
                let timeout = DispatchWorkItem { control.cancel() }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2, execute: timeout)
                defer { timeout.cancel() }
                try inputPipe.fileHandleForWriting.write(contentsOf: input)
                try inputPipe.fileHandleForWriting.close()
                let output = outputPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                guard process.terminationStatus == 0 else {
                    let object = (try? JSONSerialization.jsonObject(with: output)) as? [String: String]
                    throw WorkshopError.invalid(object?["error"] ?? "组件运行超时或意外退出。")
                }
                guard output.count <= (apiVersion >= 7 ? 4_194_304 : 65536) else { throw WorkshopError.invalid("组件输出超过大小限制。") }
                let result = try JSONDecoder().decode(WorkshopResult.self, from: output)
                try result.view.validate()
                return result
            }.value
        } onCancel: { control.cancel() }
    }
}

@MainActor
final class WorkshopInstanceRuntime: ObservableObject {
    @Published var snapshot: WorkshopSnapshot?
    @Published var error: String?
    @Published var importingImage = false
    @Published var busy = false
    @Published var performingAction = false
    @Published var pendingInputs = 0
    @Published var surfaceDismissal = UUID()
    @Published var surfaceRoute: WorkshopSurfaceRoute?
    var pluginID: String?
    var generation = UUID()
    var sourceData: [String: Any] = [:]
    var sourceErrors: [String: String] = [:]
    var sourceDates: [String: String] = [:]
    var applicationBackgroundError: String?
}

struct WorkshopSurfaceRoute: Equatable {
    let token = UUID()
    let container: String
}

struct WorkshopPendingInstall: Identifiable {
    let id = UUID()
    let package: WorkshopPackage
    let data: Data
    let source: URL?
    var entry: WorkshopCatalogEntry? = nil
}

struct WorkshopUnavailableComponent: Identifiable {
    let id: String
    let name: String
    let reason: String
}

private struct WorkshopRevocation: Codable {
    let widgetId: String
    let version: String
    let reason: String
    let revokedAt: String
}

private struct WorkshopRollback: Codable {
    let package: Data
    let states: [String: Data]
    let settings: [String: [String: String]]
}

private struct WorkshopRollbackJournal: Codable {
    let widgetId: String
    let snapshot: WorkshopRollback
}

@MainActor
final class WidgetWorkshopStore: ObservableObject {
    static let shared: WidgetWorkshopStore = {
        #if DEBUG
        if Bundle.main.bundleIdentifier == "com.clipnote.widgetfoundationpreview"
            || ProcessInfo.processInfo.arguments.contains("--widget-foundation-preview") {
            guard let path = ProcessInfo.processInfo.environment["CLIPERX_WIDGET_FOUNDATION_DIRECTORY"],
                  (path as NSString).isAbsolutePath,
                  URL(fileURLWithPath: path).standardizedFileURL.path != "/" else {
                FileHandle.standardError.write(Data("Widget foundation preview requires an absolute isolated directory.\n".utf8))
                exit(EXIT_FAILURE)
            }
            let directory = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
            let digest = SHA256.hash(data: Data(directory.path.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
            guard let defaults = UserDefaults(suiteName: "com.cliperx.widget-foundation." + digest) else {
                FileHandle.standardError.write(Data("Widget foundation preview defaults are unavailable.\n".utf8))
                exit(EXIT_FAILURE)
            }
            return WidgetWorkshopStore(directory: directory, defaults: defaults)
        }
        #endif
        return WidgetWorkshopStore()
    }()
    static let catalogURL = URL(string: "https://api.cliperx.com/api/workshop/catalog")!
    @Published private(set) var installed: [WorkshopManifest] = []
    @Published private(set) var catalog: [WorkshopCatalogEntry] = []
    @Published private(set) var unavailableComponents: [WorkshopUnavailableComponent] = []
    @Published private(set) var usingCachedCatalog = false
    @Published private(set) var disabled: Set<String>
    @Published var message: String?
    @Published var loading = false
    @Published var pendingInstall: WorkshopPendingInstall?
    /// A widget asked to open its own configuration; the owning card consumes this to present details.
    @Published var configurationRequest: UUID?
    @Published private(set) var revision = 0
    @Published var isPresented = false
    @Published private(set) var developmentEnabled: Bool
    @Published private(set) var developmentErrors: [String] = []
    private var packages: [String: WorkshopPackage] = [:]
    private var invocationDigests: [String: (package: WorkshopPackage, digest: String)] = [:]
    private var developmentPackages: [String: WorkshopPackage] = [:]
    private var developmentTask: Task<Void, Never>?
    private static let developmentKey = "ClipNote.widgetDevelopmentEnabled.v1"
    private(set) var bundledPackages: [String: WorkshopPackage] = [:]
    private var removedBundled: Set<String>
    private var runtimes: [UUID: WorkshopInstanceRuntime] = [:]
    private var installInProgress = false
    private let directory: URL
    let images: WorkshopImageLibrary
    private let defaults: UserDefaults
    let apiURL: URL
    private let localOrigin: URL?
    private var revocations: [WorkshopRevocation] = []
    private var downloadTask: Task<Void, Never>?
    private var surfaceTails: [UUID: (UUID, Task<Bool, Never>)] = [:]
    private var surfaceInputs: [UUID: [String: WorkshopSurfaceEvent]] = [:]
    private var surfaceSessions: [UUID: WorkshopSurfaceSession] = [:]
    private var applicationSessions: [UUID: WorkshopApplicationSession] = [:]
    private var applicationCallbackTasks: [UUID: [UUID: Task<Void, Never>]] = [:]
    private var applicationRefreshTasks: [UUID: (UUID, Task<Void, Never>)] = [:]
    private var applicationRefreshPending = Set<UUID>()
    private var requestedInstallation: String?
    private let deadlineScheduler = WorkshopDeadlineScheduler()
    lazy var platform = WorkshopPlatformRuntime(store: self, directory: directory.appendingPathComponent("platform", isDirectory: true))
    private lazy var modelRequests = WorkshopModelRequestCoordinator(directory: directory.appendingPathComponent("model-requests", isDirectory: true))
    private lazy var applicationBackground = WorkshopApplicationBackground(
        directory: directory.appendingPathComponent("application-background", isDirectory: true),
        authorize: { [weak self] binding, url in self?.applicationBackgroundAuthorized(binding.identity, url: url) == true },
        deliver: { [weak self] update in
            guard let self else { throw CancellationError() }
            try await self.deliverApplicationBackground(update)
        })

    init(directory: URL? = nil, defaults: UserDefaults = .standard, apiURL: URL? = nil) {
        self.defaults = defaults
        developmentEnabled = defaults.bool(forKey: Self.developmentKey)
        let configured = apiURL ?? ProcessInfo.processInfo.environment["CLIPERX_WORKSHOP_API_ORIGIN"].flatMap(URL.init(string:))
        let local = configured.flatMap { value -> URL? in
            guard ["localhost", "127.0.0.1", "::1"].contains(value.host ?? ""),
                  ["http", "https"].contains(value.scheme ?? ""), value.user == nil, value.password == nil else { return nil }
            return value
        }
        self.localOrigin = local
        self.apiURL = local.map { value in
            var origin = URLComponents(url: value, resolvingAgainstBaseURL: false)!
            origin.path = "/api/workshop"; origin.query = nil; origin.fragment = nil
            return origin.url!
        } ?? Self.catalogURL.deletingLastPathComponent()
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("com.clipnote.app/WidgetWorkshop", isDirectory: true)
        images = WorkshopImageLibrary(root: self.directory.appendingPathComponent("images", isDirectory: true))
        disabled = Set(defaults.stringArray(forKey: "ClipNote.disabledCommunityWidgets.v1") ?? [])
        removedBundled = Set(defaults.stringArray(forKey: "ClipNote.removedBundledWidgets.v1") ?? [])
        if let root = Bundle.main.url(forResource: "BuiltinWidgets", withExtension: nil),
           let files = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            for file in files where file.pathExtension == "cliperxwidget" {
                if let data = try? Data(contentsOf: file), let package = try? WorkshopPackage.decode(data) {
                    bundledPackages[package.manifest.id] = package
                }
            }
        }
        if let data = try? Data(contentsOf: self.directory.appendingPathComponent("revocations.json")) {
            revocations = (try? JSONDecoder().decode([WorkshopRevocation].self, from: data)) ?? []
        }
        recoverInterruptedRollback()
        reloadInstalled()
        applyRevocations()
        if let data = try? Data(contentsOf: self.directory.appendingPathComponent("catalog.json")) {
            try? acceptCatalog(data)
            usingCachedCatalog = !catalog.isEmpty || !unavailableComponents.isEmpty
        }
        if developmentEnabled { startDevelopmentScan() }
        // Register before the first Web mount so a notification that launches
        // the host can resolve its persisted, host-owned destination token.
        WorkshopNotifications.shared.onApplicationOpen = { [weak self] token in self?.openApplicationNotification(token) }
    }

    func manifest(_ id: String) -> WorkshopManifest? { packages[id]?.manifest }
    func package(_ id: String) -> WorkshopPackage? { packages[id] }
    var developmentDirectory: URL { directory.appendingPathComponent("Development", isDirectory: true) }
    func isDevelopmentPackage(_ id: String) -> Bool { developmentPackages[id] != nil }

    func setDevelopmentEnabled(_ enabled: Bool) throws {
        guard enabled != developmentEnabled else { return }
        if enabled { try FileManager.default.createDirectory(at: developmentDirectory, withIntermediateDirectories: true) }
        developmentEnabled = enabled
        defaults.set(enabled, forKey: Self.developmentKey)
        if enabled { startDevelopmentScan() }
        else {
            developmentTask?.cancel()
            developmentTask = nil
            applyDevelopmentPackages([:])
            developmentErrors = []
        }
    }

    private func startDevelopmentScan() {
        let root = developmentDirectory
        developmentTask = Task { [weak self] in
            while !Task.isCancelled {
                let scan = await Task.detached(priority: .utility) { Self.scanDevelopmentDirectory(root) }.value
                guard !Task.isCancelled, let self else { return }
                self.acceptDevelopmentScan(scan)
                do { try await Task.sleep(for: .seconds(1)) }
                catch { return }
            }
        }
    }

    private typealias DevelopmentScan = Result<[String: Result<WorkshopPackage, Error>], Error>

    private nonisolated static func scanDevelopmentDirectory(_ root: URL) -> DevelopmentScan {
        do {
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
            let rootValues = try root.resourceValues(forKeys: keys)
            guard rootValues.isDirectory == true, rootValues.isSymbolicLink != true else {
                throw WorkshopError.invalid("开发根目录必须是普通文件夹。")
            }
            let folders = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
            var candidates: [String: Result<WorkshopPackage, Error>] = [:]
            for folder in folders {
                let id = folder.lastPathComponent
                guard WorkshopManifest.validID(id), id.utf8.count <= 100 else { continue }
                candidates[id] = Result {
                    let values = try folder.resourceValues(forKeys: keys)
                    guard values.isDirectory == true, values.isSymbolicLink != true else {
                        throw WorkshopError.invalid("组件目录必须是普通文件夹。")
                    }
                    let manifest = try readDevelopmentFile("manifest.json", in: folder, limit: 131072)
                    let declaration = try JSONDecoder().decode(WorkshopManifest.self, from: manifest)
                    let script = declaration.cardRenderer == "standard" ? try readDevelopmentFile("widget.js", in: folder, limit: 131072) : Data()
                    guard declaration.id == id,
                          let source = String(data: script, encoding: .utf8) else {
                        throw WorkshopError.invalid("目录名必须与组件 ID 一致，脚本须使用 UTF-8 编码。")
                    }
                    let assets = try readDevelopmentAssets(in: folder)
                    let web = try readDevelopmentWebFiles(in: folder)
                    let webValues = try readDevelopmentWebDirectory(in: folder) ?? web.values
                    let package = WorkshopPackage(formatVersion: 1, manifest: declaration, script: source, assets: assets.values, webFiles: webValues)
                    try package.validate()
                    return package
                }
            }
            return .success(candidates)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return .success([:])
        } catch {
            return .failure(error)
        }
    }

    private nonisolated static func readDevelopmentAssets(in folder: URL) throws -> (data: Data?, values: [String: String]?) {
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("assets.json").path) else { return (nil, nil) }
        let data = try readDevelopmentFile("assets.json", in: folder, limit: 2097152)
        return (data, try JSONDecoder().decode([String: String].self, from: data))
    }

    private nonisolated static func readDevelopmentWebDirectory(in folder: URL) throws -> [String: String]? {
        let candidate = folder.appendingPathComponent("web", isDirectory: true)
        guard FileManager.default.fileExists(atPath: candidate.path) else { return nil }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey]
        let root = try candidate.resourceValues(forKeys: keys)
        guard root.isDirectory == true, root.isSymbolicLink != true else {
            throw WorkshopError.invalid("Web 源码必须是普通文件夹。")
        }
        // Normalize both the base and enumerated URLs: Foundation may return
        // /private/var entries even when its canonical base is /var.
        let web = candidate.resolvingSymlinksInPath().standardizedFileURL
        guard let enumerator = FileManager.default.enumerator(at: web, includingPropertiesForKeys: Array(keys), options: []) else {
            throw WorkshopError.invalid("无法读取 Web 源码文件夹。")
        }
        var files: [String: String] = [:], total = 0, entries = 0
        for case let url as URL in enumerator {
            entries += 1
            guard entries <= 256 else { throw WorkshopError.invalid("Web 源码目录项过多。") }
            let value = try url.resourceValues(forKeys: keys)
            guard value.isSymbolicLink != true else { throw WorkshopError.invalid("Web 源码不允许符号链接。") }
            let normalized = url.resolvingSymlinksInPath().standardizedFileURL
            guard normalized.path.hasPrefix(web.path + "/") else { throw WorkshopError.invalid("Web 源码超出组件目录。") }
            let name = String(normalized.path.dropFirst(web.path.count + 1))
            if value.isDirectory == true {
                guard name.utf8.count <= 240 else { throw WorkshopError.invalid("Web 源码目录路径过长。") }
                continue
            }
            guard value.isRegularFile == true, WorkshopWebFiles.validPath(name), files.count < WorkshopWebFiles.maximumFiles else {
                throw WorkshopError.invalid("Web 源码路径、类型或文件数量无效。")
            }
            let data = try readDevelopmentFile(name, in: web, limit: WorkshopWebFiles.maximumFileBytes)
            total += data.count
            guard total <= WorkshopWebFiles.maximumTotalBytes, let text = String(data: data, encoding: .utf8), !text.contains("\0") else {
                throw WorkshopError.invalid("Web 源码必须是有界 UTF8 文本。")
            }
            files[name] = text
        }
        return files
    }

    private nonisolated static func readDevelopmentWebFiles(in folder: URL) throws -> (data: Data?, values: [String: String]?) {
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("webFiles.json").path) else { return (nil, nil) }
        let data = try readDevelopmentFile("webFiles.json", in: folder, limit: 6_291_456)
        return (data, try JSONDecoder().decode([String: String].self, from: data))
    }

    private nonisolated static func readDevelopmentFile(_ name: String, in folder: URL, limit: Int) throws -> Data {
        let url = folder.appendingPathComponent(name)
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, let size = values.fileSize, size <= limit else {
            throw WorkshopError.invalid("\(name) 必须是普通文件且不超过 \(limit) 字节。")
        }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw WorkshopError.invalid("\(name) 超过 \(limit) 字节。") }
        return data
    }

    private func acceptDevelopmentScan(_ scan: DevelopmentScan) {
        var errors: [String] = []
        switch scan {
        case .failure(let error):
            errors = ["无法读取开发文件夹：\(error.localizedDescription)"]
        case .success(let candidates):
            var next: [String: WorkshopPackage] = [:]
            for id in candidates.keys.sorted() {
                if bundledPackages[id] != nil || (packages[id] != nil && developmentPackages[id] == nil) {
                    errors.append("\(id)：组件 ID 已被正式组件使用。")
                    continue
                }
                guard let candidate = candidates[id] else { continue }
                do {
                    let package = try candidate.get()
                    try ensureNotRevoked(package.manifest)
                    next[id] = package
                } catch {
                    next[id] = developmentPackages[id]
                    errors.append("\(id)：\(error.localizedDescription)")
                }
            }
            applyDevelopmentPackages(next)
        }
        if errors != developmentErrors { developmentErrors = errors }
    }

    private func applyDevelopmentPackages(_ next: [String: WorkshopPackage]) {
        guard next != developmentPackages else { return }
        let changed = Set(developmentPackages.keys).union(next.keys).filter { developmentPackages[$0] != next[$0] }
        for id in changed { stopApplications(for: id) }
        for id in developmentPackages.keys where next[id] == nil { packages[id] = nil }
        for (id, package) in next { packages[id] = package }
        developmentPackages = next
        installed = packages.values.map(\.manifest).sorted { $0.name < $1.name }
        revision += 1
    }

    struct DevelopmentRequest: Codable {
        let requestID: String
        let id: String
        let sha256: String
        let createdAt: String
    }

    func developmentRequest(_ requestID: String) throws -> DevelopmentRequest {
        guard UUID(uuidString: requestID)?.uuidString.lowercased() == requestID else { throw WorkshopError.invalid("开发请求 ID 无效。") }
        let root = developmentDirectory.appendingPathComponent(".requests", isDirectory: true)
        let values = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else { throw WorkshopError.invalid("开发请求目录无效。") }
        let request = try JSONDecoder().decode(DevelopmentRequest.self, from: Self.readDevelopmentFile(requestID + ".json", in: root, limit: 4096))
        guard request.requestID == requestID, WorkshopManifest.validID(request.id), request.id.utf8.count <= 100,
              let created = WorkshopDate.parse(request.createdAt), abs(created.timeIntervalSinceNow) <= 600 else {
            throw WorkshopError.invalid("开发请求已过期或格式无效，请重新运行 dev。")
        }
        return request
    }

    func loadDevelopmentRequest(_ requestID: String) throws -> WorkshopManifest {
        guard developmentEnabled else { throw WorkshopError.invalid("请先允许本地组件开发。") }
        let request = try developmentRequest(requestID)
        let folder = developmentDirectory.appendingPathComponent(request.id, isDirectory: true)
        let values = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else { throw WorkshopError.invalid("组件目录无效。") }
        let manifestData = try Self.readDevelopmentFile("manifest.json", in: folder, limit: 131072)
        let manifest = try JSONDecoder().decode(WorkshopManifest.self, from: manifestData)
        let script = manifest.cardRenderer == "standard" ? try Self.readDevelopmentFile("widget.js", in: folder, limit: 131072) : Data()
        let assets = try Self.readDevelopmentAssets(in: folder)
        let web = try Self.readDevelopmentWebFiles(in: folder)
        let hashedSource = manifestData + Data([0]) + script + (assets.data.map { Data([0]) + $0 } ?? Data()) + (web.data.map { Data([0]) + $0 } ?? Data())
        guard manifest.id == request.id, Self.digest(hashedSource) == request.sha256 else {
            throw WorkshopError.invalid("开发源码已变化，请重新运行 dev。")
        }
        acceptDevelopmentScan(Self.scanDevelopmentDirectory(developmentDirectory))
        guard let current = developmentPackages[request.id], current.manifest == manifest, current.assets == assets.values, current.webFiles == web.values, current.script == String(data: script, encoding: .utf8) else {
            throw WorkshopError.invalid(developmentErrors.first(where: { $0.hasPrefix(request.id + ":") || $0.hasPrefix(request.id + "：") }) ?? "开发组件未加载，ID 可能与正式组件冲突。")
        }
        return current.manifest
    }

    func writeDevelopmentReceipt(_ requestID: String, id: String, status: String, message: String = "", instanceID: UUID? = nil, screenshots: [String] = []) throws {
        guard UUID(uuidString: requestID)?.uuidString.lowercased() == requestID else { throw WorkshopError.invalid("开发请求 ID 无效。") }
        let root = developmentDirectory.appendingPathComponent(".receipts", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let values = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else { throw WorkshopError.invalid("开发回执目录无效。") }
        var receipt: [String: Any] = ["requestID": requestID, "id": id, "status": status, "message": message, "screenshots": screenshots,
                                      "appVersion": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "", "apiVersion": 18]
        receipt["hostBuild"] = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        receipt["bundleID"] = Bundle.main.bundleIdentifier ?? ""
        receipt["bundlePath"] = Bundle.main.bundleURL.resolvingSymlinksInPath().standardizedFileURL.path
        // This identifies a static support description, never permission grants
        // or current service availability. Old bundles can omit this resource.
        if let catalogURL = Bundle.main.url(forResource: "capabilities", withExtension: "json"),
           let size = try? catalogURL.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           size <= 1_048_576,
           let data = try? Data(contentsOf: catalogURL), data.count <= 1_048_576,
           let catalog = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let schemaVersion = catalog["schemaVersion"] as? Int, schemaVersion > 0 {
            receipt["catalogSchemaVersion"] = schemaVersion
            receipt["catalogSHA256"] = Self.digest(data)
        }
        if let instanceID { receipt["instanceID"] = instanceID.uuidString }
        try JSONSerialization.data(withJSONObject: receipt, options: [.sortedKeys]).write(to: root.appendingPathComponent(requestID + ".json"), options: .atomic)
    }

    var downloading: Bool { requestedInstallation != nil }
    var restorable: [WorkshopManifest] {
        bundledPackages.values.map(\.manifest).filter { packages[$0.id] == nil }.sorted { $0.name < $1.name }
    }

    func restoreBundled(_ id: String) throws {
        guard let package = bundledPackages[id] else { throw WorkshopError.invalid("没有找到随 App 提供的组件包。") }
        let data = try JSONEncoder().encode(package)
        try install(WorkshopPendingInstall(package: package, data: data, source: nil))
    }

    func releaseRuntime(_ id: UUID, discard: Bool = true) {
        // A code/settings refresh replaces a deadline only after a new snapshot commits.
        if discard {
            stopApplication(id)
            deadlineScheduler.cancel(id)
            modelRequests.cancel(instance: id)
            platform.jobs.interrupt(instanceID: id)
            if WorkshopSurfacePresentation.shared.instance?.id == id { WorkshopSurfacePresentation.shared.dismiss() }
        }
        if discard {
            persistSurfaceJournal(id)
            surfaceTails[id]?.1.cancel()
            surfaceTails[id] = nil
            surfaceSessions[id]?.stop()
            surfaceSessions[id] = nil
            surfaceInputs[id] = nil
        }
        runtimes[id]?.generation = UUID()
        runtimes[id]?.busy = false
        runtimes[id]?.performingAction = false
        runtimes[id]?.sourceData = [:]
        runtimes[id]?.sourceErrors = [:]
        runtimes[id]?.sourceDates = [:]
        if discard { runtimes[id] = nil }
    }
    func runtime(_ id: UUID) -> WorkshopInstanceRuntime {
        if let existing = runtimes[id] { return existing }
        let runtime = WorkshopInstanceRuntime()
        runtimes[id] = runtime
        return runtime
    }

    func refreshCatalog() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            try await refreshRevocations()
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
            let data = try await officialGet("catalog", queryItems: [
                URLQueryItem(name: "apiVersion", value: "18"),
                URLQueryItem(name: "appVersion", value: version)
            ], limit: 1048576)
            try acceptCatalog(data)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: directory.appendingPathComponent("catalog.json"), options: .atomic)
            usingCachedCatalog = false
            message = nil
        } catch {
            usingCachedCatalog = !catalog.isEmpty || !unavailableComponents.isEmpty
            message = error.localizedDescription
        }
    }

    func download(_ entry: WorkshopCatalogEntry) async {
        beginInstallation(id: entry.id, version: entry.manifest.version, expectedSHA256: entry.sha256)
        await downloadTask?.value
    }

    func beginInstallation(id: String, version: String?, expectedSHA256: String? = nil) {
        guard WorkshopManifest.validID(id), version == nil || Self.validVersion(version!) else {
            message = "组件安装链接无效。"; return
        }
        let requestID = id + "@" + (version ?? "latest")
        guard requestedInstallation != requestID else { return }
        guard pendingInstall == nil, !loading else {
            message = "请先完成当前工坊操作，再打开安装链接。"; return
        }
        requestedInstallation = requestID
        downloadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            self.loading = true
            defer {
                self.loading = false; self.requestedInstallation = nil; self.downloadTask = nil
            }
            do {
                try await self.refreshRevocations()
                let entry = try await self.resolveEntry(id: id, version: version)
                guard expectedSHA256 == nil || entry.sha256 == expectedSHA256 else {
                    throw WorkshopError.invalid("工坊版本信息已变化，请刷新后重试。")
                }
                try await self.prepareInstall(entry)
            } catch is CancellationError { self.message = "已取消下载。" }
            catch { self.message = error.localizedDescription }
        }
    }

    func cancelDownload() { downloadTask?.cancel() }

    private func prepareInstall(_ entry: WorkshopCatalogEntry) async throws {
        try entry.validate(allowedPackageOrigin: localOrigin)
        if let issue = compatibilityIssue(entry) { throw WorkshopError.invalid(issue) }
        try ensureNotRevoked(entry.manifest)
        let data = try await WorkshopHTTP.get(entry.packageURL, hosts: WorkshopHTTP.githubHosts.union(["api.cliperx.com"]), limit: 6291456, localOrigin: localOrigin)
        guard Self.digest(data) == entry.sha256 else { throw WorkshopError.invalid("下载包校验失败，请刷新工坊后重试。") }
        let package = try WorkshopPackage.decode(data)
        guard package.manifest == entry.manifest else { throw WorkshopError.invalid("组件包与工坊声明不一致。") }
        if let current = packages[entry.id], current.manifest.version == entry.manifest.version,
           let old = try? Data(contentsOf: packageURL(entry.id)), Self.digest(old) != entry.sha256 {
            throw WorkshopError.invalid("同一版本的发布包已变化，请联系作者发布新版本。")
        }
        try Task.checkCancellation()
        pendingInstall = WorkshopPendingInstall(package: package, data: data, source: entry.sourceURL, entry: entry)
        message = nil
    }

    func confirmInstall(_ pending: WorkshopPendingInstall) async throws {
        if let entry = pending.entry {
            try await refreshRevocations()
            let current = try await resolveEntry(id: entry.id, version: entry.manifest.version)
            guard current.sha256 == entry.sha256 else { throw WorkshopError.invalid("发布信息已变化，请重新下载。") }
        }
        try install(pending)
    }

    func importPackage(_ url: URL) {
        guard !installInProgress, pendingInstall == nil else { return }
        do {
            let length = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard length <= 6291456 else { throw WorkshopError.invalid("组件包超过 6 MB。") }
            let data = try Data(contentsOf: url)
            pendingInstall = WorkshopPendingInstall(package: try WorkshopPackage.decode(data), data: data, source: nil)
            message = nil
        } catch { message = error.localizedDescription }
    }

    func install(_ pending: WorkshopPendingInstall) throws {
        guard !installInProgress else { return }
        installInProgress = true
        defer { installInProgress = false }
        try pending.package.validate()
        try ensureNotRevoked(pending.package.manifest)
        let decoded = try WorkshopPackage.decode(pending.data)
        guard decoded.manifest == pending.package.manifest, decoded.script == pending.package.script else {
            throw WorkshopError.invalid("安装包内容与确认信息不一致。")
        }
        let id = pending.package.manifest.id
        guard !isDevelopmentPackage(id) else {
            throw WorkshopError.invalid("请先移出同 ID 的开发组件目录，再安装正式包。")
        }
        if let current = packages[id], current.manifest.version == pending.package.manifest.version,
           current != pending.package {
            throw WorkshopError.invalid("同一版本的组件内容已变化，请让作者递增版本号。")
        }
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("packages"), withIntermediateDirectories: true)
        if let current = packages[id], current.manifest.version != pending.package.manifest.version {
            let snapshot = try snapshot(id)
            try FileManager.default.createDirectory(at: directory.appendingPathComponent("backups"), withIntermediateDirectories: true)
            try JSONEncoder().encode(snapshot).write(to: backupURL(id), options: .atomic)
        }
        // Stop the old code before replacing its durable package or publishing a new revision.
        if packages[id] != pending.package { stopApplications(for: id) }
        // A single validated package is atomically replaced. Existing state and instance IDs survive updates.
        try pending.data.write(to: packageURL(pending.package.manifest.id), options: .atomic)
        packages[pending.package.manifest.id] = pending.package
        removedBundled.remove(pending.package.manifest.id)
        defaults.set(Array(removedBundled).sorted(), forKey: "ClipNote.removedBundledWidgets.v1")
        revision += 1
        installed = packages.values.map(\.manifest).sorted { $0.name < $1.name }
        pendingInstall = nil
        message = "已安装“\(pending.package.manifest.name)”，可添加到上方布局。"
    }

    func setEnabled(_ id: String, enabled: Bool) {
        guard packages[id] != nil else { return }
        if enabled, let reason = revocationReason(id) { message = "该版本已撤销 · \(reason)"; return }
        if enabled { disabled.remove(id) } else { disabled.insert(id) }
        if !enabled {
            applicationBackground.invalidatePackage(id)
            for instanceID in applicationSessions.keys.filter({ applicationSessions[$0]?.instance.kind.pluginID == id }) { stopApplication(instanceID) }
            platform.interruptPackage(id)
            for (instanceID, runtime) in runtimes where runtime.pluginID == id { modelRequests.cancel(instance: instanceID) }
        }
        revision += 1
        defaults.set(Array(disabled).sorted(), forKey: "ClipNote.disabledCommunityWidgets.v1")
        try? platform.reconcile()
    }

    func uninstall(_ id: String) throws {
        guard WorkshopManifest.validID(id) else { return }
        guard !isDevelopmentPackage(id) else { throw WorkshopError.invalid("请在开发文件夹中移出此组件。") }
        if FileManager.default.fileExists(atPath: packageURL(id).path) { try FileManager.default.removeItem(at: packageURL(id)) }
        applicationBackground.invalidatePackage(id)
        if bundledPackages[id] != nil {
            removedBundled.insert(id)
            defaults.set(Array(removedBundled).sorted(), forKey: "ClipNote.removedBundledWidgets.v1")
        }
        packages[id] = nil
        invocationDigests[id] = nil
        for instanceID in runtimes.filter({ $0.value.pluginID == id }).keys {
            releaseRuntime(instanceID)
        }
        revision += 1
        installed.removeAll { $0.id == id }
        disabled.remove(id)
        defaults.set(Array(disabled).sorted(), forKey: "ClipNote.disabledCommunityWidgets.v1")
        // Layout instances are retained so reinstalling restores their configuration and position.
    }

    func refresh(instance: WidgetInstance, action: String? = nil) async {
        guard surfaceTails[instance.id] == nil else { return }
        _ = await evaluateInstance(instance, action: action)
        await recoverModelResponses(instance)
    }

    private func evaluateInstance(_ instance: WidgetInstance, action: String? = nil, event originalEvent: WorkshopSurfaceEvent? = nil, container: String? = nil, presentationToken: UUID? = nil, invocation: WorkshopInvocationContext? = nil, platformEffectHandler: (@MainActor ([WorkshopEffect]) async throws -> Data)? = nil, deliveryKey: String? = nil) async -> Bool {
        var event = originalEvent
        var preservesApplicationCard = invocation?.source == .applicationRefresh
        let id = instance.kind.pluginID
        guard let package = packages[id], !disabled.contains(id), !package.script.isEmpty else { return false }
        let runtime = runtime(instance.id)
        if invocation?.source == .applicationBackground { runtime.applicationBackgroundError = nil }
        runtime.pluginID = id
        guard action == nil ? !runtime.busy : !runtime.performingAction else { return false }
        let popoverToken = WorkshopSurfacePresentation.shared.instance?.id == instance.id ? WorkshopSurfacePresentation.shared.token : nil
        let previousDeadline = runtime.snapshot?.deadline
        let previousActivity = runtime.snapshot?.activity
        let requestedAction = runtime.snapshot?.actions?.first { $0.id == action }
        let token = UUID()
        runtime.generation = token
        runtime.busy = true
        runtime.performingAction = action != nil || event != nil
        defer {
            if runtime.generation == token {
                runtime.busy = false
                runtime.performingAction = false
            }
        }
        do {
            let identity = try invocationIdentity(instance)
            if package.manifest.apiVersion >= 17, event?.origin == "action", event?.operationID == nil,
               let operation = package.manifest.platform?.operations.first(where: { $0.eventID == event?.id && $0.origins.contains("user") }) {
                event?.operationID = operation.id
            }
            let source: WorkshopInvocationSource = action != nil || event?.origin == "action" ? .userAction
                : event?.origin == "input" ? .input : event?.origin == "timer" ? .deadline
                : event?.origin == "model" ? .model : .render
            let call = invocation ?? WorkshopInvocationContext(identity: identity, source: source, operationID: event?.operationID)
            let backgroundUpdate: WorkshopApplicationBackground.Update?
            if call.source == .applicationBackground {
                guard let event, event.origin == "applicationBackground", event.id == "background.updated", let jobID = event.source,
                      let rawToken = call.resources.first(where: { $0.kind == "applicationBackground" })?.id, let token = UUID(uuidString: rawToken),
                      let update = applicationBackground.currentUpdate(identity: identity, id: jobID, deliveryID: token),
                      let value = try? WorkshopApplicationValues.object(JSONDecoder().decode(WorkshopJSON.self, from: Data(event.value.utf8))),
                      value.keys.count == 2, case .string(let eventID) = value["id"], eventID == jobID,
                      case .string(let eventKey) = value["key"], eventKey == update.binding.key else { throw WorkshopPlatformError.unauthorized }
                backgroundUpdate = update
            } else {
                guard event?.origin != "applicationBackground" else { throw WorkshopPlatformError.unauthorized }
                backgroundUpdate = nil
            }
            if call.source == .application {
                guard platform.applicationEnabled(for: instance), applicationSession(for: instance).isActive else { throw WorkshopPlatformError.unauthorized }
            }
            if call.source == .applicationRefresh {
                guard action == nil, event == nil, deliveryKey == nil,
                      applicationSession(for: instance).canProjectState else { throw WorkshopPlatformError.unauthorized }
            }
            try WorkshopInvocationPolicy.validateIdentity(call, expected: identity)
            if WorkshopPlatformDefinition.eventOrigins.contains(event?.origin ?? ""), invocation == nil {
                throw WorkshopPlatformError.unauthorized
            }
            try WorkshopInvocationPolicy.authorizeOperation(manifest: package.manifest, context: call, grants: platform.grants(for: instance))
            let readsPersonalContext = ![WorkshopInvocationSource.job, .application, .applicationRefresh, .applicationBackground, .ingress, .ingressRefresh].contains(call.source)
            if call.source == .schedule || call.source == .agent {
                let permission = package.manifest.permissions
                let reads: [(Bool, String)] = [
                    (permission.systemMetrics || !permission.metrics.isEmpty, "system.metrics"),
                    (permission.fileAccess, "files.access"), (!permission.calendar.isEmpty, "system.calendar"),
                    (!permission.reminders.isEmpty, "system.reminders"), (!permission.clipboardRead.isEmpty, "clipboard.read"),
                    (permission.localData, "local.data"), (permission.keyboardUsage, "keyboard.usage"),
                    (permission.processSummary, "system.processes"), (permission.networkInfo, "system.network"),
                    (permission.deviceInfo, "system.device"), (permission.frontmostApp, "system.frontmost")]
                for (needed, capability) in reads where needed {
                    let decision = WorkshopInvocationPolicy.authorizeSnapshot(capability, manifest: package.manifest,
                        context: call, grants: platform.grants(for: instance), availability: .available)
                    guard decision.isAllowed else { throw WorkshopPlatformError.unauthorized }
                }
            }
            if let event, event.source == "island", event.origin == "action" {
                guard let activity = runtime.snapshot?.activity, let binding = event.island, activity.accepts(binding),
                      binding.action == event.id, activity.runId == event.value else { return false }
            }
            if let event, event.origin == "timer" {
                guard event.source == "deadline", let deadline = runtime.snapshot?.deadline,
                      event.value == deadline.id, event.id == deadline.event else { return true }
            }
            if event != nil, package.manifest.apiVersion < 7 || package.manifest.presentation?.workspace != "app" { throw WorkshopError.invalid("交互事件需要 API 7 工作区。") }
            if let incomingEvent = event {
                if invocation == nil { try validateSurfaceSubmission(incomingEvent, manifest: package.manifest, root: runtime.snapshot?.surface) }
                try WorkshopModelContract.validateCallback(incomingEvent, manifest: package.manifest)
                if incomingEvent.origin == "model" {
                    // A late success terminates its original request/day without overwriting a new result.
                    event = try modelRequests.eventForDelivery(incomingEvent, instance: instance.id)
                }
            }
            if action != nil, requestedAction == nil {
                throw WorkshopError.invalid("组件操作已变化，请刷新后重试。")
            }
            let fields = package.manifest.settings ?? []
            let settings = Dictionary(fields.map { ($0.key, instance.settings[$0.key] ?? $0.defaultValue) }, uniquingKeysWith: { _, last in last })
            for field in fields {
                let value: String
                if field.fieldType == "secret", call.isUserAction {
                    value = WorkshopSecrets.value(widgetID: package.manifest.id, key: field.key,
                        instanceID: package.manifest.apiVersion >= 17 ? instance.id : nil) ?? ""
                } else { value = field.fieldType == "secret" ? "" : settings[field.key] ?? field.defaultValue }
                try field.validateValue(value, requireValue: action != nil)
            }
            let secretKeys = Set(fields.filter { $0.fieldType == "secret" }.map(\.key))
            let publicSettings = settings.filter { !secretKeys.contains($0.key) }
            let fetchesSources = event == nil && !call.source.isPassiveRefresh && requestedAction?.usesCachedData != true
            let secrets = fetchesSources ? WorkshopSecrets.values(widgetID: package.manifest.id,
                keys: package.manifest.permissions.http?.secrets ?? [], instanceID: package.manifest.apiVersion >= 17 ? instance.id : nil) : [:]
            var data = runtime.sourceData, errors = runtime.sourceErrors, dates = runtime.sourceDates
            let stateURL = directory.appendingPathComponent("state/\(instance.id.uuidString).json")
            let savedState = FileManager.default.fileExists(atPath: stateURL.path) ? try Data(contentsOf: stateURL) : nil
            let stateDocument = try WorkshopStateDocument.decode(savedState, instanceID: instance.id)
            if let deliveryKey, stateDocument.consumed.contains(deliveryKey) { return true }
            let encodedState = try JSONEncoder().encode(stateDocument.state)
            let state = try JSONSerialization.jsonObject(with: encodedState) as! [String: Any]
            var applicationContext: [String: Any]?
            var projectedApplication: WorkshopApplicationSession?
            if package.manifest.application != nil {
                let app = applicationSession(for: instance)
                var values: [String: Any] = ["route": app.route, "active": app.isActive, "suspended": app.suspended]
                preservesApplicationCard = app.canProjectState || call.source == .applicationBackground
                if let snapshot = try await app.stateProjection() {
                    values["state"] = try JSONSerialization.jsonObject(with: WorkshopApplicationValues.encode(snapshot, limit: WorkshopApplicationStorage.maximumStateBytes))
                    projectedApplication = app
                } else if call.source == .applicationRefresh { throw WorkshopPlatformError.unauthorized }
                applicationContext = values
                if let background = try app.backgroundProjection() {
                    applicationContext?["background"] = try JSONSerialization.jsonObject(with: WorkshopApplicationValues.encode(background, limit: 524288))
                }
                preservesApplicationCard = projectedApplication != nil && action == nil && event == nil || call.source == .applicationBackground
            }
            try Task.checkCancellation()
            guard runtime.generation == token, !disabled.contains(id), packages[id] == package else { return false }
            if call.source != .applicationRefresh, call.source != .applicationBackground, action == nil, runtime.snapshot == nil, !(package.manifest.sources ?? [:]).isEmpty {
                var initialContext: [String: Any] = ["now": ISO8601DateFormatter().string(from: .now),
                    "settings": publicSettings, "state": state, "data": data, "errors": errors, "dataUpdatedAt": dates]
                if let applicationContext { initialContext["application"] = applicationContext }
                if let initial = try? await WorkshopExecutor.shared.evaluate(script: package.script, context: initialContext, action: nil, apiVersion: package.manifest.apiVersion),
                   runtime.generation == token, !Task.isCancelled, initial.effects.isEmpty,
                   projectedApplication?.canProjectState != false {
                    runtime.snapshot = initial.view
                }
                guard runtime.generation == token else { return false }
                try Task.checkCancellation()
            }
            for (key, source) in fetchesSources ? package.manifest.sources ?? [:] : [:] {
                do {
                    let request = try package.manifest.sourceRequest(source, settings: settings, secrets: secrets)
                    try WorkshopInvocationPolicy.authorizeHTTPRequest(request, manifest: package.manifest, context: call, grants: platform.grants(for: instance))
                    let bytes = try await WorkshopHTTP.send(request, hosts: Set(package.manifest.permissions.network), limit: 65536)
                    data[key] = try JSONSerialization.jsonObject(with: bytes, options: [.fragmentsAllowed])
                    errors[key] = nil
                    dates[key] = ISO8601DateFormatter().string(from: .now)
                } catch {
                    try Task.checkCancellation()
                    errors[key] = String(error.localizedDescription.prefix(200))
                }
                guard runtime.generation == token else { return false }
            }
            var context: [String: Any] = ["now": ISO8601DateFormatter().string(from: .now), "settings": publicSettings,
                                          "state": state, "data": data, "errors": errors, "dataUpdatedAt": dates]
            if readsPersonalContext, package.manifest.permissions.fileAccess { context["files"] = await WorkshopFilesService.shared.context(instance.id, images: images) }
            if readsPersonalContext, package.manifest.permissions.systemMetrics {
                let metrics = IslandMetricsProvider.shared.stats
                var snapshot: [String: Any] = ["cpuPercent": metrics.cpuUsage, "memoryUsedBytes": metrics.memoryBreakdown.usedBytes,
                                               "memoryTotalBytes": metrics.memoryBreakdown.totalBytes, "downloadMBps": metrics.networkDownload,
                                               "uploadMBps": metrics.networkUpload]
                if let volume = try? FileManager.default.homeDirectoryForCurrentUser.resourceValues(
                    forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
                    if let total = volume.volumeTotalCapacity { snapshot["diskTotal"] = total }
                    if let free = volume.volumeAvailableCapacityForImportantUsage { snapshot["diskAvailable"] = free }
                }
                context["metrics"] = snapshot
            }
            if readsPersonalContext, package.manifest.apiVersion >= 13 {
                let extended = await WorkshopCapabilityService.shared.context(permissions: package.manifest.permissions,
                    allowAuthorizationPrompt: call.isUserAction)
                for (key, value) in extended {
                    if key == "metrics", var existing = context["metrics"] as? [String: Any], let extra = value as? [String: Any] {
                        existing.merge(extra) { _, new in new }
                        context["metrics"] = existing
                    } else {
                        context[key] = value
                    }
                }
                if package.manifest.permissions.localData {
                    context["localData"] = WorkshopLocalDataStore.shared.context(instance: instance.id, manifest: package.manifest)
                }
            }
            if package.manifest.apiVersion >= 8 {
                let viewport = WorkshopSurfacePopoverMetrics.size(package.manifest)
                context["viewport"] = ["width": viewport.width, "height": viewport.height]
                if readsPersonalContext, package.manifest.permissions.keyboardUsage { context["keyboard"] = WorkshopKeyboardUsage.shared.context }
            }
            if package.manifest.apiVersion >= 10 {
                context["surface"] = ["container": container ?? surfaceContainer(instance)]
                context["timeZoneOffsetMinutes"] = TimeZone.current.secondsFromGMT() / 60
                context["timeZone"] = TimeZone.current.identifier
                let formatter = ISO8601DateFormatter()
                formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                context["now"] = formatter.string(from: .now)
                if call.source != .applicationRefresh, package.manifest.permissions.notifications { context["notifications"] = await WorkshopNotifications.shared.context() }
            }
            if readsPersonalContext, package.manifest.permissions.powerManagement { context["power"] = WorkshopKeepAwakeService.shared.context }
            let capabilities: [String: Any]
            if !readsPersonalContext || call.source.requiresGrant { capabilities = [:] }
            else { capabilities = await WorkshopAIHost.shared.context(instance: instance, permissions: package.manifest.permissions) }
            guard runtime.generation == token else { return false }
            context.merge(capabilities) { _, new in new }
            if call.source != .applicationRefresh, call.source != .applicationBackground, package.manifest.apiVersion >= 17, package.manifest.platform != nil {
                context["datasets"] = try platform.datasetContext(instance: instance)
                context["invocation"] = ["requestID": call.requestID.uuidString, "origin": call.source.operationOrigin,
                    "operationID": call.operationID ?? ""]
                if package.manifest.permissions.modelGeneration {
                    context["model"] = ["sources": platform.modelSources(for: instance).map(\.dictionary)]
                }
            }
            if let applicationContext { context["application"] = applicationContext }
            // A normal exit journals the latest typed values before the process stops.
            // Replay input only, with effects prohibited, before exposing recovered content.
            var recoveredInputs = false
            if call.source != .applicationRefresh, event == nil, runtime.snapshot == nil, package.manifest.apiVersion >= 7,
               let journal = try? Data(contentsOf: surfaceJournalURL(instance.id)),
               let inputs = try? JSONDecoder().decode([WorkshopSurfaceEvent].self, from: journal) {
                let saved = try await WorkshopExecutor.shared.evaluate(script: package.script, context: context, action: nil, apiVersion: package.manifest.apiVersion)
                try validateEffects(saved.effects, manifest: package.manifest, userAction: false)
                runtime.snapshot = saved.view
                do {
                    for input in inputs {
                        try WorkshopModelContract.validateCallback(input, manifest: package.manifest)
                        let recoveredEvent = input.origin == "model" ? try modelRequests.eventForDelivery(input, instance: instance.id) : input
                        let recovered = try await WorkshopExecutor.shared.evaluate(script: package.script, context: context, action: nil, event: recoveredEvent, apiVersion: package.manifest.apiVersion)
                        try validateEffects(recovered.effects, manifest: package.manifest, userAction: false, event: recoveredEvent)
                        context["state"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(recovered.state))
                    }
                    recoveredInputs = true
                } catch {
                    for input in inputs { rememberSurfaceInput(input, instance: instance) }
                    surfaceSession(for: instance).restoreDrafts(inputs.filter { $0.origin != "model" })
                    throw error
                }
            }
            let result = try await WorkshopExecutor.shared.evaluate(script: package.script, context: context, action: action, event: event, apiVersion: package.manifest.apiVersion)
            try Task.checkCancellation()
            guard runtime.generation == token, !disabled.contains(id), packages[id] == package,
                  projectedApplication?.canProjectState != false,
                  backgroundUpdate.map({ applicationBackground.isCurrent($0) }) != false else { return false }
            try validateEffects(result.effects, manifest: package.manifest, userAction: action != nil || event?.origin == "action", event: event,
                                invocation: call, grants: platform.grants(for: instance))
            if call.operationID != nil {
                guard result.effects.filter({ ["model.request", "exec.request"].contains($0.type) }).count <= 1 else {
                    throw WorkshopPlatformError.invalid("一个业务操作最多发起一次模型或本机执行。")
                }
            }
            try validateSnapshot(result.view, manifest: package.manifest)
            if let backgroundUpdate {
                guard result.view.deadline == previousDeadline else { throw WorkshopPlatformError.invalid("后台观察不能创建截止任务。") }
                if result.effects.contains(where: { $0.type == "notification.post" }) {
                    guard (await WorkshopNotifications.shared.context())["authorization"] as? String == "authorized" else { throw WorkshopPlatformError.unavailable("系统通知尚未获允许，未消费提醒事件。") }
                    try Task.checkCancellation()
                    guard runtime.generation == token, applicationBackground.isCurrent(backgroundUpdate) else { return false }
                }
            }
            if event?.origin == "navigation", result.view.activity != previousActivity || result.view.deadline != previousDeadline {
                throw WorkshopError.invalid("打开页面不能改变正在进行的活动。")
            }
            if let presentationToken, WorkshopSurfacePresentation.shared.token != presentationToken { return false }
            if call.source == .applicationRefresh {
                // A state projection changes only the card. It neither rewrites
                // widget business state nor replays callbacks or opens a surface.
                runtime.snapshot = result.view
                runtime.error = nil
                return true
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let stateData = try encoder.encode(result.state)
            guard stateData.count <= (package.manifest.apiVersion >= 7 ? 1_048_576 : 16384) else { throw WorkshopError.invalid("组件存储已满，请先导出或整理记录；已有数据保持不变。") }
            var pendingKeys = deliveryKey == nil ? stateDocument.consumed : try platform.pendingDeliveryKeys(instance: instance)
            if deliveryKey != nil { pendingKeys.formUnion(applicationBackground.pendingKeys(identity: identity)) }
            let storedData = try stateDocument.encoded(state: result.state, deliveryKey: deliveryKey,
                pendingKeys: pendingKeys, useEnvelope: package.manifest.apiVersion >= 17)
            if savedState != storedData, savedState != nil || !result.state.isEmpty || deliveryKey != nil {
                try FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try storedData.write(to: stateURL, options: .atomic)
            }
            if recoveredInputs { try? FileManager.default.removeItem(at: surfaceJournalURL(instance.id)) }
            runtime.sourceData = data
            runtime.sourceErrors = errors
            runtime.sourceDates = dates
            if container == "popover", WorkshopToolWorkspace.shared.activeID == instance.id { WorkshopToolWorkspace.shared.close() }
            runtime.snapshot = result.view
            runtime.error = nil
            if action != nil || event?.origin == "action", let activity = result.view.activity, activity.state == "running",
               previousActivity?.state != "running" || previousActivity?.runId != activity.runId {
                IslandActivityController.shared.updateWidgets(WidgetPluginRegistry.shared.islandActivities.filter { $0.instanceID != instance.id }
                    + [IslandWidgetActivity(instanceID: instance.id, name: package.manifest.name, activity: activity,
                                            deadline: result.view.deadline.flatMap { WorkshopDate.parse($0.at) })])
                IslandActivityController.shared.userStarted("widget:" + instance.id.uuidString)
            }
            if call.source != .applicationBackground, package.manifest.permissions.imageImport || package.manifest.permissions.fileAccess {
                let viewData = try encoder.encode(result.view)
                let retained = WorkshopImageLibrary.references(in: stateData).union(WorkshopImageLibrary.references(in: viewData)).union(WorkshopFilesService.shared.imageReferences(instance.id))
                Task { await images.scheduleCleanup(instance: instance.id, keeping: retained) }
            }
            for effect in result.effects {
                try Task.checkCancellation()
                guard runtime.generation == token, !disabled.contains(id), packages[id] == package else { return false }
                try WorkshopInvocationPolicy.validateIdentity(call, expected: invocationIdentity(instance))
                try WorkshopInvocationPolicy.authorizeEffects([effect], manifest: package.manifest, context: call,
                    grants: platform.grants(for: instance), executionHandlerAvailable: true)
                if let platformEffectHandler, ["model.request", "exec.request"].contains(effect.type) {
                    _ = try await platformEffectHandler([effect])
                    continue
                }
                if effect.type == "exec.request" || effect.type == "model.request" && call.operationID != nil && package.manifest.apiVersion >= 17 {
                    try platform.submitPrepared(effect, instance: instance, context: call)
                    continue
                }
                if effect.type == "application.request" {
                    let request = try WorkshopApplicationBridgeRequest.decode(Data(effect.value.utf8))
                    try request.validate(manifest: package.manifest)
                    applicationSession(for: instance).performNative(request, requiresVisible: call.source == .application)
                    continue
                }
                if effect.type == "surface.open" { continue }
                else if effect.type == "notification.authorize" { await WorkshopNotifications.shared.authorize() }
                else if effect.type == "notification.post" {
                    let request = try WorkshopNotificationRequest.decode(effect.value)
                    if let backgroundUpdate {
                        guard applicationBackground.isCurrent(backgroundUpdate) else { throw CancellationError() }
                        if let notice = try applicationBackground.claimNotification(backgroundUpdate, id: request.id) {
                            try await WorkshopNotifications.shared.postApplication(request, instance: instance.id, token: notice) { [weak self] in
                                self?.applicationBackground.isCurrent(backgroundUpdate) == true
                            }
                        }
                        continue
                    }
                    await WorkshopNotifications.shared.post(request, instance: instance.id)
                }
                else if effect.type.hasPrefix("keyboard.") { WorkshopKeyboardUsage.shared.perform(effect) }
                else if effect.type == "surface.close" { runtime.surfaceDismissal = UUID() }
                else if effect.type == "settings.open" { runtime.surfaceDismissal = UUID(); configurationRequest = instance.id }
                else if effect.type == "image.open" { try performImageImport(effect, instance: instance) }
                else if effect.type == "model.request" { try performModelRequest(effect, instance: instance) }
                else if effect.type == "files.engine" { try await WorkshopNativeEngines.shared.perform(effect, instance: instance, permissions: package.manifest.permissions, images: images) }
                else if effect.type.hasPrefix("files.") { try await WorkshopFilesService.shared.perform(effect, instance: instance, images: images, notificationsAllowed: package.manifest.permissions.notifications) }
                else if effect.type.hasPrefix("file.") { try performSurfaceFile(effect, instance: instance) }
                else { try perform(effect) }
                await WorkshopAIHost.shared.perform(effect, instance: instance)
                if package.manifest.permissions.powerManagement { await WorkshopKeepAwakeService.shared.perform(effect) }
            }
            if let route = result.effects.last(where: { $0.type == "surface.open" })?.value,
               popoverToken == nil || popoverToken == WorkshopSurfacePresentation.shared.token {
                context["surface"] = ["container": route]
                context["state"] = try JSONSerialization.jsonObject(with: stateData)
                let routed = try await WorkshopExecutor.shared.evaluate(script: package.script, context: context, action: nil, apiVersion: package.manifest.apiVersion)
                try validateEffects(routed.effects, manifest: package.manifest, userAction: false)
                try validateSnapshot(routed.view, manifest: package.manifest)
                guard runtime.generation == token, popoverToken == nil || popoverToken == WorkshopSurfacePresentation.shared.token else { return false }
                runtime.snapshot = routed.view
                if route == "workspace" {
                    runtime.surfaceDismissal = UUID()
                    WorkshopToolWorkspace.shared.open(instance, rendererID: "app")
                } else if WorkshopToolWorkspace.shared.activeID == instance.id { WorkshopToolWorkspace.shared.close() }
                runtime.surfaceRoute = WorkshopSurfaceRoute(container: route)
                WorkshopSurfacePresentation.shared.route(instance, container: route)
            }
            if result.effects.contains(where: { $0.type == "notification.authorize" }) {
                context["notifications"] = await WorkshopNotifications.shared.context()
                context["state"] = try JSONSerialization.jsonObject(with: stateData)
                let refreshed = try await WorkshopExecutor.shared.evaluate(script: package.script, context: context, action: nil, apiVersion: package.manifest.apiVersion)
                try validateEffects(refreshed.effects, manifest: package.manifest, userAction: false)
                try validateSnapshot(refreshed.view, manifest: package.manifest)
                if runtime.generation == token { runtime.snapshot = refreshed.view }
            }
            if result.effects.contains(where: { $0.type.hasPrefix("files.") }) {
                context["files"] = await WorkshopFilesService.shared.context(instance.id, images: images)
                context["state"] = try JSONSerialization.jsonObject(with: stateData)
                let refreshed = try await WorkshopExecutor.shared.evaluate(script: package.script, context: context, action: nil, apiVersion: package.manifest.apiVersion)
                try validateSnapshot(refreshed.view, manifest: package.manifest)
                if runtime.generation == token { runtime.snapshot = refreshed.view }
            }
            if call.source != .applicationBackground { scheduleDeadline(instance) }
            if result.effects.contains(where: { $0.type == "aiUsage.refresh" || $0.type.hasPrefix("power.") }) {
                if package.manifest.permissions.powerManagement { context["power"] = WorkshopKeepAwakeService.shared.context }
                context.merge(await WorkshopAIHost.shared.context(instance: instance, permissions: package.manifest.permissions)) { _, new in new }
                context["state"] = try JSONSerialization.jsonObject(with: stateData)
                let refreshed = try await WorkshopExecutor.shared.evaluate(script: package.script, context: context, action: nil, apiVersion: package.manifest.apiVersion)
                try validateEffects(refreshed.effects, manifest: package.manifest, userAction: false)
                try validateSnapshot(refreshed.view, manifest: package.manifest)
                if runtime.generation == token { runtime.snapshot = refreshed.view }
            }
            return true
        } catch is CancellationError {
            return false
        } catch {
            if runtime.generation == token {
                let detail = String(error.localizedDescription.prefix(300))
                if invocation?.source == .applicationBackground { runtime.applicationBackgroundError = detail }
                if preservesApplicationCard, runtime.snapshot != nil { message = "应用卡片未更新：" + detail }
                else { runtime.error = detail }
            }
            return false
        }
    }

    private func validateSurfaceSubmission(_ event: WorkshopSurfaceEvent, manifest: WorkshopManifest, root: WorkshopSurfaceNode?) throws {
        let textEdit = manifest.apiVersion >= 16 && event.origin == "input"
        guard event.source != "island", event.origin == "action" || textEdit else { return }
        guard let root else {
            if manifest.apiVersion >= 16 { throw WorkshopError.invalid("组件界面尚未就绪，请稍后重试。") }
            return
        }
        var source: WorkshopSurfaceNode?
        var sourceEnabled = false
        var declaredSubmission = false
        func visit(_ node: WorkshopSurfaceNode, enabled: Bool) {
            let enabled = enabled && node.disabled != true
            if node.id == event.source { source = node; sourceEnabled = enabled }
            if node.kind == "input", node.submitEvent == event.id { declaredSubmission = true }
            for child in node.children ?? [] { visit(child, enabled: enabled) }
        }
        visit(root, enabled: true)
        let textEntry = source?.kind == "input" || source?.kind == "editor"
        guard textEntry || declaredSubmission else { return }
        if textEdit {
            guard let source, textEntry, sourceEnabled, source.event == event.id,
                  event.value.count <= (source.maxLength ?? (source.kind == "input" ? 300 : 200_000)) else {
                throw WorkshopError.invalid("输入编辑事件与当前界面不一致，或内容超过上限。")
            }
            return
        }
        // A visible button may intentionally share the input's business handler.
        if let source, !textEntry, sourceEnabled, source.event == event.id { return }
        guard manifest.apiVersion >= 16, let source, source.kind == "input", sourceEnabled,
              source.submitEvent == event.id, event.value.count <= (source.maxLength ?? 300) else {
            throw WorkshopError.invalid("输入提交事件与当前界面不一致，或内容超过上限。")
        }
    }

    private func validateSnapshot(_ view: WorkshopSnapshot, manifest: WorkshopManifest) throws {
        guard manifest.apiVersion >= 12 || view.readings == nil else { throw WorkshopError.invalid("双读数卡片需要 API 12。") }
        guard manifest.apiVersion >= 5 || view.blocks == nil && !(view.actions ?? []).contains(where: { $0.group != nil }) else {
            throw WorkshopError.invalid("内容区块和操作分组需要 API 5。")
        }
        guard view.surface == nil || manifest.apiVersion >= 7 && manifest.presentation?.workspace == "app" else { throw WorkshopError.invalid("交互界面超出组件声明。") }
        guard manifest.apiVersion >= 16 || view.surface?.requiresAPI16 != true else { throw WorkshopError.invalid("界面样式和提交事件需要 API 16。") }
        guard manifest.apiVersion >= 14 || view.surface?.requiresAPI14 != true else { throw WorkshopError.invalid("像素序列需要 API 14。") }
        guard manifest.apiVersion >= 12 || view.surface?.requiresAPI12 != true else { throw WorkshopError.invalid("多选文件界面需要 API 12。") }
        guard manifest.apiVersion >= 8 || view.surface?.requiresAPI8 != true else { throw WorkshopError.invalid("此界面需要 API 8。") }
        guard manifest.apiVersion >= 9 || view.image == nil && view.coverText == nil && view.surface?.requiresAPI9 != true else { throw WorkshopError.invalid("照片界面需要 API 9。") }
        try view.validateActivity(manifest: manifest)
        guard manifest.apiVersion >= 10 || view.deadline == nil && view.surface?.requiresAPI10 != true else { throw WorkshopError.invalid("计时界面需要 API 10。") }
        guard view.deadline == nil || manifest.presentation?.workspace == "app" else { throw WorkshopError.invalid("截止事件需要包内界面。") }
        guard view.image?.hasPrefix("media:") != true && view.surface?.importsImages != true || manifest.permissions.imageImport || manifest.permissions.fileAccess else { throw WorkshopError.invalid("组件未声明照片访问权限。") }
    }

    private func validateEffects(_ effects: [WorkshopEffect], manifest: WorkshopManifest, userAction: Bool, event: WorkshopSurfaceEvent? = nil,
                                 invocation: WorkshopInvocationContext? = nil, grants: [WorkshopInvocationGrant] = []) throws {
        var authorizedPlatform = false
        if let invocation {
            try WorkshopInvocationPolicy.authorizeEffects(effects, manifest: manifest, context: invocation, grants: grants,
                executionHandlerAvailable: true)
            authorizedPlatform = invocation.source.requiresGrant && [.schedule, .agent].contains(invocation.source)
        }
        try WorkshopModelContract.validateEffects(effects, manifest: manifest, userAction: userAction, event: event,
                                                  authorizedPlatformOperation: authorizedPlatform)
        let applicationEvent = invocation?.source == .application && event?.origin == "application" && manifest.apiVersion >= 18
            && effects.allSatisfy { $0.type == "application.request" }
        let backgroundEvent = invocation?.source == .applicationBackground && event?.origin == "applicationBackground"
            && event?.id == "background.updated" && manifest.apiVersion >= 18
            && manifest.application?.capabilities.contains("background") == true && effects.allSatisfy { $0.type == "notification.post" }
        let timerEvent = manifest.apiVersion >= 10 && event?.origin == "timer" && event?.source == "deadline"
        let queryEvent = manifest.apiVersion >= 12 && event?.origin == "input" && effects.allSatisfy { $0.type == "files.query" }
        guard effects.count <= 4, effects.isEmpty || userAction || applicationEvent || backgroundEvent || authorizedPlatform || queryEvent || timerEvent && effects.allSatisfy({ $0.type == "notification.post" }) else { throw WorkshopError.invalid("组件后台刷新只能更新显示内容。") }
        for effect in effects {
            guard effect.value.utf8.count <= (manifest.apiVersion >= 7 ? 2_097_152 : 8192) else { throw WorkshopError.invalid("操作内容过长。") }
            switch effect.type {
            case "application.request":
                guard userAction || applicationEvent, manifest.apiVersion >= 18 else { throw WorkshopPlatformError.unauthorized }
                let request = try WorkshopApplicationBridgeRequest.decode(Data(effect.value.utf8))
                try request.validate(manifest: manifest)
            case "exec.request":
                guard manifest.apiVersion >= 17, invocation?.operationID != nil else { throw WorkshopPlatformError.unauthorized }
                _ = try WorkshopExecRequest.decode(effect.value)
            case "model.request":
                break // API 15 validation above also rejects effects returned from model callbacks.
            case let type where type.hasPrefix("files."):
                guard manifest.apiVersion >= 12, manifest.permissions.fileAccess,
                      ["files.authorize", "files.revoke", "files.scan", "files.cancel", "files.query", "files.apply", "files.restore", "files.reveal", "files.inspect", "files.system", "files.terminate", "files.engine"].contains(type) else { throw WorkshopError.invalid("组件未声明文件访问能力。") }
                let request = try WorkshopFileAccessRequest.decode(effect.value)
                if type == "files.engine" { try WorkshopNativeEngines.validate(request, permissions: manifest.permissions) }
                if ["files.apply", "files.restore"].contains(type), !manifest.permissions.fileManagement { throw WorkshopError.invalid("组件未声明文件管理能力。") }
                if type == "files.apply", (request.mode == "remove" || request.plan?.contains(where: { $0.mode == "remove" }) == true), !manifest.permissions.filePermanentDelete { throw WorkshopError.invalid("组件未声明永久删除能力。") }
                if request.notify == true, !manifest.permissions.notifications { throw WorkshopError.invalid("组件未声明通知能力。") }
                if type == "files.terminate", !manifest.permissions.processControl { throw WorkshopError.invalid("组件未声明进程控制能力。") }
            case "surface.open":
                guard userAction, manifest.apiVersion >= 10, manifest.presentation?.workspace == "app",
                      manifest.presentation?.popover == true, ["popover", "workspace"].contains(effect.value) else { throw WorkshopError.invalid("组件容器路由无效。") }
            case "notification.authorize":
                guard userAction, manifest.apiVersion >= 10, manifest.permissions.notifications, effect.value.isEmpty else { throw WorkshopError.invalid("提醒授权需要显式操作与权限声明。") }
            case "notification.post":
                let notification = try WorkshopNotificationRequest.decode(effect.value)
                guard manifest.permissions.notifications,
                      timerEvent && notification.id == event?.value || authorizedPlatform || backgroundEvent && manifest.application?.capabilities.contains("notifications") == true else { throw WorkshopError.invalid("提醒必须来自本组件的已授权事件。") }
            case "clipboard.write":
                guard manifest.permissions.clipboardWrite else { throw WorkshopError.invalid("组件未声明剪贴板写入权限。") }
            case "openURL":
                guard manifest.permissions.openURL, let url = URL(string: effect.value), url.scheme == "https",
                      url.user == nil, url.password == nil, let host = url.host, WorkshopManifest.validNetworkHost(host) else {
                    throw WorkshopError.invalid("组件打开网页的权限或地址无效。")
                }
            case "tool.open":
                guard manifest.apiVersion >= 5, manifest.presentation?.workspace == "tool", effect.value.isEmpty else {
                    throw WorkshopError.invalid("工具操作需要已声明的工具工作区。")
                }
            case "context.prepare", "text.process", "aiUsage.refresh", "basket.open":
                let permitted = effect.type == "context.prepare" ? manifest.permissions.contextPreparation
                    : effect.type == "text.process" ? manifest.permissions.textProcessing
                    : effect.type == "basket.open" ? manifest.permissions.collectionBasket : manifest.permissions.aiUsage
                guard manifest.apiVersion >= 2, permitted, effect.value.isEmpty else {
                    throw WorkshopError.invalid("组件未声明对应的原生任务能力权限。")
                }
                let workspaces = ["context.prepare": "context", "text.process": "text", "basket.open": "basket"]
                if let workspace = workspaces[effect.type], !manifest.supportsWorkspace(workspace) {
                    throw WorkshopError.invalid("操作超出了组件声明的工作区。")
                }
            case "music.playPause", "music.previous", "music.next", "agent.open":
                let permitted = effect.type == "agent.open" ? manifest.permissions.agentConversations : manifest.permissions.musicControl
                guard manifest.apiVersion >= 3, permitted, effect.value.isEmpty else {
                    throw WorkshopError.invalid("组件未声明对应的音乐或 Agent 能力权限。")
                }
                if effect.type == "agent.open", !manifest.supportsWorkspace("agent") {
                    throw WorkshopError.invalid("操作超出了组件声明的工作区。")
                }
            case "power.setMode", "power.toggleLid":
                let validValue = effect.type == "power.setMode" ? ["automatic", "manual", "off"].contains(effect.value) : effect.value.isEmpty
                guard manifest.apiVersion >= 3, manifest.permissions.powerManagement, validValue else {
                    throw WorkshopError.invalid("组件未声明电源管理权限或请求了无效模式。")
                }
            case "keyboard.authorize", "keyboard.setPaused", "keyboard.retry":
                guard manifest.apiVersion >= 8, manifest.permissions.keyboardUsage,
                      effect.type == "keyboard.setPaused" ? ["true", "false"].contains(effect.value) : effect.value.isEmpty else {
                    throw WorkshopError.invalid("组件未声明按键汇总权限或操作无效。")
                }
            case "surface.close":
                guard manifest.apiVersion >= 8, manifest.presentation?.workspace == "app", effect.value.isEmpty else { throw WorkshopError.invalid("关闭操作需要包内界面。") }
            case "settings.open":
                guard userAction, !(manifest.settings ?? []).isEmpty || manifest.platform != nil || manifest.application != nil, effect.value.isEmpty else { throw WorkshopError.invalid("组件没有可打开的配置项。") }
            case "file.save", "file.open":
                guard manifest.apiVersion >= 7, effect.type == "file.save" ? manifest.permissions.fileWrite : manifest.permissions.fileRead else { throw WorkshopError.invalid("组件未声明文件操作权限。") }
                _ = try WorkshopFileRequest.decode(effect.value, writing: effect.type == "file.save")
            case "image.open":
                guard manifest.apiVersion >= 9, manifest.permissions.imageImport else { throw WorkshopError.invalid("组件未声明照片导入权限。") }
                _ = try WorkshopImageRequest.decode(effect.value)
            case "system.volume", "system.mute", "system.darkMode", "system.brightness", "system.openApp", "shortcut.run":
                guard userAction || authorizedPlatform, manifest.apiVersion >= 13 else { throw WorkshopError.invalid("系统动作需要显式操作或该来源的独立授权。") }
                try WorkshopSystemActions.validate(type: effect.type, value: effect.value, permissions: manifest.permissions)
            default: throw WorkshopError.invalid("组件请求了当前版本不支持的操作。")
            }
        }
    }

    private func surfaceContainer(_ instance: WidgetInstance) -> String {
        if manifest(instance.kind.pluginID)?.presentation?.popover != true { return "workspace" }
        if WorkshopSurfacePresentation.shared.instance?.id == instance.id { return "popover" }
        return WorkshopToolWorkspace.shared.activeID == instance.id ? "workspace" : "popover"
    }

    private func scheduleDeadline(_ instance: WidgetInstance) {
        deadlineScheduler.reconcile(instance.id, deadline: runtime(instance.id).snapshot?.deadline) { [weak self] deadline in
            guard let self, self.manifest(instance.kind.pluginID) != nil, !self.disabled.contains(instance.kind.pluginID),
                  self.runtime(instance.id).snapshot?.deadline == deadline else { return true }
            await self.surfaceSession(for: instance).flush()
            return await self.sendSurfaceEvent(.init(id: deadline.event, value: deadline.id, source: "deadline", origin: "timer"), instance: instance)
        }
    }

    private func perform(_ effect: WorkshopEffect) throws {
        if effect.type == "clipboard.write" {
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.setString(effect.value, forType: .string) else {
                throw WorkshopError.invalid("未能写入剪贴板。")
            }
        } else if effect.type == "openURL", let url = URL(string: effect.value) {
            guard NSWorkspace.shared.open(url) else { throw WorkshopError.invalid("未能打开链接，请重试。") }
        } else if effect.type.hasPrefix("system.") || effect.type == "shortcut.run" {
            try WorkshopSystemActions.perform(type: effect.type, value: effect.value)
        }
    }

    private func reloadInstalled() {
        packages = bundledPackages.filter { !removedBundled.contains($0.key) }
        let files = (try? FileManager.default.contentsOfDirectory(at: directory.appendingPathComponent("packages"), includingPropertiesForKeys: [.fileSizeKey])) ?? []
        for url in files where url.pathExtension == "cliperxwidget" {
            guard (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) ?? 0 <= 6291456,
                  let data = try? Data(contentsOf: url), let package = try? WorkshopPackage.decode(data),
                  url.deletingPathExtension().lastPathComponent == package.manifest.id else { continue }
            packages[package.manifest.id] = package
        }
        installed = packages.values.map(\.manifest).sorted { $0.name < $1.name }
    }

    func revocationReason(_ id: String) -> String? {
        guard let version = packages[id]?.manifest.version else { return nil }
        return revocations.first { $0.widgetId == id && $0.version == version }?.reason
    }

    func rollbackVersion(_ id: String) -> String? {
        guard !isDevelopmentPackage(id) else { return nil }
        guard let data = try? Data(contentsOf: backupURL(id)),
              let saved = try? JSONDecoder().decode(WorkshopRollback.self, from: data),
              let package = try? WorkshopPackage.decode(saved.package),
              (try? ensureNotRevoked(package.manifest)) != nil else { return nil }
        return package.manifest.version
    }

    func rollback(_ id: String) throws -> [UUID: [String: String]] {
        guard !installInProgress, WorkshopManifest.validID(id) else { throw WorkshopError.invalid("组件正在安装，请稍后重试。") }
        guard !isDevelopmentPackage(id) else { throw WorkshopError.invalid("开发组件请直接修改源码。") }
        let saved = try JSONDecoder().decode(WorkshopRollback.self, from: Data(contentsOf: backupURL(id)))
        let previous = try WorkshopPackage.decode(saved.package)
        try ensureNotRevoked(previous.manifest)
        let current = try snapshot(id)
        let journal = WorkshopRollbackJournal(widgetId: id, snapshot: current)
        try JSONEncoder().encode(journal).write(to: directory.appendingPathComponent("rollback-journal.json"), options: .atomic)
        stopApplications(for: id)
        installInProgress = true
        let instanceIDs = Set(IslandWidgetPreferences.shared.configuration.widgets.filter { $0.kind.pluginID == id }.map(\.id))
        for (instanceID, runtime) in runtimes where instanceIDs.contains(instanceID) { runtime.generation = UUID(); runtime.busy = false }
        defer { installInProgress = false }
        do {
            try restoreSnapshot(saved, id: id)
            try FileManager.default.removeItem(at: directory.appendingPathComponent("rollback-journal.json"))
        } catch {
            try? restoreSnapshot(current, id: id)
            throw error
        }
        try? FileManager.default.removeItem(at: backupURL(id))
        packages[id] = previous
        installed = packages.values.map(\.manifest).sorted { $0.name < $1.name }
        revision += 1
        message = "已恢复“\(previous.manifest.name)”v\(previous.manifest.version)。"
        return Dictionary(saved.settings.compactMap { key, value in UUID(uuidString: key).map { ($0, value) } }, uniquingKeysWith: { first, _ in first })
    }

    private func snapshot(_ id: String) throws -> WorkshopRollback {
        guard let package = packages[id] else { throw WorkshopError.invalid("组件尚未安装。") }
        let packageData = try ((try? Data(contentsOf: packageURL(id))) ?? JSONEncoder().encode(package))
        let instances = IslandWidgetPreferences.shared.configuration.widgets.filter { $0.kind.pluginID == id }
        var states: [String: Data] = [:], settings: [String: [String: String]] = [:]
        for instance in instances {
            let key = instance.id.uuidString
            let file = stateURL(key)
            if FileManager.default.fileExists(atPath: file.path) {
                // An unreadable existing store must abort the update, not become
                // a missing-state backup that a later rollback could erase.
                states[key] = try Data(contentsOf: file)
            }
            settings[key] = instance.settings
        }
        return WorkshopRollback(package: packageData, states: states, settings: settings)
    }

    private func restoreSnapshot(_ snapshot: WorkshopRollback, id: String) throws {
        let package = try WorkshopPackage.decode(snapshot.package)
        guard package.manifest.id == id else { throw WorkshopError.invalid("回退包与组件不一致。") }
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("state"), withIntermediateDirectories: true)
        for key in snapshot.settings.keys where UUID(uuidString: key) != nil {
            if let data = snapshot.states[key] { try data.write(to: stateURL(key), options: .atomic) }
            else if FileManager.default.fileExists(atPath: stateURL(key).path) { try FileManager.default.removeItem(at: stateURL(key)) }
        }
        try snapshot.package.write(to: packageURL(id), options: .atomic)
        if let data = defaults.data(forKey: "ClipNote.widgetLayout.v4"),
           var layout = try? JSONDecoder().decode(WidgetConfiguration.self, from: data) {
            for page in layout.pages.indices {
                for index in layout.pages[page].widgets.indices {
                    let key = layout.pages[page].widgets[index].id.uuidString
                    if let settings = snapshot.settings[key] { layout.pages[page].widgets[index].settings = settings }
                }
            }
            defaults.set(try JSONEncoder().encode(layout), forKey: "ClipNote.widgetLayout.v4")
        }
    }

    private func recoverInterruptedRollback() {
        let url = directory.appendingPathComponent("rollback-journal.json")
        guard let data = try? Data(contentsOf: url),
              let journal = try? JSONDecoder().decode(WorkshopRollbackJournal.self, from: data),
              WorkshopManifest.validID(journal.widgetId) else { return }
        do { try restoreSnapshot(journal.snapshot, id: journal.widgetId); try FileManager.default.removeItem(at: url) }
        catch { message = "上次版本回退尚未完成，请检查存储空间后重启灵剪。" }
    }

    private func officialGet(_ path: String, queryItems: [URLQueryItem] = [], limit: Int) async throws -> Data {
        var components = URLComponents(url: apiURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !queryItems.isEmpty { components.queryItems = queryItems }
        return try await WorkshopHTTP.get(components.url!, hosts: ["api.cliperx.com"], limit: limit, localOrigin: localOrigin)
    }

    func refreshRevocations() async throws {
        struct Response: Decodable { let revocations: [WorkshopRevocation] }
        let data = try await officialGet("revocations", limit: 1048576)
        let result = try JSONDecoder().decode(Response.self, from: data)
        guard result.revocations.count <= 5000, result.revocations.allSatisfy({ WorkshopManifest.validID($0.widgetId) && Self.validVersion($0.version) }) else {
            throw WorkshopError.invalid("组件撤销记录无效。")
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(result.revocations).write(to: directory.appendingPathComponent("revocations.json"), options: .atomic)
        revocations = result.revocations
        applyRevocations()
    }

    private func applyRevocations() {
        let affected = installed.filter { revocationReason($0.id) != nil }.map(\.id)
        guard !affected.isEmpty else { return }
        disabled.formUnion(affected)
        for id in affected { stopApplications(for: id) }
        defaults.set(Array(disabled).sorted(), forKey: "ClipNote.disabledCommunityWidgets.v1")
        revision += 1
    }

    private func ensureNotRevoked(_ manifest: WorkshopManifest) throws {
        if let item = revocations.first(where: { $0.widgetId == manifest.id && $0.version == manifest.version }) {
            throw WorkshopError.invalid("该组件版本已撤销 · \(item.reason)")
        }
    }

    private func acceptCatalog(_ data: Data) throws {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any], object["schemaVersion"] as? Int == 1,
              let entries = object["widgets"] as? [[String: Any]], entries.count <= 500 else { throw WorkshopError.invalid("工坊目录格式无效。") }
        var available: [WorkshopCatalogEntry] = [], unavailable: [WorkshopUnavailableComponent] = [], ids = Set<String>()
        for (index, value) in entries.enumerated() {
            let manifest = value["manifest"] as? [String: Any] ?? [:]
            let id = manifest["id"] as? String ?? "invalid-\(index)"
            guard ids.insert(id).inserted else { throw WorkshopError.invalid("工坊目录存在重复组件。") }
            do {
                let entry = try JSONDecoder().decode(WorkshopCatalogEntry.self, from: JSONSerialization.data(withJSONObject: value))
                try entry.validate(allowedPackageOrigin: localOrigin)
                if let issue = compatibilityIssue(entry) { throw WorkshopError.invalid(issue) }
                try ensureNotRevoked(entry.manifest)
                available.append(entry)
            } catch {
                unavailable.append(.init(id: String(id.prefix(100)), name: String((manifest["name"] as? String ?? id).prefix(60)), reason: String(error.localizedDescription.prefix(240))))
            }
        }
        catalog = available; unavailableComponents = unavailable
    }

    private func resolveEntry(id: String, version: String?) async throws -> WorkshopCatalogEntry {
        struct Detail: Decodable { let widget: WorkshopCatalogEntry; let versions: [Version]? }
        struct Version: Decodable { let version: String; let revokedAt: String?; let entry: WorkshopCatalogEntry }
        let data = try await officialGet("widgets/\(id)", limit: 1048576)
        let detail = try JSONDecoder().decode(Detail.self, from: data)
        let entry: WorkshopCatalogEntry
        if let version, version != detail.widget.manifest.version {
            guard let item = detail.versions?.first(where: { $0.version == version }), item.revokedAt == nil else { throw WorkshopError.invalid("该组件版本不存在或已撤销。") }
            entry = item.entry
        } else { entry = detail.widget }
        guard entry.id == id else { throw WorkshopError.invalid("工坊返回了其他组件。") }
        try entry.validate(allowedPackageOrigin: localOrigin)
        try ensureNotRevoked(entry.manifest)
        return entry
    }

    private func compatibilityIssue(_ entry: WorkshopCatalogEntry) -> String? {
        if let required = entry.metadata?.minAppVersion,
           required.compare(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0", options: .numeric) == .orderedDescending {
            return "需要灵剪 \(required) 或更新版本。"
        }
        return nil
    }

    private static func validVersion(_ value: String) -> Bool {
        value.range(of: #"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$"#, options: .regularExpression) != nil
    }

    private func packageURL(_ id: String) -> URL { directory.appendingPathComponent("packages/\(id).cliperxwidget") }
    private func stateURL(_ id: String) -> URL { directory.appendingPathComponent("state/\(id).json") }
    private func backupURL(_ id: String) -> URL { directory.appendingPathComponent("backups/\(id).json") }
    private static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
}

// MARK: - Package-owned interactive surfaces (API 7)
extension WidgetWorkshopStore {
    func surfaceSession(for instance: WidgetInstance) -> WorkshopSurfaceSession {
        if let session = surfaceSessions[instance.id] { return session }
        let session = WorkshopSurfaceSession(instance: instance, store: self)
        surfaceSessions[instance.id] = session
        return session
    }

    func applicationSession(for instance: WidgetInstance) -> WorkshopApplicationSession {
        let digest = (try? invocationIdentity(instance).packageDigest) ?? ""
        if let session = applicationSessions[instance.id], session.digest == digest, !session.isDisposed { return session }
        if applicationSessions[instance.id] != nil { stopApplication(instance.id) }
        let session = WorkshopApplicationSession(instance: instance, store: self, directory: directory.appendingPathComponent("applications", isDirectory: true))
        applicationSessions[instance.id] = session
        return session
    }
    func applicationStateDidChange(instance: WidgetInstance, digest: String) {
        guard let current = IslandWidgetPreferences.shared.configuration.widgets.first(where: { $0.id == instance.id }),
              current.kind.pluginID == instance.kind.pluginID, !disabled.contains(instance.kind.pluginID),
              platform.applicationEnabled(for: current), manifest(instance.kind.pluginID)?.application?.capabilities.contains("state") == true,
              let identity = try? invocationIdentity(current), identity.packageDigest == digest else { return }
        applicationRefreshPending.insert(instance.id)
        guard applicationRefreshTasks[instance.id] == nil else { return }
        let token = UUID()
        let task = Task { @MainActor [weak self] in
            defer {
                if self?.applicationRefreshTasks[instance.id]?.0 == token { self?.applicationRefreshTasks[instance.id] = nil }
            }
            await Task.yield()
            while let self, !Task.isCancelled, self.applicationRefreshPending.remove(instance.id) != nil {
                guard let current = IslandWidgetPreferences.shared.configuration.widgets.first(where: { $0.id == instance.id }),
                      current.kind.pluginID == instance.kind.pluginID, !self.disabled.contains(instance.kind.pluginID),
                      self.platform.applicationEnabled(for: current),
                      let identity = try? self.invocationIdentity(current), identity.packageDigest == digest else { return }
                _ = await self.serializedEvaluation(instance: current, event: nil,
                    invocation: .init(identity: identity, source: .applicationRefresh))
            }
        }
        applicationRefreshTasks[instance.id] = (token, task)
    }
    private func cancelApplicationRefresh(_ id: UUID) {
        applicationRefreshPending.remove(id)
        applicationRefreshTasks.removeValue(forKey: id)?.1.cancel()
    }
    func applicationConfigurationChanged() { revision &+= 1 }
    func cancelApplicationCallbacks(_ id: UUID) {
        applicationCallbackTasks.removeValue(forKey: id)?.values.forEach { $0.cancel() }
    }
    func stopApplication(_ id: UUID) {
        applicationBackground.invalidate(id)
        cancelApplicationRefresh(id); cancelApplicationCallbacks(id)
        applicationSessions.removeValue(forKey: id)?.stop()
    }
    private func stopApplications(for packageID: String) {
        applicationBackground.invalidatePackage(packageID)
        let ids = applicationSessions.values.filter { $0.instance.kind.pluginID == packageID }.map { $0.instance.id }
        for id in ids { stopApplication(id) }
    }
    func stopAllApplications() {
        applicationBackground.stop()
        for id in Array(applicationRefreshTasks.keys) { cancelApplicationRefresh(id) }
        let sessions = Array(applicationSessions.values); applicationSessions.removeAll()
        sessions.forEach { $0.stop() }
    }
    func deliverApplicationResult(instance: WidgetInstance, response: WorkshopJSON, digest: String) {
        deliverApplicationCallback(instance: instance, id: "applicationResult", value: response, digest: digest)
    }
    func deliverApplicationEvent(instance: WidgetInstance, type: String, data: WorkshopJSON, digest: String) {
        deliverApplicationCallback(instance: instance, id: "applicationEvent", value: .object(["type": .string(type), "data": data]), digest: digest)
    }
    private func deliverApplicationCallback(instance: WidgetInstance, id: String, value: WorkshopJSON, digest: String) {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.withoutEscapingSlashes]
        guard let session = applicationSessions[instance.id], session.isActive,
              let encoded = try? encoder.encode(value), encoded.count <= 1_048_576 else { return }
        guard (applicationCallbackTasks[instance.id]?.count ?? 0) < 64 else {
            session.rendererFailed("应用回调积压超过64条，已暂停。请简化事件处理后恢复。")
            return
        }
        let generation = session.callbackGeneration, taskID = UUID()
        let task = Task { @MainActor [weak self, weak session] in
            guard let self else { return }
            defer { self.applicationCallbackTasks[instance.id]?[taskID] = nil }
            guard !Task.isCancelled, let session, session.isActive, session.callbackGeneration == generation,
                  self.applicationSessions[instance.id] === session, self.platform.applicationEnabled(for: instance),
                  let identity = try? self.invocationIdentity(instance), identity.packageDigest == digest else { return }
            _ = await self.serializedEvaluation(instance: instance, event: .init(id: id, value: String(decoding: encoded, as: UTF8.self), source: "application", origin: "application"), invocation: .init(identity: identity, source: .application))
        }
        applicationCallbackTasks[instance.id, default: [:]][taskID] = task
    }

    func rememberSurfaceInput(_ event: WorkshopSurfaceEvent, instance: WidgetInstance) {
        surfaceInputs[instance.id, default: [:]][event.journalKey] = event
        let count = surfaceInputs[instance.id]?.count ?? 0
        if runtime(instance.id).pendingInputs != count { runtime(instance.id).pendingInputs = count }
    }

    func pendingSurfaceInputs(_ id: UUID) -> [WorkshopSurfaceEvent] {
        Array((surfaceInputs[id] ?? [:]).values).sorted { ($0.source ?? $0.id) < ($1.source ?? $1.id) }
    }

    /// Serialize writes from controls, file callbacks and rapid navigation.
    func sendSurfaceEvent(_ event: WorkshopSurfaceEvent, instance: WidgetInstance,
                          invocation: WorkshopInvocationContext? = nil,
                          platformEffectHandler: (@MainActor ([WorkshopEffect]) async throws -> Data)? = nil,
                          deliveryKey: String? = nil) async -> Bool {
        guard WorkshopManifest.validKey(event.id), event.value.utf8.count <= 2_097_152,
              manifest(instance.kind.pluginID)?.apiVersion ?? 0 >= 7 else { return false }
        return await serializedEvaluation(instance: instance, event: event, invocation: invocation,
                                          platformEffectHandler: platformEffectHandler, deliveryKey: deliveryKey)
    }

    private func serializedEvaluation(instance: WidgetInstance, event: WorkshopSurfaceEvent?, invocation: WorkshopInvocationContext?,
                                      platformEffectHandler: (@MainActor ([WorkshopEffect]) async throws -> Data)? = nil,
                                      deliveryKey: String? = nil) async -> Bool {
        let previous = surfaceTails[instance.id]?.1
        let token = UUID()
        let task = Task { @MainActor [weak self] () -> Bool in
            _ = await previous?.value
            guard let self, !Task.isCancelled else { return false }
            let runtime = self.runtime(instance.id)
            while runtime.busy {
                do { try await Task.sleep(for: .milliseconds(20)) } catch { return false }
            }
            let accepted = await self.evaluateInstance(instance, event: event, invocation: invocation, platformEffectHandler: platformEffectHandler, deliveryKey: deliveryKey)
            if accepted, let event, event.origin == "input" || event.origin == "file" || event.origin == "model" {
                let key = event.journalKey
                if self.surfaceInputs[instance.id]?[key]?.value == event.value { self.surfaceInputs[instance.id]?[key] = nil }
                runtime.pendingInputs = self.surfaceInputs[instance.id]?.count ?? 0
                self.persistSurfaceJournal(instance.id)
            }
            return accepted
        }
        surfaceTails[instance.id] = (token, task)
        let accepted = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        if surfaceTails[instance.id]?.0 == token { surfaceTails[instance.id] = nil }
        if invocation == nil, event?.origin != "model" { await recoverModelResponses(instance) }
        return accepted
    }

    /// Prepare the target container on the existing per-instance serial event channel.
    func prepareSurface(instance: WidgetInstance, container: String, event: String? = nil, requestToken: UUID? = nil) async -> Bool {
        guard let manifest = manifest(instance.kind.pluginID), manifest.presentation?.workspace == "app",
              ["popover", "workspace"].contains(container), container != "popover" || manifest.presentation?.popover == true else { return false }
        await surfaceSession(for: instance).flush()
        guard runtime(instance.id).pendingInputs == 0 else {
            return false
        }
        let previous = surfaceTails[instance.id]?.1, token = UUID()
        let task = Task { @MainActor [weak self] () -> Bool in
            _ = await previous?.value
            guard let self, !Task.isCancelled else { return false }
            while self.runtime(instance.id).busy {
                do { try await Task.sleep(for: .milliseconds(20)) } catch { return false }
            }
            let input = event.map { WorkshopSurfaceEvent(id: $0, value: "", source: "island", origin: "navigation") }
            let accepted = await self.evaluateInstance(instance, event: input, container: container, presentationToken: requestToken)
            if accepted, container == "workspace" {
                WorkshopSurfacePresentation.shared.route(instance, container: container)
                WorkshopToolWorkspace.shared.open(instance, rendererID: "app")
                ClipboardMonitor.shared.transition(to: .expanded)
            }
            return accepted
        }
        surfaceTails[instance.id] = (token, task)
        let accepted = await task.value
        if surfaceTails[instance.id]?.0 == token { surfaceTails[instance.id] = nil }
        await recoverModelResponses(instance)
        return accepted
    }

    func performIslandAction(instance: WidgetInstance, activity: WorkshopIslandActivity, action: WorkshopIslandActivity.Action) async {
        await surfaceSession(for: instance).flush()
        guard runtime(instance.id).pendingInputs == 0,
              let current = runtime(instance.id).snapshot?.activity,
              current.id == activity.id, current.runId == activity.runId, current.state == activity.state,
              (current.actions ?? []).contains(action) else { return }
        _ = await sendSurfaceEvent(.init(id: action.id, value: activity.runId, source: "island", origin: "action",
                                        island: .init(id: activity.id, runId: activity.runId, state: activity.state, action: action.id)), instance: instance)
    }

    private func surfaceJournalURL(_ id: UUID) -> URL {
        directory.appendingPathComponent("pending-inputs/\(id.uuidString).json")
    }

    private func persistSurfaceJournal(_ id: UUID) {
        do { try writeSurfaceJournal(id) }
        catch { runtime(id).error = "未能保存待处理输入：\(error.localizedDescription)" }
    }

    private func writeSurfaceJournal(_ id: UUID) throws {
        let inputs = pendingSurfaceInputs(id)
        let file = surfaceJournalURL(id)
        if inputs.isEmpty { if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }; return }
        let data = try JSONEncoder().encode(inputs)
        guard data.count <= 2_097_152 else { throw WorkshopError.invalid("待保存内容超过组件输入上限。") }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
    }

    func persistSurfaceDrafts() throws {
        for id in surfaceInputs.keys { try writeSurfaceJournal(id) }
    }

    private func performModelRequest(_ effect: WorkshopEffect, instance: WidgetInstance) throws {
        let request = try WorkshopModelRequest.decode(effect.value)
        if let manifest = manifest(instance.kind.pluginID), manifest.apiVersion >= 17, manifest.platform != nil,
           !platform.modelSources(for: instance).contains(where: { $0.id == request.sourceID }) { throw WorkshopPlatformError.unauthorized }
        let generator: WorkshopModelRequestCoordinator.Generator
        if let manifest = manifest(instance.kind.pluginID), manifest.apiVersion >= 17, manifest.platform != nil {
            generator = try platform.modelGenerator(for: request, instance: instance)
        } else { generator = WorkshopModelBridge.generator(for: request) }
        do { try modelRequests.submit(request, instance: instance.id, generate: generator, deliver: modelDelivery(instance)) }
        catch {
            let callback = try WorkshopModelResponse(request: request, failure: .failed).event(request.event)
            rememberSurfaceInput(callback, instance: instance)
            persistSurfaceJournal(instance.id)
            runtime(instance.id).error = "未能保存模型请求，本次未发送；原记录和已有小结保持不变。"
            Task { [weak self] in _ = await self?.modelDelivery(instance)(callback) }
        }
    }

    private func modelDelivery(_ instance: WidgetInstance) -> WorkshopModelRequestCoordinator.Delivery {
        { [weak self] event in
            guard let self, let manifest = self.manifest(instance.kind.pluginID), manifest.apiVersion >= 15,
                  manifest.permissions.modelGeneration, !self.disabled.contains(instance.kind.pluginID),
                  IslandWidgetPreferences.shared.configuration.widgets.contains(where: { $0.id == instance.id && $0.kind.pluginID == instance.kind.pluginID }) else { return false }
            self.rememberSurfaceInput(event, instance: instance)
            self.persistSurfaceJournal(instance.id)
            return await self.sendSurfaceEvent(event, instance: instance)
        }
    }

    private func recoverModelResponses(_ instance: WidgetInstance) async {
        guard let manifest = manifest(instance.kind.pluginID), manifest.apiVersion >= 15,
              manifest.permissions.modelGeneration, !disabled.contains(instance.kind.pluginID),
              runtime(instance.id).snapshot != nil else { return }
        await modelRequests.recover(instance: instance.id, deliver: modelDelivery(instance))
    }

    private func performImageImport(_ effect: WorkshopEffect, instance: WidgetInstance) throws {
        let request = try WorkshopImageRequest.decode(effect.value)
        let runtime = runtime(instance.id)
        guard !runtime.importingImage else { return }
        runtime.importingImage = true
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.jpeg, .png]
        panel.message = "选择一张 JPG 或 PNG 照片，原始文件不会被修改。"
        panel.begin { [weak self] response in
            guard let self else { return }
            guard response == .OK, let url = panel.url else { runtime.importingImage = false; return }
            Task { @MainActor [weak self] in
                guard let self else { runtime.importingImage = false; return }
                defer { runtime.importingImage = false }
                do {
                    let imported = try await self.images.importPhoto(url, instance: instance.id)
                    guard self.manifest(instance.kind.pluginID)?.permissions.imageImport == true,
                          !self.disabled.contains(instance.kind.pluginID) else { return }
                    var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(imported)) as! [String: Any]
                    if let context = request.context { object["context"] = context }
                    let value = String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
                    let event = WorkshopSurfaceEvent(id: request.event, value: value, source: "image." + imported.ref, origin: "file")
                    self.rememberSurfaceInput(event, instance: instance)
                    self.persistSurfaceJournal(instance.id)
                    _ = await self.sendSurfaceEvent(event, instance: instance)
                } catch { runtime.error = "照片导入失败：" + String(error.localizedDescription.prefix(200)) }
            }
        }
    }

    private func performSurfaceFile(_ effect: WorkshopEffect, instance: WidgetInstance) throws {
        let request = try WorkshopFileRequest.decode(effect.value, writing: effect.type == "file.save")
        if effect.type == "file.save" {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = request.name ?? "export.txt"
            panel.canCreateDirectories = true
            panel.begin { [weak self] response in
                guard response == .OK, let url = panel.url, let content = request.content else { return }
                do { try Data(content.utf8).write(to: url, options: .atomic) }
                catch { self?.runtime(instance.id).error = "导出失败：\(error.localizedDescription)" }
            }
        } else {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = false
            panel.allowedContentTypes = (request.types ?? []).compactMap { UTType(filenameExtension: $0) }
            panel.begin { [weak self] response in
                guard response == .OK, let url = panel.url, let event = request.event else { return }
                Task { @MainActor [weak self] in
                    do {
                        let text = try await Task.detached(priority: .utility) {
                            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                            guard size <= 1_048_576 else { throw WorkshopError.invalid("导入文件不能超过 1 MB。") }
                            let data = try Data(contentsOf: url, options: .mappedIfSafe)
                            guard data.count <= 1_048_576, let text = String(data: data, encoding: .utf8) else { throw WorkshopError.invalid("请选择 UTF-8 文字文件。") }
                            return text
                        }.value
                        _ = await self?.sendSurfaceEvent(.init(id: event, value: text, source: "file", origin: "file"), instance: instance)
                    } catch { self?.runtime(instance.id).error = "导入失败：\(error.localizedDescription)" }
                }
            }
        }
    }
}

// MARK: - Host-owned API 17 operation channel
extension WidgetWorkshopStore {
    func cancelInstanceModelRequests(_ id: UUID) { modelRequests.cancel(instance: id) }

    func invocationIdentity(_ instance: WidgetInstance) throws -> WorkshopInvocationIdentity {
        guard let package = packages[instance.kind.pluginID] else { throw WorkshopPlatformError.unauthorized }
        let digest: String
        if let cached = invocationDigests[package.manifest.id], cached.package == package { digest = cached.digest }
        else {
            let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
            digest = Self.digest(try encoder.encode(package))
            invocationDigests[package.manifest.id] = (package, digest)
        }
        return .init(packageID: package.manifest.id, packageVersion: package.manifest.version,
                     packageDigest: digest, instanceID: instance.id)
    }

    func sendPlatformEvent(_ event: WorkshopSurfaceEvent, instance: WidgetInstance,
                           context: WorkshopInvocationContext, deliveryKey: String? = nil,
                           effectHandler: (@MainActor ([WorkshopEffect]) async throws -> Data)? = nil) async -> Bool {
        guard let current = IslandWidgetPreferences.shared.configuration.widgets.first(where: { $0.id == instance.id }),
              current.kind.pluginID == instance.kind.pluginID,
              let expected = try? invocationIdentity(current), expected == context.identity else { return false }
        return await sendSurfaceEvent(event, instance: current, invocation: context, platformEffectHandler: effectHandler, deliveryKey: deliveryKey)
    }

    func performPlatformOperation(_ request: WorkshopJobRequest, instance: WidgetInstance,
                                  context: WorkshopInvocationContext,
                                  effectHandler: @escaping @MainActor ([WorkshopEffect]) async throws -> Data) async throws -> Data {
        guard let operation = manifest(instance.kind.pluginID)?.platform?.operations.first(where: { $0.id == request.operationID }) else {
            throw WorkshopPlatformError.unauthorized
        }
        var value: [String: Any] = ["requestID": request.requestID, "input": try JSONSerialization.jsonObject(with: request.input)]
        if let periodID = request.periodID { value["periodID"] = periodID }
        if let scheduleID = request.scheduleID { value["scheduleID"] = scheduleID }
        let bytes = try JSONSerialization.data(withJSONObject: value)
        let event = WorkshopSurfaceEvent(id: operation.eventID, value: String(decoding: bytes, as: UTF8.self),
            source: "operation." + operation.id, origin: request.origin == .user ? "action" : request.origin.rawValue,
            operationID: operation.id)
        var result = Data("{}".utf8)
        var executionError: Error?
        let accepted = await sendPlatformEvent(event, instance: instance, context: context) { effects in
            do {
                result = try await effectHandler(effects)
                return result
            } catch {
                // The ordinary surface channel reports errors as Bool, but a
                // job must retain structured failure output (e.g. CLI stderr).
                executionError = error
                throw error
            }
        }
        if let executionError { throw executionError }
        try Task.checkCancellation()
        guard accepted else { throw WorkshopPlatformError.invalid(runtime(instance.id).error ?? "组件操作未完成。") }
        return result
    }

    func deliverPlatformJob(_ receipt: WorkshopJobReceipt) async -> Bool {
        guard receipt.status.isTerminal,
              let instance = IslandWidgetPreferences.shared.configuration.widgets.first(where: { $0.id == receipt.instanceID }),
              instance.kind.pluginID == receipt.widgetID, !disabled.contains(receipt.widgetID),
              let identity = try? invocationIdentity(instance), identity.packageDigest == receipt.packageDigest,
              identity.packageVersion == receipt.packageVersion,
              let operation = manifest(receipt.widgetID)?.platform?.operations.first(where: { $0.id == receipt.operationID }) else { return false }
        var value: [String: Any] = ["requestID": receipt.requestID, "operationID": receipt.operationID,
            "status": receipt.status.rawValue]
        if let data = receipt.result, let result = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) { value["result"] = result }
        if let error = receipt.error { value["error"] = error }
        if let periodID = receipt.periodID { value["periodID"] = periodID }
        guard let data = try? JSONSerialization.data(withJSONObject: value) else { return false }
        let event = WorkshopSurfaceEvent(id: operation.eventID, value: String(decoding: data, as: UTF8.self),
            source: "job." + receipt.requestID, origin: "job", operationID: operation.id)
        return await sendPlatformEvent(event, instance: instance,
            context: .init(identity: identity, source: .job, operationID: operation.id),
            deliveryKey: WorkshopPlatformRuntime.jobDeliveryKey(receipt))
    }
}

extension WidgetWorkshopStore {
    func startApplicationBackground() {
        WorkshopNotifications.shared.onApplicationOpen = { [weak self] token in self?.openApplicationNotification(token) }
        applicationBackground.start()
        if let error = applicationBackground.error { message = error }
    }
    func reconcileApplicationBackground() { applicationBackground.reconcile() }
    func applicationBackgroundIsPaused(_ id: UUID) -> Bool {
        guard let instance = IslandWidgetPreferences.shared.configuration.widgets.first(where: { $0.id == id }),
              manifest(instance.kind.pluginID)?.application?.capabilities.contains("background") == true else { return false }
        return applicationBackground.isPaused(id)
    }
    func setApplicationBackgroundPaused(_ value: Bool, instance: WidgetInstance) {
        do { try applicationBackground.setPaused(instance.id, value) }
        catch { message = "后台观察已暂停或未能恢复：" + String(error.localizedDescription.prefix(240)) }
    }
    private func applicationBackgroundAuthorized(_ identity: WorkshopInvocationIdentity, url: URL? = nil) -> Bool {
        guard let current = IslandWidgetPreferences.shared.configuration.widgets.first(where: { $0.id == identity.instanceID }),
              current.kind.pluginID == identity.packageID, !disabled.contains(identity.packageID),
              let actual = try? invocationIdentity(current), actual == identity, platform.applicationEnabled(for: current),
              let manifest = manifest(identity.packageID), manifest.apiVersion >= 18,
              manifest.application?.capabilities.contains("background") == true,
              manifest.application?.capabilities.contains("network") == true else { return false }
        if let url { return WorkshopHTTP.isAllowed(url, hosts: Set(manifest.permissions.network), localOrigin: nil) }
        return true
    }
    func configureApplicationBackground(instance: WidgetInstance, params: [String: WorkshopJSON]) throws -> WorkshopJSON {
        let identity = try invocationIdentity(instance)
        guard applicationBackgroundAuthorized(identity) else { throw WorkshopPlatformError.unauthorized }
        return try applicationBackground.configure(identity: identity, params: params)
    }
    func removeApplicationBackground(instance: WidgetInstance, id: String) throws -> WorkshopJSON {
        let identity = try invocationIdentity(instance)
        guard applicationBackgroundAuthorized(identity) else { throw WorkshopPlatformError.unauthorized }
        return try applicationBackground.remove(identity: identity, id: id)
    }
    func applicationBackgroundStatus(instance: WidgetInstance, id: String?) throws -> WorkshopJSON {
        let identity = try invocationIdentity(instance)
        guard applicationBackgroundAuthorized(identity) else { throw WorkshopPlatformError.unauthorized }
        return try applicationBackground.status(identity: identity, id: id)
    }
    func applicationNotificationStatus(instance: WidgetInstance, authorize: Bool) async -> WorkshopJSON {
        if authorize { await WorkshopNotifications.shared.authorize() }
        let status = await WorkshopNotifications.shared.context()
        if authorize, status["authorization"] as? String == "authorized" { applicationBackground.retryPending(instance.id) }
        return .object(["authorization": .string(status["authorization"] as? String ?? "notDetermined")])
    }
    private func deliverApplicationBackground(_ update: WorkshopApplicationBackground.Update) async throws {
        guard applicationBackground.isCurrent(update),
              let instance = IslandWidgetPreferences.shared.configuration.widgets.first(where: { $0.id == update.binding.identity.instanceID }),
              applicationBackgroundAuthorized(update.binding.identity) else { throw CancellationError() }
        applicationSessions[instance.id]?.receiveBackgroundUpdate(update.value)
        let value = try WorkshopApplicationValues.encode(update.value, limit: 1024)
        let invocation = WorkshopInvocationContext(identity: update.binding.identity, source: .applicationBackground,
            resources: [.init(kind: "applicationBackground", id: update.deliveryID.uuidString, instanceID: instance.id)])
        let accepted = await serializedEvaluation(instance: instance,
            event: .init(id: "background.updated", value: String(decoding: value, as: UTF8.self), source: update.binding.id, origin: "applicationBackground"),
            invocation: invocation, deliveryKey: update.deliveryKey)
        try Task.checkCancellation()
        guard accepted else { throw WorkshopPlatformError.invalid(runtime(instance.id).applicationBackgroundError ?? runtime(instance.id).error ?? "后台组件回调未完成，已保留上次成功结果。") }
    }
    private func openApplicationNotification(_ token: UUID) {
        guard let identity = applicationBackground.notificationIdentity(token),
              let instance = IslandWidgetPreferences.shared.configuration.widgets.first(where: { $0.id == identity.instanceID }),
              instance.kind.pluginID == identity.packageID, !disabled.contains(identity.packageID),
              let current = try? invocationIdentity(instance), current == identity, platform.applicationEnabled(for: instance),
              let manifest = manifest(identity.packageID), manifest.permissions.notifications,
              manifest.application?.capabilities.contains("notifications") == true else { return }
        applicationSession(for: instance).prepareNotificationRoute()
        if manifest.presentation?.popover == true { WorkshopSurfacePresentation.shared.ensureOpen(instance) }
        else { WorkshopToolWorkspace.shared.open(instance, rendererID: "app") }
    }

    func refreshFromIngress(instance: WidgetInstance, deliveryKey: String) async -> Bool {
        guard let current = IslandWidgetPreferences.shared.configuration.widgets.first(where: { $0.id == instance.id }),
              current.kind.pluginID == instance.kind.pluginID, !disabled.contains(instance.kind.pluginID),
              let identity = try? invocationIdentity(instance) else { return false }
        return await serializedEvaluation(instance: current, event: nil,
            invocation: .init(identity: identity, source: .ingressRefresh), deliveryKey: deliveryKey)
    }
}
