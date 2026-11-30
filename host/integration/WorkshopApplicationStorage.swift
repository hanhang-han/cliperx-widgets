import Foundation

/// Application data is independent from WorkshopStore's business state and ledger.
/// Every filesystem component below the host-selected root is host-generated.
actor WorkshopApplicationStorage {
    private typealias V = WorkshopApplicationValues
    static let maximumAttachmentBytes = 524288
    static let maximumStateBytes = 1044480
    private let directory: URL
    private var documents: [UUID: Document] = [:]
    private var budgets: [UUID: WorkshopApplicationIOBudget] = [:]

    private struct Record: Codable {
        let id: String
        var value: [String: WorkshopJSON]
        let createdAt: Date
        var updatedAt: Date
        var json: WorkshopJSON { .object(["id": .string(id), "value": .object(value),
            "createdAt": .string(ISO8601DateFormatter().string(from: createdAt)),
            "updatedAt": .string(ISO8601DateFormatter().string(from: updatedAt))]) }
    }
    private struct Document: Codable {
        var version = 1
        let instanceID: UUID
        var state: [String: WorkshopJSON] = [:]
        var collections: [String: [String: Record]] = [:]
    }
    private struct Attachment: Codable {
        var version = 1
        let instanceID: UUID
        let id: UUID
        let name: String
        let mimeType: String
        let size: Int
        var ref: String { "attachment:" + id.uuidString.lowercased() }
        var json: [String: WorkshopJSON] { ["ref": .string(ref), "name": .string(name), "mimeType": .string(mimeType), "size": V.number(size)] }
    }

    init(directory: URL) { self.directory = directory.resolvingSymlinksInPath().standardizedFileURL }

    func dispatch(instanceID: UUID, method: String, params: [String: WorkshopJSON]) async throws -> WorkshopJSON {
        if method == "resources.usage" { try V.keys(params, []); return try usage(instanceID: instanceID) }
        try begin(instanceID)
        let folder = try instanceFolder(instanceID)
        if method.hasPrefix("attachments.") { return try attachments(instanceID, folder: folder, method: method, params: params) }
        var document = try load(instanceID, folder: folder)
        switch method {
        case "state.get": try V.keys(params, []); return .object(document.state)
        case "state.set":
            try V.keys(params, ["value"])
            let state = try V.object(params["value"])
            try V.validate(.object(state), limit: Self.maximumStateBytes)
            document.state = state; try save(document, folder: folder)
            return .object(state)
        case "records.get", "records.remove":
            try V.keys(params, ["collection", "id"])
            let collection = try V.identifier(V.string(params, "collection")), id = try V.identifier(V.string(params, "id"))
            guard let record = document.collections[collection]?[id] else { return method == "records.get" ? .null : .object(["removed": .bool(false)]) }
            if method == "records.get" { return record.json }
            document.collections[collection]?[id] = nil
            if document.collections[collection]?.isEmpty == true { document.collections[collection] = nil }
            try save(document, folder: folder)
            return .object(["removed": .bool(true)])
        case "records.create", "records.update":
            try V.keys(params, ["collection", "id", "value", "patch"])
            let collection = try V.identifier(V.string(params, "collection"))
            let id = try V.identifier(V.string(params, "id", default: method == "records.create" ? UUID().uuidString.lowercased() : nil))
            let previous = document.collections[collection]?[id]
            var value: [String: WorkshopJSON]
            if method == "records.create" {
                guard previous == nil, params["patch"] == nil else { throw V.fail("conflict", "记录已存在或创建参数无效。") }
                value = try V.object(params["value"])
            } else {
                guard let previous else { throw V.fail("not_found", "记录不存在。") }
                guard (params["value"] == nil) != (params["patch"] == nil) else { throw V.fail("修改需要 value 或 patch 二选一。") }
                if let replacement = params["value"] { value = try V.object(replacement) }
                else { value = previous.value.merging(try V.object(params["patch"])) { _, new in new } }
            }
            try V.validate(.object(value), limit: 65536)
            let record = Record(id: id, value: value, createdAt: previous?.createdAt ?? .now, updatedAt: .now)
            document.collections[collection, default: [:]][id] = record
            try save(document, folder: folder)
            return record.json
        case "records.list":
            try V.keys(params, ["collection", "offset", "limit", "where", "sort"])
            let collection = try V.identifier(V.string(params, "collection"))
            let offset = try V.integer(params, "offset", default: 0, range: 0...10000)
            let limit = try V.integer(params, "limit", default: 50, range: 1...100)
            let filters = try params["where"].map { try V.object($0) } ?? [:]
            guard filters.count <= 16 else { throw V.fail("过滤条件最多十六项。") }
            for value in filters.values { _ = try V.scalarEqual(nil, value) }
            var rows = Array((document.collections[collection] ?? [:]).values)
            rows = try rows.filter { record in try filters.allSatisfy { try V.scalarEqual(record.value[$0.key], $0.value) } }
            let sort = try params["sort"].map { try V.object($0) } ?? [:]
            try V.keys(sort, ["field", "direction"])
            let field = try V.string(sort, "field", default: "createdAt"), direction = try V.string(sort, "direction", default: "asc")
            guard field.utf8.count <= 120, ["asc", "desc"].contains(direction) else { throw V.fail("排序字段或方向无效。") }
            rows.sort { a, b in
                let comparison = compare(sortValue(a, field: field), sortValue(b, field: field))
                if comparison == .orderedSame { return a.id < b.id }
                return direction == "asc" ? comparison == .orderedAscending : comparison == .orderedDescending
            }
            var selected: [WorkshopJSON] = [], pageBytes = 512
            for row in rows.dropFirst(min(offset, rows.count)).prefix(limit) {
                let value = row.json, size = try V.encode(value, limit: V.maximumReplyBytes).count + 1
                guard pageBytes + size <= V.maximumReplyBytes else { break }
                pageBytes += size; selected.append(value)
            }
            return .object(["items": .array(selected), "total": V.number(rows.count), "offset": V.number(offset),
                "limit": V.number(limit), "nextOffset": V.number(offset + selected.count), "hasMore": .bool(offset + selected.count < rows.count)])
        default: throw V.fail("unsupported_method", "当前存储服务不支持此方法。")
        }
    }

    func usage(instanceID: UUID) throws -> WorkshopJSON {
        try begin(instanceID)
        let folder = try instanceFolder(instanceID), document = try load(instanceID, folder: folder)
        let files = try attachmentEntries(instanceID, folder: folder)
        return .object(["stateBytes": V.number(try V.encode(document.state, limit: Self.maximumStateBytes).count),
            "recordBytes": V.number(try V.encode(document.collections, limit: 8388608).count),
            "recordCount": V.number(document.collections.values.reduce(0) { $0 + $1.count }),
            "collectionCount": V.number(document.collections.count), "attachmentBytes": V.number(files.reduce(0) { $0 + $1.1.size }),
            "attachmentCount": V.number(files.count), "io": budgets[instanceID]?.json ?? WorkshopApplicationIOBudget().json,
            "limits": .object(["stateBytes": V.number(Self.maximumStateBytes), "recordBytes": V.number(8388608), "recordCount": V.number(10000),
                "collections": V.number(32), "attachmentBytes": V.number(67108864), "singleAttachmentBytes": V.number(Self.maximumAttachmentBytes),
                "attachmentCount": V.number(256)])])
    }

    private func load(_ id: UUID, folder: URL) throws -> Document {
        let file = folder.appendingPathComponent("application.json")
        try checkFile(file)
        if let cached = documents[id] { return cached }
        guard FileManager.default.fileExists(atPath: file.path) else { return Document(instanceID: id) }
        do {
            let document = try JSONDecoder().decode(Document.self, from: read(file, limit: 10485760, instance: id))
            guard document.version == 1, document.instanceID == id else { throw V.fail("storage_unavailable", "小应用数据版本或实例不匹配，原数据已保留。") }
            try validate(document)
            documents[id] = document; return document
        } catch let error as WorkshopApplicationServiceError { throw error }
        catch { throw V.fail("storage_unavailable", "小应用数据无法读取，原文件已保留。") }
    }
    private func validate(_ document: Document) throws {
        guard document.collections.count <= 32, document.collections.values.reduce(0, { $0 + $1.count }) <= 10000 else { throw V.fail("quota_exceeded", "记录或集合数量已满。") }
        try V.validate(.object(document.state), limit: Self.maximumStateBytes)
        for (collection, records) in document.collections {
            _ = try V.identifier(collection)
            for (id, record) in records {
                _ = try V.identifier(id)
                guard record.id == id else { throw V.fail("storage_unavailable", "记录标识不匹配，原文件已保留。") }
                try V.validate(.object(record.value), limit: 65536)
            }
        }
        _ = try V.encode(document.collections, limit: 8388608)
    }
    private func save(_ document: Document, folder: URL) throws {
        try validate(document)
        let data = try V.encode(document, limit: 10485760)
        try write(data, file: folder.appendingPathComponent("application.json"), instance: document.instanceID)
        documents[document.instanceID] = document
    }

    private func attachments(_ instance: UUID, folder: URL, method: String, params: [String: WorkshopJSON]) throws -> WorkshopJSON {
        let attachmentFolder = folder.appendingPathComponent("attachments", isDirectory: true)
        try ensureDirectory(attachmentFolder)
        if method == "attachments.list" {
            try V.keys(params, ["offset", "limit"])
            let offset = try V.integer(params, "offset", default: 0, range: 0...256)
            let limit = try V.integer(params, "limit", default: 50, range: 1...100)
            let entries = try attachmentEntries(instance, folder: folder).map(\.1).sorted { $0.ref < $1.ref }
            let items = entries.dropFirst(min(offset, entries.count)).prefix(limit).map { WorkshopJSON.object($0.json) }
            return .object(["items": .array(items), "total": V.number(entries.count), "offset": V.number(offset),
                "limit": V.number(limit), "nextOffset": V.number(offset + items.count), "hasMore": .bool(offset + items.count < entries.count)])
        }
        if method == "attachments.write" {
            try V.keys(params, ["name", "mimeType", "base64", "ref"])
            let encoded = try V.string(params, "base64")
            guard encoded.utf8.count <= 699052, let bytes = Data(base64Encoded: encoded), bytes.count <= Self.maximumAttachmentBytes,
                  bytes.base64EncodedString() == encoded else { throw V.fail("quota_exceeded", "附件必须为 512 KiB 以内的有效 base64 内容。") }
            let name = try V.string(params, "name", default: "附件"), mime = try V.string(params, "mimeType", default: "application/octet-stream")
            guard !name.isEmpty, name.utf8.count <= 240, name != ".", name != "..",
                  !name.contains(where: { $0 == "/" || $0 == "\\" || $0.isNewline || $0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }),
                  mime.range(of: "^[A-Za-z0-9!#$&^_.+-]+/[A-Za-z0-9!#$&^_.+-]+$", options: .regularExpression) != nil, mime.utf8.count <= 120 else {
                throw V.fail("附件名称或内容类型无效。")
            }
            let requested = try params["ref"].map { value in try attachmentID(V.string(["ref": value], "ref")) }
            let id = requested ?? UUID(), target = attachmentFolder.appendingPathComponent(id.uuidString.lowercased() + ".blob")
            let entries = try attachmentEntries(instance, folder: folder)
            let old = entries.first { $0.1.id == id }
            guard requested == nil || old != nil else { throw V.fail("not_found", "附件不存在，不能覆盖其他引用。") }
            let total = entries.reduce(0) { $0 + $1.1.size } - (old?.1.size ?? 0) + bytes.count
            guard total <= 67108864, entries.count + (old == nil ? 1 : 0) <= 256 else { throw V.fail("quota_exceeded", "当前小应用的附件存储已满。") }
            let metadata = Attachment(instanceID: instance, id: id, name: name, mimeType: mime, size: bytes.count)
            let header = try V.encode(metadata, limit: 4096), length = UInt32(header.count)
            var data = Data([UInt8((length >> 24) & 255), UInt8((length >> 16) & 255), UInt8((length >> 8) & 255), UInt8(length & 255)])
            data.append(header); data.append(bytes)
            try write(data, file: target, instance: instance)
            return .object(metadata.json)
        }
        guard ["attachments.read", "attachments.remove"].contains(method) else { throw V.fail("unsupported_method", "附件方法无效。") }
        try V.keys(params, method == "attachments.read" ? ["ref", "offset", "length"] : ["ref"])
        let id = try attachmentID(V.string(params, "ref")), target = attachmentFolder.appendingPathComponent(id.uuidString.lowercased() + ".blob")
        try checkFile(target)
        guard FileManager.default.fileExists(atPath: target.path) else {
            if method == "attachments.remove" { return .object(["removed": .bool(false)]) }
            throw V.fail("not_found", "附件不存在。")
        }
        let data = try read(target, limit: Self.maximumAttachmentBytes + 4100, instance: instance)
        let (metadata, start) = try decodeAttachment(data, instance: instance, id: id)
        if method == "attachments.remove" {
            try Task.checkCancellation()
            try FileManager.default.removeItem(at: target); return .object(["removed": .bool(true)])
        }
        let offset = try V.integer(params, "offset", default: 0, range: 0...metadata.size)
        let length = try V.integer(params, "length", default: Self.maximumAttachmentBytes, range: 1...Self.maximumAttachmentBytes)
        let end = min(metadata.size, offset + length)
        var result = metadata.json
        result["base64"] = .string(data.subdata(in: (start + offset)..<(start + end)).base64EncodedString())
        result["offset"] = V.number(offset); result["total"] = V.number(metadata.size); result["hasMore"] = .bool(end < metadata.size)
        return .object(result)
    }
    private func attachmentID(_ reference: String) throws -> UUID {
        guard reference.hasPrefix("attachment:"), let id = UUID(uuidString: String(reference.dropFirst(11))) else { throw V.fail("附件引用无效。") }
        return id
    }
    private func decodeAttachment(_ data: Data, instance: UUID, id: UUID) throws -> (Attachment, Int) {
        guard data.count >= 4 else { throw V.fail("storage_unavailable", "附件格式损坏，原文件已保留。") }
        let length = data.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
        guard (1...4096).contains(length), data.count >= 4 + length else { throw V.fail("storage_unavailable", "附件头无效。") }
        let metadata = try JSONDecoder().decode(Attachment.self, from: data.subdata(in: 4..<(4 + length)))
        guard metadata.version == 1, metadata.instanceID == instance, metadata.id == id,
              (0...Self.maximumAttachmentBytes).contains(metadata.size), data.count == 4 + length + metadata.size else {
            throw V.fail("storage_unavailable", "附件实例、大小或内容不匹配。")
        }
        return (metadata, 4 + length)
    }
    private func attachmentHeader(_ file: URL, instance: UUID, id: UUID) throws -> Attachment {
        try checkFile(file)
        guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size >= 4, size <= Self.maximumAttachmentBytes + 4100 else {
            throw V.fail("storage_unavailable", "附件文件大小无效。")
        }
        let handle = try FileHandle(forReadingFrom: file); defer { try? handle.close() }
        func part(_ count: Int) throws -> Data {
            try budget(instance) { try $0.reserve(count) }
            var result = Data()
            while result.count < count, let chunk = try handle.read(upToCount: count - result.count), !chunk.isEmpty { result.append(chunk) }
            budget(instance) { $0.didRead(result.count) }
            guard result.count == count else { throw V.fail("storage_unavailable", "附件头读取不完整。") }
            return result
        }
        let length = try part(4).reduce(0) { ($0 << 8) | Int($1) }
        guard (1...4096).contains(length) else { throw V.fail("storage_unavailable", "附件头超过允许大小。") }
        let metadata = try JSONDecoder().decode(Attachment.self, from: part(length))
        guard metadata.version == 1, metadata.instanceID == instance, metadata.id == id,
              (0...Self.maximumAttachmentBytes).contains(metadata.size), size == 4 + length + metadata.size else {
            throw V.fail("storage_unavailable", "附件实例或大小不匹配。")
        }
        return metadata
    }
    private func attachmentEntries(_ instance: UUID, folder: URL) throws -> [(URL, Attachment)] {
        let path = folder.appendingPathComponent("attachments", isDirectory: true)
        try ensureDirectory(path)
        let files = try FileManager.default.contentsOfDirectory(at: path, includingPropertiesForKeys: [.fileSizeKey], options: .skipsHiddenFiles)
        guard files.count <= 256 else { throw V.fail("quota_exceeded", "附件数量超过上限。") }
        return try files.map { file in
            guard file.pathExtension == "blob", let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent) else {
                throw V.fail("storage_unavailable", "附件目录包含未知内容，未修改原文件。")
            }
            return (file, try attachmentHeader(file, instance: instance, id: id))
        }
    }

    private func begin(_ instance: UUID) throws {
        try Task.checkCancellation()
        guard budgets[instance] != nil || budgets.count < 256 else { throw V.fail("quota_exceeded", "小应用实例数量超过服务上限。") }
        try budget(instance) { try $0.begin() }
    }
    private func budget<T>(_ instance: UUID, _ work: (inout WorkshopApplicationIOBudget) throws -> T) rethrows -> T {
        var value = budgets[instance] ?? WorkshopApplicationIOBudget(); defer { budgets[instance] = value }
        return try work(&value)
    }
    private func instanceFolder(_ instance: UUID) throws -> URL {
        guard directory.isFileURL, directory.path != "/", directory.resolvingSymlinksInPath().path == directory.path else {
            throw V.fail("storage_unavailable", "小应用存储位置无效。")
        }
        try ensureDirectory(directory)
        let folder = directory.appendingPathComponent(instance.uuidString.lowercased(), isDirectory: true)
        try ensureDirectory(folder); return folder
    }
    private func ensureDirectory(_ url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path) {
            guard try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeDirectory else {
                throw V.fail("permission_denied", "小应用存储路径不能是链接或其他文件。")
            }
        } else { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
        guard url.resolvingSymlinksInPath().standardizedFileURL.path == url.standardizedFileURL.path else {
            throw V.fail("permission_denied", "小应用存储路径包含不允许的链接。")
        }
    }
    private func checkFile(_ file: URL) throws {
        if FileManager.default.fileExists(atPath: file.path) {
            guard try FileManager.default.attributesOfItem(atPath: file.path)[.type] as? FileAttributeType == .typeRegular else {
                throw V.fail("permission_denied", "小应用数据不能通过链接访问。")
            }
        }
    }
    private func read(_ file: URL, limit: Int, instance: UUID) throws -> Data {
        try checkFile(file)
        guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size >= 0, size <= limit else {
            throw V.fail("quota_exceeded", "小应用文件超过允许大小。")
        }
        try budget(instance) { try $0.reserve(size) }
        let handle = try FileHandle(forReadingFrom: file); defer { try? handle.close() }
        var data = Data()
        while data.count <= limit, let chunk = try handle.read(upToCount: min(1048576, limit + 1 - data.count)), !chunk.isEmpty { data.append(chunk) }
        budget(instance) { $0.didRead(data.count) }
        guard data.count <= limit, data.count == size else { throw V.fail("storage_unavailable", "小应用文件读取期间发生变化，原文件已保留。") }
        return data
    }
    private func write(_ data: Data, file: URL, instance: UUID) throws {
        try Task.checkCancellation()
        try checkFile(file); try ensureDirectory(file.deletingLastPathComponent())
        try budget(instance) { try $0.reserve(data.count) }
        let temporary = file.deletingLastPathComponent().appendingPathComponent(".write-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard FileManager.default.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw V.fail("storage_unavailable", "小应用数据无法保存，原文件保持不变。")
        }
        // Cancellation may arrive during encoding or temporary-file I/O.
        try Task.checkCancellation()
        if FileManager.default.fileExists(atPath: file.path) { _ = try FileManager.default.replaceItemAt(file, withItemAt: temporary, options: .usingNewMetadataOnly) }
        else { try FileManager.default.moveItem(at: temporary, to: file) }
        budget(instance) { $0.didWrite(data.count) }
    }
    private func sortValue(_ record: Record, field: String) -> WorkshopJSON? {
        switch field {
        case "id": return .string(record.id)
        case "createdAt": return .number(record.createdAt.timeIntervalSince1970)
        case "updatedAt": return .number(record.updatedAt.timeIntervalSince1970)
        default: return record.value[field.hasPrefix("value.") ? String(field.dropFirst(6)) : field]
        }
    }
    private func compare(_ a: WorkshopJSON?, _ b: WorkshopJSON?) -> ComparisonResult {
        switch (a, b) {
        case (.some(.number(let x)), .some(.number(let y))): return x == y ? .orderedSame : x < y ? .orderedAscending : .orderedDescending
        case (.some(.string(let x)), .some(.string(let y))): return x.compare(y, options: .literal)
        case (.some(.bool(let x)), .some(.bool(let y))): return x == y ? .orderedSame : x ? .orderedDescending : .orderedAscending
        case (nil, nil), (.some(.null), .some(.null)): return .orderedSame
        case (nil, _), (.some(.null), _): return .orderedAscending
        case (_, nil), (_, .some(.null)): return .orderedDescending
        default: return .orderedSame
        }
    }
}
