import AppKit
import Combine
import CryptoKit
import Foundation

extension Notification.Name {
    static let workshopFilesChanged = Notification.Name("CliperX.workshopFilesChanged")
}

struct WorkshopFileAccessRequest: Codable {
    struct Plan: Codable, Sendable { let id: String; let mode: String; var sourceID: String? = nil }
    var engine: String? = nil
    var method: String? = nil
    var arguments: String? = nil
    var label: String? = nil
    var suggestedPath: String? = nil
    var rootID: String? = nil
    var roots: [String]? = nil
    var photos: Bool? = nil
    var scanAfter: Bool? = nil
    var fingerprints: Bool? = nil
    var query: String? = nil
    var kind: String? = nil
    var prefix: String? = nil
    var minimumBytes: Int64? = nil
    var offset: Int? = nil
    var limit: Int? = nil
    var ids: [String]? = nil
    var mode: String? = nil
    var sourceID: String? = nil
    var operationID: String? = nil
    var pid: Int32? = nil
    var identity: String? = nil
    var parent: String? = nil
    var depth: Int? = nil
    var plan: [Plan]? = nil
    var allowModifiedRepository: Bool? = nil
    var notify: Bool? = nil
    var sort: String? = nil
    var modifiedBefore: String? = nil
    static func decode(_ value: String) throws -> Self {
        guard let data = value.data(using: .utf8), data.count <= 131072 else { throw WorkshopFileError.denied("文件请求过大。") }
        let request = try JSONDecoder().decode(Self.self, from: data)
        guard (request.label?.count ?? 0) <= 60, (request.suggestedPath?.count ?? 0) <= 1000,
              (request.query?.count ?? 0) <= 300, (request.prefix?.count ?? 0) <= 2000,
              (request.ids?.count ?? 0) <= 1000, (request.plan?.count ?? 0) <= 1000, (request.parent?.count ?? 0) <= 2000,
              (request.roots?.count ?? 0) <= 16 else {
            throw WorkshopFileError.denied("文件请求超出限制。")
        }
        return request
    }
}

struct WorkshopFileJob: Codable, Sendable {
    let id: String
    let type: String
    var status: String
    var count: Int = 0
    var total: Int = 0
    var progress: Double = 0
    var message: String = ""
    var partial = false
    var errors: [String] = []
    var operationIDs: [String] = []
}

private struct WorkshopFileDocument: Codable {
    var roots: [WorkshopFileRoot] = []
    var entries: [WorkshopFileEntry] = []
    var operations: [WorkshopFileOperation] = []
    var job: WorkshopFileJob? = nil
    var scannedAt: String? = nil
    var completeRootIDs: [String]? = nil
}

/// A reusable, instance-scoped file gateway. No component IDs or cleanup rules live here.
@MainActor final class WorkshopFilesService {
    static let shared = WorkshopFilesService()
    private let policy = WorkshopFilePolicy()
    private let directory: URL
    private var documents: [UUID: WorkshopFileDocument] = [:]
    private var cancellations: [UUID: WorkshopFileCancellation] = [:]
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var queries: [UUID: WorkshopFileAccessRequest] = [:]
    private var errors: [UUID: String] = [:]
    private var retained = Set<UUID>()
    private var processRows: [[String: Any]] = []
    private var lastSignals: [UUID: Date] = [:]
    private var inspections: [UUID: [String: Any]] = [:]

    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("com.clipnote.app/WidgetWorkshop/file-access", isDirectory: true)
    }
    private func document(_ instance: UUID) -> WorkshopFileDocument {
        if let value = documents[instance] { return value }
        var value = (try? Data(contentsOf: url(instance))).flatMap { try? JSONDecoder().decode(WorkshopFileDocument.self, from: $0) } ?? .init()
        if value.job?.status == "running" { value.job?.status = "cancelled"; value.job?.partial = true; value.job?.message = "上次任务中断，可重新扫描；已有结果保留。" }
        // Pending durable intents must remain visible after a crash instead of disappearing.
        let journals = (try? FileManager.default.contentsOfDirectory(at: journalDirectory(instance), includingPropertiesForKeys: nil)) ?? []
        for file in journals where file.pathExtension == "json" {
            if let data = try? Data(contentsOf: file), var operation = try? JSONDecoder().decode(WorkshopFileOperation.self, from: data),
               !value.operations.contains(where: { $0.id == operation.id }) {
                if operation.status == "pending" { operation.message = "上次操作中断，请先在 Finder 核对；不会自动重做。" }
                value.operations.append(operation)
            }
        }
        documents[instance] = value; return value
    }
    private func url(_ instance: UUID) -> URL { directory.appendingPathComponent(instance.uuidString + ".json") }
    private func journalDirectory(_ instance: UUID) -> URL { directory.appendingPathComponent(instance.uuidString + "-operations", isDirectory: true) }
    private func save(_ instance: UUID, _ document: WorkshopFileDocument) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(document).write(to: url(instance), options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url(instance).path)
        documents[instance] = document
    }
    private func changed(_ instance: UUID, force: Bool = false) {
        if !force, Date().timeIntervalSince(lastSignals[instance] ?? .distantPast) < 0.35 { return }
        lastSignals[instance] = .now
        NotificationCenter.default.post(name: .workshopFilesChanged, object: instance)
    }
    func retainInstances(_ ids: Set<UUID>) {
        for id in retained.subtracting(ids) { cancellations[id]?.cancel(); tasks[id]?.cancel(); queries[id] = nil }
        WorkshopNativeEngines.shared.retainInstances(ids)
        retained = ids
    }
    func imageReferences(_ instance: UUID) -> Set<String> {
        Set((documents[instance]?.entries ?? []).compactMap(\.image)).union(WorkshopNativeEngines.shared.imageReferences(instance))
    }

    func context(_ instance: UUID, images: WorkshopImageLibrary) async -> [String: Any] {
        var document = document(instance)
        if queries[instance] == nil, let data = try? Data(contentsOf: directory.appendingPathComponent(instance.uuidString + "-query.json")) {
            queries[instance] = try? JSONDecoder().decode(WorkshopFileAccessRequest.self, from: data)
        }
        let request = queries[instance]
        var entries = document.entries.filter { entry in
            document.roots.contains(where: { $0.id == entry.rootID })
                && (request?.roots == nil || request!.roots!.contains(entry.rootID))
                && (request?.kind == nil || request!.kind == entry.kind || request!.kind == "photo" && entry.photoHash != nil)
                && (request?.prefix == nil || entry.path.hasPrefix(request!.prefix! + "/") || entry.path == request!.prefix!)
                && (request?.parent == nil || entry.parent == request!.parent!)
                && (request?.depth == nil || entry.relativePath.split(separator: "/").count == request!.depth!)
                && (request?.minimumBytes == nil || (entry.bytes ?? -1) >= request!.minimumBytes!)
                && (request?.query?.isEmpty != false || entry.path.localizedCaseInsensitiveContains(request!.query!))
                && (request?.modifiedBefore == nil || entry.modifiedAt < request!.modifiedBefore!)
        }.sorted {
            if request?.sort == "name" { return $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            if request?.sort == "oldest" { return $0.modifiedAt < $1.modifiedAt }
            if request?.sort == "newest" { return $0.modifiedAt > $1.modifiedAt }
            return ($0.bytes ?? -1) > ($1.bytes ?? -1)
        }
        let count = entries.count
        let offset = min(max(0, request?.offset ?? 0), count)
        entries = Array(entries.dropFirst(offset).prefix(min(200, max(1, request?.limit ?? 150))))
        if request?.kind == "photo" {
            let scoped = (try? scopedRoots(document.roots)) ?? []
            defer { for url in scoped { url.stopAccessingSecurityScopedResource() } }
            for index in entries.indices where entries[index].photoHash != nil {
                let entry = entries[index]
                guard let grant = document.roots.first(where: { $0.id == entry.rootID }),
                      (try? policy.validate(entry, root: grant)) != nil else { continue }
                if let image = try? await images.importFileThumbnail(entry.url, instance: instance, token: String(entry.id.dropFirst(2))) {
                    entries[index].image = image
                    // The image actor yields: merge into the latest document so job completion is never rolled back.
                    if let original = documents[instance]?.entries.firstIndex(where: { $0.id == entry.id }) { documents[instance]?.entries[original].image = image }
                }
            }
            document = documents[instance] ?? document
        }
        let rootValues: [[String: Any]] = document.roots.map { root in
            let children = document.entries.filter { $0.rootID == root.id && $0.parent == root.path }
            var value: [String: Any] = ["id": root.id, "path": root.path, "label": root.label, "count": children.count]
            if document.completeRootIDs?.contains(root.id) == true, !children.contains(where: { $0.bytes == nil }) {
                value["bytes"] = children.reduce(Int64(0)) { $0 + ($1.bytes ?? 0) }
            }
            return value
        }
        let encoder = JSONEncoder()
        func json<T: Encodable>(_ value: T) -> Any { (try? encoder.encode(value)).flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? [] }
        var result: [String: Any] = ["roots": rootValues, "entries": json(entries), "total": count, "offset": offset,
            "hasMore": count > offset + entries.count, "operations": json(Array(document.operations.suffix(200))),
            "error": errors[instance] ?? "", "scannedAt": document.scannedAt ?? "", "system": systemSnapshot()]
        result["engine"] = WorkshopNativeEngines.shared.context(instance)
        let rootPaths = Set(document.roots.map(\.path))
        let topEntries = document.entries.filter { rootPaths.contains($0.parent) }.sorted { ($0.bytes ?? -1) > ($1.bytes ?? -1) }
        result["topEntries"] = json(Array(topEntries.prefix(1000)))
        result["overviewPartial"] = topEntries.count > 1000 || topEntries.contains(where: { $0.bytes == nil }) || document.job?.partial == true
        if let job = document.job { result["job"] = json(job) }
        result["applications"] = document.entries.filter { $0.kind == "application" }.prefix(500).map {
            ["id": $0.id, "path": $0.path, "bundleID": $0.bundleID ?? "", "running": $0.running] as [String: Any]
        }
        if let inspection = inspections[instance] { result["inspection"] = inspection }
        if let request { result["query"] = ["kind": request.kind ?? "", "text": request.query ?? "", "offset": offset] }
        // Only processes whose working directory is within a grant are actionable.
        result["processes"] = processRows.map { original -> [String: Any] in
            var row = original
            let cwd = original["cwd"] as? String ?? ""
            let source = original["sourcePath"] as? String ?? ""
            row["actionable"] = !cwd.isEmpty && document.roots.contains { WorkshopFilePolicy.inside(URL(fileURLWithPath: cwd), $0.url) }
                && !source.isEmpty && document.roots.contains { WorkshopFilePolicy.inside(URL(fileURLWithPath: source), $0.url) }
                && (original["ppid"] as? Int == 1) && (original["pid"] as? Int != Int(getpid()))
            return row
        }
        return result
    }

    func perform(_ effect: WorkshopEffect, instance: WidgetInstance, images: WorkshopImageLibrary, notificationsAllowed: Bool = false) async throws {
        let request = try WorkshopFileAccessRequest.decode(effect.value)
        let id = instance.id
        var document = document(id)
        errors[id] = nil
        switch effect.type {
        case "files.authorize":
            let panel = NSOpenPanel()
            panel.title = "选择允许此组件扫描的目录"; panel.prompt = "允许扫描"
            panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.allowsMultipleSelection = true
            if let path = request.suggestedPath { panel.directoryURL = URL(fileURLWithPath: NSString(string: path).expandingTildeInPath) }
            let response: NSApplication.ModalResponse
            if let parent = NSApp.keyWindow {
                response = await withCheckedContinuation { continuation in
                    panel.beginSheetModal(for: parent) { continuation.resume(returning: $0) }
                }
            } else { response = await panel.begin() }
            guard response == .OK else { return }
            var selectedRootIDs: [String] = []
            for url in panel.urls {
                let clean = WorkshopFilePolicy.canonicalRoot(url)
                guard policy.permitsRoot(clean), (try? WorkshopFileIdentity.read(url).isLink) == false else {
                    errors[id] = "请选择用户目录内的普通文件夹，或 Applications；受保护目录和符号链接不能授权。"; continue
                }
                if let existing = document.roots.first(where: { $0.path == clean.path }) { selectedRootIDs.append(existing.id); continue }
                guard document.roots.count < 16 else { errors[id] = "最多保存 16 个扫描目录。"; break }
                let bookmark = try clean.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
                let rootID = UUID().uuidString
                document.roots.append(.init(id: rootID, path: clean.path, label: request.label ?? clean.lastPathComponent, bookmark: bookmark))
                selectedRootIDs.append(rootID)
            }
            try save(id, document)
            if request.scanAfter == true, !selectedRootIDs.isEmpty {
                var scanRequest = request; scanRequest.roots = selectedRootIDs
                try startScan(id, request: scanRequest, notify: notificationsAllowed && request.notify == true)
            }
        case "files.revoke":
            cancellations[id]?.cancel()
            document.roots.removeAll { $0.id == request.rootID }
            document.entries.removeAll { $0.rootID == request.rootID }
            try save(id, document)
        case "files.query":
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(request).write(to: directory.appendingPathComponent(id.uuidString + "-query.json"), options: .atomic)
            queries[id] = request
        case "files.cancel": cancellations[id]?.cancel()
        case "files.scan": try startScan(id, request: request, notify: notificationsAllowed && request.notify == true)
        case "files.apply":
            guard document.job?.status != "running" else { throw WorkshopFileError.denied("请先等待或停止当前任务。") }
            let plan = request.plan ?? (request.ids ?? []).map { .init(id: $0, mode: request.mode ?? "trash", sourceID: request.sourceID) }
            let selected = try selectedEntries(plan.map(\.id), document: document)
            guard plan.allSatisfy({ ["trash", "remove", "link"].contains($0.mode) }), !selected.isEmpty else { throw WorkshopFileError.denied("请选择有效的文件清单。") }
            let permanent = plan.filter { $0.mode == "remove" }.count
            let message = selected.prefix(12).map { entry in
                (plan.first(where: { $0.id == entry.id })?.mode == "remove" ? "[永久删除] " : "[可恢复] ") + entry.path
            }.joined(separator: "\n")
                + (selected.count > 12 ? "\n另有 \(selected.count - 12) 项（以工作区清单为准）" : "")
            guard await confirm(title: "确认处理这 \(selected.count) 项？",
                message: (permanent > 0 ? "其中 \(permanent) 项将永久删除，无法恢复。\n\n" : "移入废纸篓的项目不释放磁盘空间，可从记录恢复。\n\n") + message,
                action: "确认处理") else { return }
            try startOperations(id, selected: selected, plan: plan, allowModified: request.allowModifiedRepository == true, notify: notificationsAllowed && request.notify == true)
        case "files.restore":
            guard document.job?.status != "running" else { throw WorkshopFileError.denied("请先等待或停止当前任务，再恢复文件。") }
            guard let operation = document.operations.first(where: { $0.id == request.operationID }),
                  let root = document.roots.first(where: { $0.id == operation.rootID }) else { throw WorkshopFileError.denied("记录不存在，或原目录已撤回授权。") }
            guard await confirm(title: "恢复到原位置？", message: operation.path + "\n\n若原位置已有文件，恢复将停止，不会覆盖。", action: "恢复") else { return }
            let policy = self.policy
            let scoped = try scopedRoots([root]); defer { for url in scoped { url.stopAccessingSecurityScopedResource() } }
            let use = await Task.detached(priority: .utility) { Self.fileUse() }.value
            let restored = try await Task.detached(priority: .utility) { try WorkshopFileOperations.restore(operation, root: root, policy: policy, use: use) }.value
            if let index = document.operations.firstIndex(where: { $0.id == restored.id }) { document.operations[index] = restored }
            try JSONEncoder().encode(restored).write(to: journalDirectory(id).appendingPathComponent(restored.id + ".json"), options: .atomic)
            try save(id, document)
        case "files.inspect":
            guard let entry = document.entries.first(where: { $0.id == request.ids?.first }),
                  let root = document.roots.first(where: { $0.id == entry.rootID }) else { throw WorkshopFileError.denied("项目已失效，请重新扫描。") }
            let scoped = try scopedRoots([root]); defer { for url in scoped { url.stopAccessingSecurityScopedResource() } }
            try policy.validate(entry, root: root, allowLink: true)
            inspections[id] = await Task.detached(priority: .utility) {
                let use = Self.fileUse()
                var value: [String: Any] = ["id": entry.id, "usageKnown": use.readable, "inUse": use.openPaths.contains(where: { $0 == entry.path || $0.hasPrefix(entry.path + "/") })]
                if entry.repository == true {
                    let state = WorkshopFileOperations.repositoryStatus(entry.url)
                    value["repositoryKnown"] = state.known; value["repositoryDirty"] = state.dirty; value["repositoryStatus"] = state.text
                }
                let textURL = entry.kind == "directory" ? entry.url.appendingPathComponent("SKILL.md") : entry.url
                if ["md", "txt"].contains(textURL.pathExtension.lowercased()),
                   (try? WorkshopFileIdentity.read(textURL).isLink) == false,
                   let handle = try? FileHandle(forReadingFrom: textURL) {
                    defer { try? handle.close() }
                    if let data = try? handle.read(upToCount: 12000), let text = String(data: data, encoding: .utf8) { value["text"] = text }
                }
                return value
            }.value
        case "files.reveal":
            if let entry = document.entries.first(where: { $0.id == request.ids?.first }),
               let root = document.roots.first(where: { $0.id == entry.rootID }) {
                let scoped = try scopedRoots([root]); defer { for url in scoped { url.stopAccessingSecurityScopedResource() } }
                try policy.validate(entry, root: root, allowLink: true)
                NSWorkspace.shared.activateFileViewerSelecting([entry.url])
            }
        case "files.system":
            processRows = await Task.detached(priority: .utility) { Self.readProcesses() }.value
        case "files.terminate":
            let fresh = await Task.detached(priority: .utility) { Self.readProcesses() }.value
            guard let row = fresh.first(where: { $0["pid"] as? Int == request.pid.map(Int.init) && $0["identity"] as? String == request.identity }),
                  row["ppid"] as? Int == 1, let cwd = row["cwd"] as? String,
                  let source = row["sourcePath"] as? String, !source.isEmpty,
                  document.roots.contains(where: { WorkshopFilePolicy.inside(URL(fileURLWithPath: cwd), $0.url) }),
                  document.roots.contains(where: { WorkshopFilePolicy.inside(URL(fileURLWithPath: source), $0.url) }),
                  let pid = request.pid, pid > 1, pid != getpid() else { throw WorkshopFileError.denied("进程身份或来源无法确认，未发送结束信号。") }
            guard await confirm(title: "结束这个后台进程？", message: "\(row["name"] ?? "进程")\nPID \(pid) · \(cwd)\n\n这会停止其提供的服务。", action: "结束进程") else { return }
            let recheck = await Task.detached(priority: .utility) { Self.readProcesses() }.value
            guard recheck.contains(where: { $0["pid"] as? Int == Int(pid) && $0["identity"] as? String == request.identity && $0["cwd"] as? String == cwd && $0["sourcePath"] as? String == source && $0["ppid"] as? Int == 1 }) else {
                throw WorkshopFileError.denied("确认期间进程身份已改变，未发送信号。")
            }
            guard kill(pid, SIGTERM) == 0 else { throw WorkshopFileError.denied("进程未结束，请在活动监视器中核对。") }
        default: throw WorkshopFileError.denied("不支持的文件操作。")
        }
        changed(id, force: true)
    }

    private func selectedEntries(_ ids: [String], document: WorkshopFileDocument) throws -> [WorkshopFileEntry] {
        let unique = Set(ids)
        let result = document.entries.filter { unique.contains($0.id) }
        guard unique.count == ids.count, result.count == ids.count else { throw WorkshopFileError.denied("文件清单已过期，请重新扫描。") }
        // Ancestor/descendant selection would otherwise process a child twice.
        guard !result.contains(where: { a in result.contains { b in a.id != b.id && WorkshopFilePolicy.inside(a.url, b.url) } }) else {
            throw WorkshopFileError.denied("请不要同时选择文件夹和其中的文件。")
        }
        return result
    }
    private func scopedRoots(_ roots: [WorkshopFileRoot]) throws -> [URL] {
        var scoped: [URL] = []
        do { for root in roots {
            var stale = false
            let resolved = try URL(resolvingBookmarkData: root.bookmark, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
            guard !stale, WorkshopFilePolicy.canonicalRoot(resolved).path == root.path, policy.permitsRoot(resolved) else { throw WorkshopFileError.denied("目录授权已改变，请重新选择目录。") }
            _ = resolved.startAccessingSecurityScopedResource(); scoped.append(resolved)
        } } catch { for url in scoped { url.stopAccessingSecurityScopedResource() }; throw error }
        return scoped
    }
    private func startScan(_ id: UUID, request: WorkshopFileAccessRequest, notify: Bool = false) throws {
        var document = document(id)
        guard document.job?.status != "running" else { throw WorkshopFileError.denied("扫描已在进行。") }
        let roots = document.roots.filter { request.roots == nil || request.roots!.contains($0.id) }
        guard !roots.isEmpty else { throw WorkshopFileError.denied("请先选择允许扫描的目录。") }
        let scoped = try scopedRoots(roots)
        let cancellation = WorkshopFileCancellation(); cancellations[id] = cancellation
        let job = WorkshopFileJob(id: UUID().uuidString, type: "scan", status: "running", message: "正在读取授权目录")
        document.job = job; try save(id, document)
        let policy = self.policy
        let bundles = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let options = WorkshopFileScanOptions(fingerprintDirectories: request.fingerprints == true, photos: request.photos == true)
        tasks[id] = Task { [weak self] in
            let result = await Task.detached(priority: .utility) {
                defer { for url in scoped { url.stopAccessingSecurityScopedResource() } }
                return WorkshopFileScanner.scan(roots: roots, options: options, policy: policy, runningBundles: bundles, cancellation: cancellation) { count, name in
                    Task { @MainActor [weak self] in
                        guard let self, self.documents[id]?.job?.id == job.id else { return }
                        self.documents[id]?.job?.count = count; self.documents[id]?.job?.message = "已读取 \(count) 项 · " + name
                        self.changed(id)
                    }
                }
            }.value
            guard let self, self.documents[id]?.job?.id == job.id else { return }
            var final = self.document(id)
            let scannedRoots = Set(roots.map(\.id))
            let previousPhotos = Dictionary(final.entries.filter { $0.photoHash != nil }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            final.entries.removeAll { scannedRoots.contains($0.rootID) }
            final.entries += result.entries.filter { entry in final.roots.contains { $0.id == entry.rootID } }.map { original in
                var entry = original
                if !options.photos, let previous = previousPhotos[entry.id] {
                    entry.photoHash = previous.photoHash; entry.width = previous.width; entry.height = previous.height; entry.image = previous.image
                }
                return entry
            }
            final.scannedAt = ISO8601DateFormatter().string(from: .now)
            final.completeRootIDs = (final.completeRootIDs ?? []).filter { !scannedRoots.contains($0) }
            if !result.cancelled && !result.truncated && result.errors.isEmpty { final.completeRootIDs! += roots.map(\.id) }
            final.job?.status = result.cancelled ? "cancelled" : "completed"
            final.job?.partial = result.cancelled || result.truncated || !result.errors.isEmpty
            final.job?.errors = result.errors; final.job?.count = result.entries.count; final.job?.progress = 1
            final.job?.message = result.truncated ? "已达到单次扫描上限，可缩小范围继续。" : result.cancelled ? "扫描已停止，已发现的结果保留。" : "扫描完成"
            do { try self.save(id, final) } catch { self.errors[id] = "扫描结果保存失败：" + error.localizedDescription }
            self.tasks[id] = nil; self.changed(id, force: true)
            if notify { await WorkshopNotifications.shared.post(.init(id: "filejob_" + job.id, title: "目录扫描已结束", body: final.job?.message ?? "打开组件查看结果"), instance: id) }
        }
    }
    private func startOperations(_ id: UUID, selected: [WorkshopFileEntry], plan: [WorkshopFileAccessRequest.Plan], allowModified: Bool, notify: Bool) throws {
        var document = document(id)
        let roots = document.roots
        let scoped = try scopedRoots(roots)
        let cancellation = WorkshopFileCancellation(); cancellations[id] = cancellation
        let policy = self.policy
        let entries = document.entries
        let journalFolder = journalDirectory(id)
        try FileManager.default.createDirectory(at: journalFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let job = WorkshopFileJob(id: UUID().uuidString, type: "operation", status: "running", total: selected.count, message: "重新核对文件占用")
        document.job = job; try save(id, document)
        tasks[id] = Task { [weak self] in
            let records = await Task.detached(priority: .utility) { () -> [WorkshopFileOperation] in
                defer { for url in scoped { url.stopAccessingSecurityScopedResource() } }
                var records: [WorkshopFileOperation] = []
                var use = Self.fileUse(), checkedAt = Date.now
                for entry in selected {
                    if cancellation.isCancelled { break }
                    let item = plan.first { $0.id == entry.id }!
                    let source = entries.first { $0.id == item.sourceID }
                    do {
                        if Date().timeIntervalSince(checkedAt) > 1 { use = Self.fileUse(); checkedAt = .now }
                        guard let root = roots.first(where: { $0.id == entry.rootID }) else { throw WorkshopFileError.denied("授权已撤回。") }
                        let operation = try WorkshopFileOperations.apply(entry: entry, root: root, mode: item.mode, source: source,
                            sourceRoot: roots.first(where: { $0.id == source?.rootID }), policy: policy, use: use, cancellation: cancellation,
                            journal: { record in try JSONEncoder().encode(record).write(to: journalFolder.appendingPathComponent(record.id + ".json"), options: .atomic) }, allowModifiedRepository: allowModified)
                        records.append(operation)
                    } catch {
                        records.append(.init(id: UUID().uuidString, date: ISO8601DateFormatter().string(from: .now), kind: item.mode,
                            name: entry.name, path: entry.path, rootID: entry.rootID, bytes: entry.bytes ?? 0, status: "failed", message: error.localizedDescription, entryID: entry.id))
                    }
                    let done = records.count
                    Task { @MainActor [weak self] in
                        guard let self, self.documents[id]?.job?.id == job.id else { return }
                        self.documents[id]?.job?.count = done; self.documents[id]?.job?.progress = Double(done) / Double(selected.count)
                        self.documents[id]?.job?.message = "已处理 \(done) / \(selected.count) 项"; self.changed(id)
                    }
                }
                return records
            }.value
            guard let self, self.documents[id]?.job?.id == job.id else { return }
            var final = self.document(id)
            final.operations += records
            let succeeded = Set(records.filter { $0.status == "success" }.map(\.path))
            final.entries.removeAll { e in succeeded.contains(where: { e.path == $0 || e.path.hasPrefix($0 + "/") }) }
            final.operations = Array(final.operations.suffix(500))
            final.job?.status = cancellation.isCancelled ? "cancelled" : "completed"
            final.job?.partial = records.contains { $0.status != "success" } || cancellation.isCancelled
            final.job?.count = records.count; final.job?.operationIDs = records.map(\.id)
            final.job?.message = "处理完成：\(records.filter { $0.status == "success" }.count) 项成功"
            do { try self.save(id, final) } catch { self.errors[id] = "清理记录保存失败，请在 Finder 核对：" + error.localizedDescription }
            self.tasks[id] = nil; self.changed(id, force: true)
            if notify { await WorkshopNotifications.shared.post(.init(id: "filejob_" + job.id, title: "文件处理已结束", body: final.job?.message ?? "打开组件查看记录"), instance: id) }
        }
    }

    private func confirm(title: String, message: String, action: String) async -> Bool {
        let alert = NSAlert(); alert.alertStyle = .warning; alert.messageText = title; alert.informativeText = message
        alert.addButton(withTitle: action); alert.addButton(withTitle: "取消")
        if let window = NSApp.keyWindow {
            return await withCheckedContinuation { continuation in alert.beginSheetModal(for: window) { continuation.resume(returning: $0 == .alertFirstButtonReturn) } }
        }
        return alert.runModal() == .alertFirstButtonReturn
    }
    private func systemSnapshot() -> [String: Any] {
        let values = try? policy.home.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        var result: [String: Any] = ["name": ProcessInfo.processInfo.hostName, "os": ProcessInfo.processInfo.operatingSystemVersionString,
            "cpuCount": ProcessInfo.processInfo.processorCount, "memoryTotal": ProcessInfo.processInfo.physicalMemory]
        if let total = values?.volumeTotalCapacity { result["diskTotal"] = total }
        if let free = values?.volumeAvailableCapacityForImportantUsage { result["diskAvailable"] = free }
        result["thermal"] = ["nominal", "fair", "serious", "critical"][min(3, max(0, ProcessInfo.processInfo.thermalState.rawValue))]
        let power = IslandMetricsProvider.shared.stats.battery
        if power.isAvailable { result["batteryPercent"] = power.percentage; result["charging"] = power.isCharging }
        return result
    }
    nonisolated private static func command(_ executable: String, _ arguments: [String], limit: Int = 8_388_608) -> (Int32, String) {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable); process.arguments = arguments
        process.standardOutput = pipe; process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return (-1, "") }
        let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 4, execute: watchdog)
        var data = Data()
        while let chunk = try? pipe.fileHandleForReading.read(upToCount: 65536), !chunk.isEmpty {
            data.append(chunk); if data.count > limit { process.terminate(); break }
        }
        process.waitUntilExit(); watchdog.cancel()
        guard data.count <= limit else { return (-1, "") }; return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
    nonisolated static func fileUse() -> WorkshopFileUseSnapshot {
        let output = command("/usr/sbin/lsof", ["-nP", "-Fn", "-u", String(getuid())])
        let lines = output.1.split(separator: "\n")
        return .init(readable: output.0 == 0 && lines.contains(where: { $0.hasPrefix("p") }),
                     openPaths: Set(lines.filter { $0.hasPrefix("n/") }.map { String($0.dropFirst()) }))
    }
    nonisolated static func readProcesses() -> [[String: Any]] {
        let output = command("/bin/ps", ["-axo", "uid=,pid=,ppid=,pcpu=,rss=,lstart=,comm="], limit: 2_097_152)
        guard output.0 == 0 else { return [] }
        var rows: [[String: Any]] = []
        let started = Date.now
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        for line in output.1.split(separator: "\n") {
            let parts = line.split(whereSeparator: \.isWhitespace)
            guard parts.count >= 11, Int(parts[0]) == Int(getuid()), let pid = Int(parts[1]), let ppid = Int(parts[2]),
                  let cpu = Double(parts[3]), let memory = Int(parts[4]) else { continue }
            let executable = parts.dropFirst(10).joined(separator: " ")
            let name = URL(fileURLWithPath: executable).lastPathComponent
            var row: [String: Any] = ["pid": pid, "ppid": ppid, "cpu": cpu, "memory": memory * 1024, "name": name,
                "identity": "\(pid):" + parts[5...9].joined(separator: " "), "cwd": ""]
            if let date = formatter.date(from: parts[5...9].joined(separator: " ")) { row["startedAt"] = ISO8601DateFormatter().string(from: date) }
            if ppid == 1 && ["node", "python", "python3", "bun", "deno"].contains(name) && rows.count < 120 && Date().timeIntervalSince(started) < 6 {
                let cwd = command("/usr/sbin/lsof", ["-a", "-p", String(pid), "-d", "cwd", "-Fn"], limit: 65536)
                row["cwd"] = cwd.1.split(separator: "\n").first(where: { $0.hasPrefix("n/") }).map { String($0.dropFirst()) } ?? ""
                let args = command("/bin/ps", ["-p", String(pid), "-o", "args="], limit: 65536)
                // Export only the script path; command arguments and environment stay private.
                row["sourcePath"] = args.1.split(whereSeparator: \.isWhitespace).dropFirst().first(where: {
                    $0.hasPrefix("/") && ["js", "mjs", "cjs", "py", "ts", "tsx"].contains(URL(fileURLWithPath: String($0)).pathExtension)
                }).map(String.init) ?? ""
            }
            rows.append(row)
        }
        return Array(rows.sorted { ($0["cpu"] as? Double ?? 0) > ($1["cpu"] as? Double ?? 0) }.prefix(120))
    }
}

private final class WorkshopEngineProcess: @unchecked Sendable {
    let process = Process()
    private let lock = NSLock()
    private var cancelled = false
    func launch() throws {
        lock.lock(); defer { lock.unlock() }
        guard !cancelled else { throw CancellationError() }
        try process.run()
    }
    func cancel() {
        lock.lock(); defer { lock.unlock() }
        cancelled = true
        if process.isRunning { process.terminate() }
    }
}

/// Permission-checked registry for bundled, signed JSON engines. No component-ID dispatch.
@MainActor final class WorkshopNativeEngines {
    static let shared = WorkshopNativeEngines()
    struct Descriptor {
        let executable: String
        let reads: Set<String>
        let writes: Set<String>
        let deletes: Set<String>
        let processes: Set<String>
    }
    static let registry = ["cleanzo": Descriptor(executable: "CliperXCleanzoEngine",
        reads: ["overview", "junk", "space", "large", "photos", "apps", "orphans", "appDetail", "ai", "skills", "status", "processes", "history"],
        writes: ["cleanPaths", "uninstall", "cleanAI", "trashSkills", "linkSkill", "restore"],
        deletes: ["cleanJunk"], processes: ["quit"])]
    private var snapshots: [UUID: [String: Any]] = [:]
    private var running: [UUID: Task<Void, Never>] = [:]
    private var active = Set<String>()
    private let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("com.clipnote.app/WidgetWorkshop/native-engines")
    static func validate(_ request: WorkshopFileAccessRequest, permissions: WorkshopPermissions) throws {
        guard let engine = request.engine, permissions.nativeEngines.contains(engine), let descriptor = registry[engine],
              let method = request.method else { throw WorkshopError.invalid("未声明原生引擎，或当前宿主未安装该引擎。") }
        guard method == "cancel" || descriptor.reads.contains(method) || descriptor.writes.contains(method) || descriptor.deletes.contains(method) || descriptor.processes.contains(method) else { throw WorkshopError.invalid("引擎操作不受支持。") }
        if descriptor.writes.contains(method) || descriptor.deletes.contains(method) {
            guard permissions.fileManagement else { throw WorkshopError.invalid("未声明文件管理权限。") }
        }
        if descriptor.deletes.contains(method) { guard permissions.filePermanentDelete else { throw WorkshopError.invalid("未声明永久清理权限。") } }
        if descriptor.processes.contains(method) { guard permissions.processControl else { throw WorkshopError.invalid("未声明进程控制权限。") } }
        let data = Data((request.arguments ?? "{}").utf8)
        guard data.count <= 120_000, (try? JSONSerialization.jsonObject(with: data)) is [String: Any] else { throw WorkshopError.invalid("引擎参数无效。") }
    }
    private func url(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".json") }
    func context(_ id: UUID) -> [String: Any] {
        if snapshots[id] == nil, let data = try? Data(contentsOf: url(id)), let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            snapshots[id] = value.merging(["busy": false]) { _, new in new }
        }
        return (snapshots[id] ?? ["results": [:], "busy": false]).merging(["available": Array(Self.registry.keys)]) { _, new in new }
    }
    func imageReferences(_ id: UUID) -> Set<String> {
        guard let data = try? JSONSerialization.data(withJSONObject: context(id)) else { return [] }
        return WorkshopImageLibrary.references(in: data)
    }
    private func publish(_ id: UUID, _ value: [String: Any]) {
        snapshots[id] = value
        if let data = try? JSONSerialization.data(withJSONObject: value) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try? data.write(to: url(id), options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url(id).path)
        }
        NotificationCenter.default.post(name: .workshopFilesChanged, object: id)
    }
    func retainInstances(_ ids: Set<UUID>) {
        for (id, task) in running where !ids.contains(id) { task.cancel() }
    }
    func perform(_ effect: WorkshopEffect, instance: WidgetInstance, permissions: WorkshopPermissions, images: WorkshopImageLibrary) async throws {
        let request = try WorkshopFileAccessRequest.decode(effect.value)
        try Self.validate(request, permissions: permissions)
        let engine = request.engine!, method = request.method!, descriptor = Self.registry[engine]!, id = instance.id
        if method == "cancel" { running[id]?.cancel(); return }
        guard !active.contains(engine) else { throw WorkshopError.invalid("引擎正在执行任务，请等待完成或取消。") }
        guard let helper = Bundle.main.resourceURL?.deletingLastPathComponent().appendingPathComponent("Helpers/" + descriptor.executable), FileManager.default.isExecutableFile(atPath: helper.path) else { throw WorkshopError.invalid("当前灵剪未安装所需原生引擎，请使用兼容构建。") }
        let arguments = try JSONSerialization.jsonObject(with: Data((request.arguments ?? "{}").utf8))
        let mutates = !descriptor.reads.contains(method)
        if mutates {
            let alert = NSAlert()
            let titles = ["cleanJunk": "清理所选垃圾", "cleanPaths": "移入废纸篓", "uninstall": "卸载所选应用", "cleanAI": "清理所选 AI 文件", "trashSkills": "移除所选技能", "linkSkill": "合并相同技能副本", "restore": "恢复到原位置", "quit": "退出所选应用"]
            alert.messageText = "确认" + (titles[method] ?? "执行所选操作") + "？"
            let notes = ["cleanJunk": "缓存按原始清理规则处理；永久删除无法恢复。执行前会重新检查占用和安全边界。", "restore": "原位置已有同名内容或文件身份变化时会停止，不会覆盖。", "uninstall": "下列已选择的应用与关联文件将移入废纸篓，未选择的数据保留。", "linkSkill": "相同副本将先备份到废纸篓，再改为指向保留源的链接。", "quit": "将请求应用正常退出，请先保存未完成的工作。"]
            let values = arguments as? [String: Any] ?? [:]
            var targets = values["paths"] as? [String] ?? []
            if targets.isEmpty, let path = values["path"] as? String { targets.append(path) }
            if let target = values["target"] as? String { targets.append("保留源：" + target) }
            if let junk = values["junk"] as? [[String: Any]] { targets += junk.compactMap { ($0["id"] as? String).map { "清理规则：" + $0 } } }
            if let ai = values["ai"] as? [[String: Any]] { targets += ai.map { [($0["tool"] as? String) ?? "", ($0["part"] as? String) ?? ""].joined(separator: " · ") } }
            alert.informativeText = (notes[method] ?? "只处理下列已选内容，文件将移入废纸篓。") + "\n\n" + String(targets.joined(separator: "\n").prefix(2400))
            alert.alertStyle = .warning; alert.addButton(withTitle: "执行操作"); alert.addButton(withTitle: "取消")
            let answer: NSApplication.ModalResponse
            if let window = NSApp.keyWindow { answer = await withCheckedContinuation { c in alert.beginSheetModal(for: window) { c.resume(returning: $0) } } }
            else { answer = alert.runModal() }
            guard answer == .alertFirstButtonReturn else { return }
        }
        let input = try JSONSerialization.data(withJSONObject: ["method": method, "arguments": arguments])
        var snapshot = context(id); snapshot["busy"] = true; snapshot["method"] = method; snapshot["error"] = ""
        active.insert(engine); publish(id, snapshot)
        running[id] = Task {
            defer { active.remove(engine); running[id] = nil }
            do {
                let data = try await Self.execute(helper: helper, input: input, dataDirectory: directory.appendingPathComponent(id.uuidString))
                try Task.checkCancellation()
                guard let response = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw WorkshopError.invalid("引擎响应无效。") }
                var next = context(id); next["busy"] = false; next["version"] = response["version"] ?? ""
                next["error"] = response["error"] ?? ""
                if var result = response["result"] {
                    if method == "photos", var photoResult = result as? [String: Any], var clusters = photoResult["clusters"] as? [[String: Any]] {
                        var imported = 0
                        for i in clusters.indices {
                            guard var items = clusters[i]["items"] as? [[String: Any]] else { continue }
                            for j in items.indices where imported < 500 {
                                guard let path = items[j]["path"] as? String else { continue }
                                let token = SHA256.hash(data: Data(path.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
                                if let ref = try? await images.importFileThumbnail(URL(fileURLWithPath: path), instance: id, token: token) { items[j]["image"] = ref; imported += 1 }
                            }
                            clusters[i]["items"] = items
                        }
                        photoResult["clusters"] = clusters; result = photoResult
                    }
                    var results = next["results"] as? [String: Any] ?? [:]; results[method] = result
                    next["results"] = results
                }
                next["completedAt"] = ISO8601DateFormatter().string(from: .now)
                publish(id, next)
            } catch {
                var next = context(id); next["busy"] = false
                next["error"] = Task.isCancelled ? "任务已取消；请重新扫描核对结果。" : error.localizedDescription
                publish(id, next)
            }
        }
    }
    nonisolated private static func execute(helper: URL, input: Data, dataDirectory: URL) async throws -> Data {
        let execution = WorkshopEngineProcess()
        let process = execution.process
        return try await withTaskCancellationHandler {
            try await Task.detached(priority: .utility) {
                let incoming = Pipe(), outgoing = Pipe(), errors = Pipe()
                var environment = ProcessInfo.processInfo.environment
                environment["CLIPERX_ENGINE_DATA"] = dataDirectory.path
                process.environment = environment
                process.executableURL = helper; process.standardInput = incoming; process.standardOutput = outgoing
                // Drain stderr independently, so verbose native libraries cannot block the child.
                process.standardError = errors
                let stderr = Task.detached { errors.fileHandleForReading.readDataToEndOfFile() }
                try execution.launch()
                incoming.fileHandleForWriting.write(input); try? incoming.fileHandleForWriting.close()
                let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + 250, execute: timeout)
                defer { timeout.cancel() }
                var data = Data()
                while true {
                    let part = outgoing.fileHandleForReading.readData(ofLength: 65536)
                    if part.isEmpty { break }; data.append(part)
                    if data.count > 16_777_216 { process.terminate(); throw WorkshopError.invalid("引擎结果过大，请缩小范围。") }
                }
                process.waitUntilExit()
                let diagnostics = await stderr.value
                guard process.terminationStatus == 0 else { throw WorkshopError.invalid("引擎未完成：" + (String(data: diagnostics.prefix(1500), encoding: .utf8) ?? "无法读取错误详情")) }
                return data
            }.value
        } onCancel: { execution.cancel() }
    }
}
