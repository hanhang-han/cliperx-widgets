import Foundation
import ImageIO
import UniformTypeIdentifiers

struct WorkshopImportedImage: Codable, Sendable {
    let ref: String
    let name: String
    let width: Int
    let height: Int
}

final class WorkshopImageBitmap: @unchecked Sendable {
    let image: CGImage
    init(_ image: CGImage) { self.image = image }
}

/// The native image view and resource smoke tests use this same playback loop.
/// A new view task starts at the first frame; hidden/reduced-motion content never schedules ticks.
@MainActor enum WorkshopImagePlayback {
    static func run(frameCount: Int, sequence: WorkshopImageSequence, visible: Bool, reduceMotion: Bool,
                    display: (Int) -> Void) async {
        guard frameCount > 0, frameCount == sequence.frames.count,
              (try? sequence.validate()) != nil, !Task.isCancelled else { return }
        var index = 0
        display(index)
        guard frameCount > 1, visible, !reduceMotion else { return }
        while !Task.isCancelled {
            if index == frameCount - 1, sequence.loop == false { return }
            do { try await Task.sleep(for: .milliseconds(sequence.frameMilliseconds)) }
            catch { return }
            guard !Task.isCancelled else { return }
            index = (index + 1) % frameCount
            display(index)
        }
    }
}

/// User-selected files become bounded, instance-owned JPEGs. Scripts receive only an opaque ID.
actor WorkshopImageLibrary {
    nonisolated let root: URL
    private let cache = NSCache<NSString, WorkshopImageBitmap>()
    private var cleanups: [UUID: Task<Void, Never>] = [:]

    init(root: URL) {
        self.root = root
        cache.totalCostLimit = 12 * 1024 * 1024
        cache.countLimit = 32
    }

    nonisolated func url(_ ref: String, instance: UUID, thumbnail: Bool = false) -> URL? {
        guard ref.hasPrefix("media:"), WorkshopImageReference.isValid(ref) else { return nil }
        return root.appendingPathComponent(instance.uuidString, isDirectory: true)
            .appendingPathComponent(String(ref.dropFirst(6)) + (thumbnail ? "-thumb.jpg" : ".jpg"))
    }

    func load(_ ref: String, instance: UUID, pixels: Int, embedded: String? = nil) -> WorkshopImageBitmap? {
        let size = min(1400, max(64, pixels))
        let key = "\(instance)/\(ref)/\(size)/\(embedded?.hashValue ?? 0)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let source: CGImageSource?
        if ref.hasPrefix("asset:"), let embedded, let data = try? WorkshopAppearance.imageData(embedded) {
            source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        } else if let url = url(ref, instance: instance, thumbnail: size <= 160) {
            source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        } else { source = nil }
        guard let source, let image = Self.thumbnail(source, pixels: size) else { return nil }
        let bitmap = WorkshopImageBitmap(image)
        cache.setObject(bitmap, forKey: key, cost: image.width * image.height * 4)
        return bitmap
    }

    /// Keep the intrinsic pixel grid: the photo thumbnailer may otherwise resample an atlas.
    func exactImage(_ ref: String, instance: UUID, embedded: String?) -> WorkshopImageBitmap? {
        let key = "\(instance)/\(ref)/exact/\(embedded?.hashValue ?? 0)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let source: CGImageSource?
        if ref.hasPrefix("asset:"), let embedded, let data = try? WorkshopAppearance.imageData(embedded) {
            source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        } else if let url = url(ref, instance: instance) {
            source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        } else { source = nil }
        guard let source,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...1400).contains(width), (1...1400).contains(height),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
        let bitmap = WorkshopImageBitmap(image)
        cache.setObject(bitmap, forKey: key, cost: width * height * 4)
        return bitmap
    }

    /// Crop once on the image actor. Playback never decodes, crops, or invokes JavaScript.
    func sequenceFrames(_ ref: String, instance: UUID, embedded: String?, sequence: WorkshopImageSequence) -> [WorkshopImageBitmap] {
        guard (try? sequence.validate()) != nil,
              let atlas = exactImage(ref, instance: instance, embedded: embedded)?.image,
              atlas.width % sequence.columns == 0, atlas.height % sequence.rows == 0 else { return [] }
        let width = atlas.width / sequence.columns, height = atlas.height / sequence.rows
        guard width > 0, height > 0 else { return [] }
        return sequence.frames.compactMap { index in
            atlas.cropping(to: CGRect(x: (index % sequence.columns) * width,
                                     y: (index / sequence.columns) * height, width: width, height: height))
                .map(WorkshopImageBitmap.init)
        }
    }

    func importPhoto(_ sourceURL: URL, instance: UUID) throws -> WorkshopImportedImage {
        let scoped = sourceURL.startAccessingSecurityScopedResource()
        defer { if scoped { sourceURL.stopAccessingSecurityScopedResource() } }
        let bytes = try sourceURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard bytes > 0, bytes <= 20 * 1024 * 1024 else { throw WorkshopError.invalid("请选择 20 MB 以内的 JPG 或 PNG 照片。") }
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source), [UTType.jpeg.identifier, UTType.png.identifier].contains(type as String),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 30000, height <= 30000, width * height <= 120_000_000,
              let image = Self.thumbnail(source, pixels: 1400) else { throw WorkshopError.invalid("照片无法读取，请选择有效的 JPG 或 PNG。") }
        let folder = root.appendingPathComponent(instance.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let used = try Self.storedBytes(in: folder)
        let data = try Self.jpeg(image, quality: 0.85)
        guard let smallSource = CGImageSourceCreateWithData(data as CFData, nil), let small = Self.thumbnail(smallSource, pixels: 160) else {
            throw WorkshopError.invalid("无法生成照片缩略图。")
        }
        let smallData = try Self.jpeg(small, quality: 0.8)
        guard data.count <= 2_097_152, used + data.count + smallData.count <= 100 * 1024 * 1024 else { throw WorkshopError.invalid("照片存储已满，请移除不需要的照片后重试，原有内容保持不变。") }
        let ref = "media:" + UUID().uuidString
        let fullURL = url(ref, instance: instance)!, thumbURL = url(ref, instance: instance, thumbnail: true)!
        do {
            try data.write(to: fullURL, options: .atomic)
            try smallData.write(to: thumbURL, options: .atomic)
        } catch {
            try? FileManager.default.removeItem(at: fullURL)
            try? FileManager.default.removeItem(at: thumbURL)
            throw error
        }
        return .init(ref: ref, name: String(sourceURL.lastPathComponent.prefix(120)), width: image.width, height: image.height)
    }

    /// Authorized file gateways may supply a thumbnail, never the original photo bytes to scripts.
    func importFileThumbnail(_ sourceURL: URL, instance: UUID, token: String) throws -> String {
        guard UUID(uuidString: token) != nil else { throw WorkshopError.invalid("缩略图标识无效。") }
        let ref = "media:" + token
        let folder = root.appendingPathComponent(instance.uuidString, isDirectory: true)
        let target = folder.appendingPathComponent(token + ".jpg")
        if FileManager.default.fileExists(atPath: target.path) { return ref }
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 30000, height <= 30000, width * height <= 120_000_000,
              let image = Self.thumbnail(source, pixels: 320) else { throw WorkshopError.invalid("照片缩略图无法读取。") }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let used = try Self.storedBytes(in: folder)
        let data = try Self.jpeg(image, quality: 0.78)
        guard used + data.count * 2 < 128 * 1024 * 1024 else { throw WorkshopError.invalid("组件缩略图缓存已满。") }
        try data.write(to: target, options: .atomic)
        try data.write(to: folder.appendingPathComponent(token + "-thumb.jpg"), options: .atomic)
        return ref
    }

    func scheduleCleanup(instance: UUID, keeping: Set<String>) {
        cleanups[instance]?.cancel()
        cleanups[instance] = Task { [self] in
            do { try await Task.sleep(for: .seconds(20)) } catch { return }
            self.cleanup(instance: instance, keeping: keeping)
        }
    }

    func cleanup(instance: UUID, keeping: Set<String>) {
        var retained = keeping
        // Read the latest committed state and recovery journal, rather than an old UI snapshot.
        for path in ["state/\(instance.uuidString).json", "pending-inputs/\(instance.uuidString).json"] {
            if let data = try? Data(contentsOf: root.deletingLastPathComponent().appendingPathComponent(path)) {
                retained.formUnion(Self.references(in: data))
            }
        }
        let folder = root.appendingPathComponent(instance.uuidString)
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            let key = file.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "-thumb", with: "")
            guard UUID(uuidString: key) != nil, !retained.contains("media:" + key),
                  let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  Date().timeIntervalSince(date) > 15 else { continue }
            try? FileManager.default.removeItem(at: file)
        }
        cleanups[instance] = nil
    }

    nonisolated static func references(in data: Data) -> Set<String> {
        guard let text = String(data: data, encoding: .utf8),
              let regex = try? NSRegularExpression(pattern: "media:[0-9a-fA-F-]{36}") else { return [] }
        return Set(regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range, in: text).map { String(text[$0]) }
        }.filter(WorkshopImageReference.isValid))
    }

    private static func storedBytes(in folder: URL) throws -> Int {
        do {
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])
            return try files.reduce(0) { total, file in
                guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size >= 0 else {
                    throw WorkshopError.invalid("照片存储暂时无法读取，请重试，原有内容保持不变。")
                }
                return total + size
            }
        } catch {
            throw WorkshopError.invalid("照片存储暂时无法读取，请重试，原有内容保持不变。")
        }
    }

    private static func thumbnail(_ source: CGImageSource, pixels: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: pixels,
            kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    private static func jpeg(_ image: CGImage, quality: Double) throws -> Data {
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw WorkshopError.invalid("无法保存照片。")
        }
        CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(output) else { throw WorkshopError.invalid("照片保存失败，原有内容保持不变。") }
        return data as Data
    }
}

