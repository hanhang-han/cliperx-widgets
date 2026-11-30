import Foundation
import CryptoKit
import Darwin
import ImageIO
import CoreGraphics

enum WorkshopFileError: LocalizedError {
    case denied(String)
    var errorDescription: String? { if case .denied(let text) = self { return text }; return nil }
}

struct WorkshopFileRoot: Codable, Sendable, Identifiable {
    let id: String
    let path: String
    let label: String
    let bookmark: Data
    var url: URL { URL(fileURLWithPath: path, isDirectory: true) }
}

struct WorkshopFileIdentity: Codable, Equatable, Sendable {
    let device: UInt64
    let inode: UInt64
    let modified: Int64
    let nanoseconds: Int64
    let size: Int64
    let mode: UInt16

    static func read(_ url: URL) throws -> Self {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw WorkshopFileError.denied("文件已改变或无法读取，原文件保持不变。") }
        return .init(device: UInt64(info.st_dev), inode: UInt64(info.st_ino), modified: Int64(info.st_mtimespec.tv_sec),
                     nanoseconds: Int64(info.st_mtimespec.tv_nsec), size: Int64(info.st_size), mode: UInt16(info.st_mode))
    }
    var isLink: Bool { mode & UInt16(S_IFMT) == UInt16(S_IFLNK) }
    var isDirectory: Bool { mode & UInt16(S_IFMT) == UInt16(S_IFDIR) }
}

struct WorkshopFileEntry: Codable, Sendable, Identifiable {
    let id: String
    let rootID: String
    let path: String
    let relativePath: String
    let parent: String
    let name: String
    let kind: String
    var bytes: Int64?
    let modifiedAt: String
    let identity: WorkshopFileIdentity
    var bundleID: String? = nil
    var version: String? = nil
    var running = false
    var protectedReason: String? = nil
    var linkTarget: String? = nil
    var brokenLink = false
    var fingerprint: String? = nil
    var photoHash: String? = nil
    var width: Int? = nil
    var height: Int? = nil
    var image: String? = nil
    var repository: Bool? = nil
    var childNames: [String]? = nil
    var url: URL { URL(fileURLWithPath: path) }
}

final class WorkshopFileCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    func cancel() { lock.lock(); stopped = true; lock.unlock() }
}

struct WorkshopFileScanOptions: Sendable {
    var maximumEntries = 30_000
    var depth = 20
    var fingerprintDirectories = false
    var photos = false
}

struct WorkshopFileScanResult: Sendable {
    var entries: [WorkshopFileEntry]
    var errors: [String]
    var truncated: Bool
    var cancelled: Bool
}

struct WorkshopFilePolicy: Sendable {
    var home: URL = FileManager.default.homeDirectoryForCurrentUser
    var applicationDirectory: URL = URL(fileURLWithPath: "/Applications")
    var hostApplication: URL? = Bundle.main.bundleURL

    /// POSIX realpath keeps /private/var stable even when a child no longer exists after trashing.
    static func canonicalRoot(_ url: URL) -> URL {
        guard let pointer = realpath(url.path, nil) else { return url.standardized }
        defer { free(pointer) }
        return URL(fileURLWithPath: String(cString: pointer), isDirectory: true)
    }
    static func inside(_ url: URL, _ parent: URL) -> Bool {
        let a = url.standardized.path, b = parent.standardized.path
        return a == b || a.hasPrefix(b + "/")
    }
    func permitsRoot(_ url: URL) -> Bool {
        let clean = Self.canonicalRoot(url)
        return (Self.inside(clean, Self.canonicalRoot(home)) || Self.inside(clean, Self.canonicalRoot(applicationDirectory))) && protectedReason(clean) == nil
    }
    func protectedReason(_ url: URL) -> String? {
        let path = url.standardizedFileURL.path
        let parts = url.pathComponents
        let names: Set<String> = [".ssh", ".gnupg", ".aws", "private_keys", "Keychains", "Mail", "Messages", "Mobile Documents", "CloudStorage"]
        if parts.contains(where: { names.contains($0) || $0.lowercased().hasSuffix(".photoslibrary") }) { return "受保护的个人数据目录" }
        let name = url.lastPathComponent.lowercased()
        if ["auth.json", "credentials.json", "credentials", "config.toml", "settings.json", ".env", ".npmrc", ".pypirc", ".netrc", "id_rsa", "id_ed25519"].contains(name)
            || name.hasPrefix(".env.") || [".pem", ".key", ".p12", ".pfx", ".keystore", ".kdbx", ".keychain-db"].contains(where: name.hasSuffix) { return "配置或凭据受保护" }
        if path.hasPrefix("/System/") || path == "/System" || path.hasPrefix("/Library/") { return "系统文件受保护" }
        if let hostApplication, Self.inside(url, hostApplication) { return "当前宿主受保护" }
        return nil
    }
    func validate(_ entry: WorkshopFileEntry, root: WorkshopFileRoot, allowLink: Bool = false) throws {
        guard entry.rootID == root.id, permitsRoot(root.url), Self.inside(entry.url, root.url), entry.path != root.path,
              entry.protectedReason == nil, protectedReason(entry.url) == nil, !entry.running else {
            throw WorkshopFileError.denied(entry.protectedReason ?? "文件不在当前授权范围，或正在使用。")
        }
        let immutableContainers = [home, home.appendingPathComponent("Library"), home.appendingPathComponent("Desktop"),
                                   home.appendingPathComponent("Documents"), home.appendingPathComponent("Downloads"), applicationDirectory]
        guard !immutableContainers.contains(where: { $0.standardizedFileURL.path == entry.path }) else { throw WorkshopFileError.denied("不能处理用户文件夹或应用目录本身。") }
        guard try WorkshopFileIdentity.read(entry.url) == entry.identity else { throw WorkshopFileError.denied("扫描后文件已改变，请重新扫描。") }
        var parent = entry.url.deletingLastPathComponent()
        while Self.inside(parent, root.url) {
            guard try !WorkshopFileIdentity.read(parent).isLink else { throw WorkshopFileError.denied("父目录包含符号链接，不能继续处理。") }
            if parent.path == root.path { break }; parent.deleteLastPathComponent()
        }
        guard allowLink || !entry.identity.isLink else { throw WorkshopFileError.denied("符号链接需要单独核对，不会处理其目标。") }
    }
}

enum WorkshopFileScanner {
    static func scan(roots: [WorkshopFileRoot], options: WorkshopFileScanOptions, policy: WorkshopFilePolicy,
                     runningBundles: Set<String>, cancellation: WorkshopFileCancellation,
                     progress: (Int, String) -> Void = { _, _ in }) -> WorkshopFileScanResult {
        var entries: [WorkshopFileEntry] = [], errors: [String] = []
        var unknownPaths = Set<String>()
        var truncated = false
        let formatter = ISO8601DateFormatter()
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .totalFileAllocatedSizeKey, .isPackageKey, .isUbiquitousItemKey]
        for root in roots {
            guard !cancellation.isCancelled else { break }
            guard policy.permitsRoot(root.url), (try? WorkshopFileIdentity.read(root.url).isLink) == false else {
                errors.append(root.label + "：目录授权已失效或不受支持。"); continue
            }
            guard let enumerator = FileManager.default.enumerator(at: root.url, includingPropertiesForKeys: keys,
                options: [], errorHandler: { url, error in unknownPaths.insert(url.path); errors.append(url.lastPathComponent + "：" + error.localizedDescription); return !cancellation.isCancelled }) else {
                errors.append(root.label + "：目录无法读取。"); continue
            }
            for case let url as URL in enumerator {
                if cancellation.isCancelled { break }
                if entries.count >= options.maximumEntries { truncated = true; break }
                let depth = url.pathComponents.count - root.url.pathComponents.count
                if depth > options.depth { unknownPaths.insert(url.deletingLastPathComponent().path); truncated = true; enumerator.skipDescendants(); continue }
                do {
                    let identity = try WorkshopFileIdentity.read(url)
                    let values = try url.resourceValues(forKeys: Set(keys))
                    var reason = policy.protectedReason(url)
                    if values.isUbiquitousItem == true { reason = "云盘同步文件受保护" }
                    let isApp = url.pathExtension.lowercased() == "app" && identity.isDirectory
                    let kind = identity.isLink ? "link" : isApp ? "application" : identity.isDirectory ? "directory" : "file"
                    let relative = String(url.path.dropFirst(root.path.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                    let seed = root.id + url.path + "\(identity.device):\(identity.inode):\(identity.modified):\(identity.nanoseconds):\(identity.size)"
                    var entry = WorkshopFileEntry(id: token(seed), rootID: root.id, path: url.path, relativePath: relative,
                        parent: url.deletingLastPathComponent().path, name: url.lastPathComponent, kind: kind,
                        bytes: identity.isDirectory ? 0 : identity.size, modifiedAt: formatter.string(from: Date(timeIntervalSince1970: Double(identity.modified))), identity: identity)
                    entry.protectedReason = reason
                    if identity.isDirectory, !isApp {
                        entry.repository = FileManager.default.fileExists(atPath: url.appendingPathComponent(".git").path)
                        if depth == 1, reason == nil { entry.childNames = (try? FileManager.default.contentsOfDirectory(atPath: url.path)).map { Array($0.sorted().prefix(40)) } }
                    }
                    if identity.isLink {
                        entry.linkTarget = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)
                        entry.brokenLink = !FileManager.default.fileExists(atPath: url.resolvingSymlinksInPath().path)
                    } else if isApp {
                        let bundle = Bundle(url: url)
                        entry.bundleID = bundle?.bundleIdentifier
                        entry.version = bundle?.infoDictionary?["CFBundleShortVersionString"] as? String
                        entry.running = entry.bundleID.map(runningBundles.contains) ?? false
                        if entry.bundleID?.hasPrefix("com.apple.") == true { entry.protectedReason = "系统应用受保护" }
                        entry.bytes = reason == nil ? try? directorySize(url, cancellation: cancellation) : nil
                        enumerator.skipDescendants()
                    } else if reason != nil { entry.bytes = nil; enumerator.skipDescendants() }
                    else if identity.isDirectory && url.lastPathComponent == ".git" {
                        entry.bytes = try? directorySize(url, cancellation: cancellation); enumerator.skipDescendants()
                    }
                    if identity.isDirectory && depth == 1 && options.fingerprintDirectories && reason == nil {
                        entry.fingerprint = try? fingerprint(url, cancellation: cancellation, policy: policy)
                    }
                    if options.photos, reason == nil, kind == "file", ["jpg", "jpeg", "png", "heic", "tiff", "webp"].contains(url.pathExtension.lowercased()) {
                        if let photo = photoSignature(url) { entry.photoHash = photo.hash; entry.width = photo.width; entry.height = photo.height }
                    }
                    // Caches for running bundles are protected even when their app bundle is outside the grant.
                    if runningBundles.contains(where: { url.pathComponents.contains($0) }) { entry.running = true }
                    entries.append(entry)
                    if entries.count % 128 == 0 { progress(entries.count, url.lastPathComponent) }
                } catch { unknownPaths.insert(url.path); errors.append(url.lastPathComponent + "：" + error.localizedDescription) }
            }
            if truncated { break }
        }
        var sizes: [String: Int64] = [:], unknown = unknownPaths
        if truncated || cancellation.isCancelled {
            unknown.formUnion(entries.filter { $0.kind == "directory" }.map(\.path))
        }
        // An unreadable descendant invalidates every containing directory total.
        for path in unknownPaths {
            for entry in entries where entry.kind == "directory" && path.hasPrefix(entry.path + "/") { unknown.insert(entry.path) }
        }
        for entry in entries.reversed() {
            if let bytes = entry.bytes { sizes[entry.path, default: 0] += bytes } else { unknown.insert(entry.path) }
            if entry.kind != "link", let bytes = sizes[entry.path] { sizes[entry.parent, default: 0] += bytes }
            if unknown.contains(entry.path) { unknown.insert(entry.parent) }
        }
        for i in entries.indices where entries[i].kind == "directory" {
            entries[i].bytes = unknown.contains(entries[i].path) ? nil : sizes[entries[i].path]
        }
        let protectedPaths = entries.filter { $0.protectedReason != nil || $0.running }.map(\.path)
        for i in entries.indices where entries[i].kind == "directory" {
            if entries[i].bytes == nil { entries[i].protectedReason = entries[i].protectedReason ?? "目录未完整读取，请缩小范围重新扫描" }
            else if protectedPaths.contains(where: { $0.hasPrefix(entries[i].path + "/") }) { entries[i].protectedReason = "包含受保护或使用中的文件" }
        }
        return .init(entries: entries, errors: Array(errors.prefix(80)), truncated: truncated, cancelled: cancellation.isCancelled)
    }

    static func token(_ text: String) -> String {
        let h = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        let s = String(h.prefix(32))
        return "f_\(s.prefix(8))-\(s.dropFirst(8).prefix(4))-\(s.dropFirst(12).prefix(4))-\(s.dropFirst(16).prefix(4))-\(s.suffix(12))"
    }
    static func directorySize(_ url: URL, cancellation: WorkshopFileCancellation) throws -> Int64 {
        var total: Int64 = 0, count = 0, failed: Error?
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey],
            errorHandler: { _, error in failed = error; return false }) else { throw WorkshopFileError.denied("目录大小无法读取。") }
        for case let child as URL in enumerator {
            if cancellation.isCancelled { throw CancellationError() }
            count += 1; if count > 100_000 { throw WorkshopFileError.denied("目录较大，大小尚未完整测量。") }
            let values = try child.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
            if values.isSymbolicLink == true { continue }
            else if values.isRegularFile == true { total += Int64(values.fileSize ?? 0) }
        }
        if let failed { throw failed }; return total
    }
    static func fingerprint(_ url: URL, cancellation: WorkshopFileCancellation, policy: WorkshopFilePolicy) throws -> String {
        var files: [URL] = []
        if try WorkshopFileIdentity.read(url).isDirectory {
            var failure: Error?
            guard let iterator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil,
                errorHandler: { _, error in failure = error; return false }) else { throw WorkshopFileError.denied("无法完整比较目录。") }
            for case let item as URL in iterator { files.append(item); if files.count > 1000 { throw WorkshopFileError.denied("目录过大，不能确认副本完全相同。") } }
            if let failure { throw failure }
        } else { files = [url] }
        var digest = SHA256(), readBytes = 0
        for file in files.sorted(by: { $0.path < $1.path }) {
            if cancellation.isCancelled { throw CancellationError() }
            let identity = try WorkshopFileIdentity.read(file)
            guard !identity.isLink, policy.protectedReason(file) == nil else { throw WorkshopFileError.denied("包含链接或受保护文件，不能自动合并。") }
            digest.update(data: Data((String(file.path.dropFirst(url.path.count)) + ":\(identity.mode):").utf8))
            if identity.isDirectory { continue }
            guard identity.size <= 8_388_608, readBytes + Int(identity.size) <= 33_554_432 else { throw WorkshopFileError.denied("副本内容过大，需要手动比较。") }
            let handle = try FileHandle(forReadingFrom: file); defer { try? handle.close() }
            while let data = try handle.read(upToCount: 65536), !data.isEmpty {
                if cancellation.isCancelled { throw CancellationError() }
                readBytes += data.count; guard readBytes <= 33_554_432 else { throw WorkshopFileError.denied("比较大小超出限制。") }
                digest.update(data: data)
            }
            guard try WorkshopFileIdentity.read(file) == identity else { throw WorkshopFileError.denied("比较期间文件已改变。") }
        }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }
    static func photoSignature(_ url: URL) -> (hash: String, width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 30000, height <= 30000, width * height <= 120_000_000,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 128] as CFDictionary) else { return nil }
        var pixels = [UInt8](repeating: 0, count: 72)
        let success = pixels.withUnsafeMutableBytes { data -> Bool in
            guard let context = CGContext(data: data.baseAddress, width: 9, height: 8, bitsPerComponent: 8, bytesPerRow: 9,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: 9, height: 8)); return true
        }
        guard success else { return nil }
        var bits: UInt64 = 0
        for y in 0..<8 { for x in 0..<8 { bits = (bits << 1) | (pixels[y * 9 + x] > pixels[y * 9 + x + 1] ? 1 : 0) } }
        return (String(format: "%016llx", bits), width, height)
    }
}

struct WorkshopFileUseSnapshot: Sendable {
    let readable: Bool
    let openPaths: Set<String>
    func assertUnused(_ url: URL) throws {
        guard readable else { throw WorkshopFileError.denied("无法确认文件占用状态，已跳过。") }
        if openPaths.contains(where: { $0 == url.path || $0.hasPrefix(url.path + "/") }) { throw WorkshopFileError.denied("文件正在使用，已跳过。") }
    }
}

struct WorkshopFileOperation: Codable, Sendable, Identifiable {
    let id: String
    let date: String
    let kind: String
    let name: String
    let path: String
    let rootID: String
    let bytes: Int64
    var status: String
    var message: String
    var trashPath: String? = nil
    var trashIdentity: WorkshopFileIdentity? = nil
    var linkSource: String? = nil
    var linkIdentity: WorkshopFileIdentity? = nil
    var entryID: String? = nil
}

enum WorkshopFileOperations {
    static func apply(entry: WorkshopFileEntry, root: WorkshopFileRoot, mode: String, source: WorkshopFileEntry? = nil,
                      sourceRoot: WorkshopFileRoot? = nil, policy: WorkshopFilePolicy, use: WorkshopFileUseSnapshot,
                      cancellation: WorkshopFileCancellation, journal: (WorkshopFileOperation) throws -> Void,
                      allowModifiedRepository: Bool = false,
                      trash: ((URL) throws -> URL)? = nil) throws -> WorkshopFileOperation {
        try policy.validate(entry, root: root, allowLink: mode == "trash")
        // Check descendants again at mutation time; new credentials must not be removed through a parent.
        if entry.identity.isDirectory {
            var failure: Error?
            guard let iterator = FileManager.default.enumerator(at: entry.url, includingPropertiesForKeys: nil,
                errorHandler: { _, error in failure = error; return false }) else { throw WorkshopFileError.denied("无法核对目录内容。") }
            var count = 0
            for case let child as URL in iterator {
                count += 1
                guard count <= 100_000, !cancellation.isCancelled else { throw WorkshopFileError.denied("目录较大或操作已停止，请缩小范围。") }
                guard policy.protectedReason(child) == nil else { throw WorkshopFileError.denied("目录包含受保护文件，已跳过。") }
                if try WorkshopFileIdentity.read(child).isLink { continue }
            }
            if let failure { throw failure }
        }
        try use.assertUnused(entry.url)
        if entry.repository == true {
            let repository = repositoryStatus(entry.url)
            guard repository.known, !repository.dirty || allowModifiedRepository else {
                throw WorkshopFileError.denied(repository.known ? "工作树有未提交内容，需要额外核对。" : "工作树状态无法确认，已跳过。")
            }
        }
        guard !cancellation.isCancelled else { throw CancellationError() }
        guard ["trash", "remove", "link"].contains(mode) else { throw WorkshopFileError.denied("无效的文件操作。") }
        if mode == "link" {
            guard let source, let sourceRoot, source.id != entry.id else { throw WorkshopFileError.denied("需要不同的保留来源。") }
            try policy.validate(source, root: sourceRoot)
            try use.assertUnused(source.url)
            guard !WorkshopFilePolicy.inside(entry.url, source.url), !WorkshopFilePolicy.inside(source.url, entry.url),
                  try WorkshopFileScanner.fingerprint(entry.url, cancellation: cancellation, policy: policy)
                    == WorkshopFileScanner.fingerprint(source.url, cancellation: cancellation, policy: policy) else {
                throw WorkshopFileError.denied("副本内容不同或目录互相包含，不会合并。")
            }
        }
        var operation = WorkshopFileOperation(id: UUID().uuidString, date: ISO8601DateFormatter().string(from: .now),
            kind: mode, name: entry.name, path: entry.path, rootID: root.id, bytes: entry.bytes ?? 0,
            status: "pending", message: "准备处理")
        operation.entryID = entry.id
        // Durable intent is recorded before any filesystem change.
        try journal(operation)
        if mode == "remove" {
            try policy.validate(entry, root: root)
            try FileManager.default.removeItem(at: entry.url)
            operation.status = "success"; operation.message = "已永久删除"; try journal(operation); return operation
        }
        try policy.validate(entry, root: root, allowLink: mode == "trash")
        let trashed: URL
        if let trash { trashed = try trash(entry.url) }
        else {
            var resulting: NSURL?
            try FileManager.default.trashItem(at: entry.url, resultingItemURL: &resulting)
            guard let resulting else { throw WorkshopFileError.denied("系统未返回废纸篓位置，请在 Finder 中核对。") }
            trashed = resulting as URL
        }
        operation.trashPath = trashed.path
        operation.trashIdentity = try WorkshopFileIdentity.read(trashed)
        operation.message = "已移入废纸篓"; try journal(operation)
        if mode == "link", let source {
            do {
                if let sourceRoot { try policy.validate(source, root: sourceRoot) }
                guard !FileManager.default.fileExists(atPath: entry.path) else { throw WorkshopFileError.denied("原位置已出现新文件。") }
                try FileManager.default.createSymbolicLink(at: entry.url, withDestinationURL: source.url)
                operation.linkSource = source.path; operation.linkIdentity = try WorkshopFileIdentity.read(entry.url)
                operation.message = "相同副本已备份并改为软链接"
            } catch {
                if (try? WorkshopFileIdentity.read(entry.url)) == nil { try? FileManager.default.moveItem(at: trashed, to: entry.url) }
                operation.status = "failed"
                operation.message = (try? WorkshopFileIdentity.read(entry.url)) == entry.identity ? "合并未完成，原副本已回退。" : "合并未完成，请核对原位置与废纸篓备份。"
                try journal(operation); throw error
            }
        }
        operation.status = "success"; try journal(operation); return operation
    }

    static func restore(_ original: WorkshopFileOperation, root: WorkshopFileRoot, policy: WorkshopFilePolicy,
                        use: WorkshopFileUseSnapshot) throws -> WorkshopFileOperation {
        guard ["trash", "link"].contains(original.kind), original.status == "success", original.rootID == root.id,
              let trashPath = original.trashPath, let expected = original.trashIdentity,
              try WorkshopFileIdentity.read(URL(fileURLWithPath: trashPath)) == expected else {
            throw WorkshopFileError.denied("废纸篓文件已改变或不存在，不能恢复。")
        }
        let destination = URL(fileURLWithPath: original.path)
        guard policy.permitsRoot(root.url), WorkshopFilePolicy.inside(destination, root.url), destination.path != root.path,
              policy.protectedReason(destination) == nil else { throw WorkshopFileError.denied("原目录已撤回授权或受保护。") }
        try use.assertUnused(destination)
        var parent = destination.deletingLastPathComponent()
        while WorkshopFilePolicy.inside(parent, root.url) {
            guard try !WorkshopFileIdentity.read(parent).isLink else { throw WorkshopFileError.denied("原目录包含符号链接，不能恢复。") }
            if parent.path == root.path { break }; parent.deleteLastPathComponent()
        }
        if original.kind == "link" {
            guard let linkIdentity = original.linkIdentity, try WorkshopFileIdentity.read(destination) == linkIdentity,
                  let source = original.linkSource, try FileManager.default.destinationOfSymbolicLink(atPath: destination.path) == source else {
                throw WorkshopFileError.denied("当前链接已改变，不能覆盖。")
            }
            try FileManager.default.removeItem(at: destination)
            do { try FileManager.default.moveItem(atPath: trashPath, toPath: destination.path) }
            catch { try? FileManager.default.createSymbolicLink(atPath: destination.path, withDestinationPath: original.linkSource!); throw error }
        } else {
            guard (try? WorkshopFileIdentity.read(destination)) == nil else { throw WorkshopFileError.denied("原位置已有同名文件，恢复已停止，不会覆盖。") }
            try FileManager.default.moveItem(atPath: trashPath, toPath: destination.path)
        }
        var restored = original; restored.status = "restored"; restored.message = "已恢复到原位置"; return restored
    }

    static func repositoryStatus(_ url: URL) -> (known: Bool, dirty: Bool, text: String) {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["--no-optional-locks", "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-C", url.path, "status", "--porcelain", "--untracked-files=normal"]
        process.standardOutput = pipe; process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return (false, false, "Git 状态无法读取") }
        let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3, execute: watchdog)
        var data = Data()
        while let bytes = try? pipe.fileHandleForReading.read(upToCount: 8192), !bytes.isEmpty {
            data.append(bytes); if data.count > 131072 { process.terminate(); break }
        }
        process.waitUntilExit(); watchdog.cancel()
        guard process.terminationStatus == 0, data.count <= 131072 else { return (false, false, "Git 状态无法完整读取") }
        let text = String(decoding: data, as: UTF8.self)
        return (true, !text.isEmpty, String(text.prefix(8000)))
    }
}
