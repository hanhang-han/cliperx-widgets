import Foundation

struct WorkshopApplicationServiceError: LocalizedError, Sendable {
    let code: String
    let message: String
    var errorDescription: String? { message }
}

enum WorkshopApplicationValues {
    static let maximumReplyBytes = 1044480 // Leaves 4 KiB for the host RPC envelope.
    static func fail(_ message: String) -> WorkshopApplicationServiceError { fail("invalid_params", message) }
    static func fail(_ code: String, _ message: String) -> WorkshopApplicationServiceError {
        .init(code: code, message: message)
    }
    static func keys(_ params: [String: WorkshopJSON], _ allowed: Set<String>) throws {
        guard Set(params.keys).isSubset(of: allowed) else { throw fail("请求包含不支持的参数。") }
    }
    static func string(_ params: [String: WorkshopJSON], _ key: String, default fallback: String? = nil) throws -> String {
        if case .string(let value)? = params[key] { return value }
        if params[key] == nil, let fallback { return fallback }
        throw fail("参数 \(key) 必须为文字。")
    }
    static func object(_ value: WorkshopJSON?) throws -> [String: WorkshopJSON] {
        guard case .object(let result)? = value else { throw fail("参数必须为 JSON 对象。") }
        return result
    }
    static func integer(_ params: [String: WorkshopJSON], _ key: String, default fallback: Int, range: ClosedRange<Int>) throws -> Int {
        if params[key] == nil { return fallback }
        guard case .number(let value)? = params[key], value.isFinite, value.rounded() == value,
              value >= Double(range.lowerBound), value <= Double(range.upperBound) else { throw fail("参数 \(key) 超过允许范围。") }
        return Int(value)
    }
    static func identifier(_ value: String) throws -> String {
        guard value.range(of: "^[A-Za-z0-9][A-Za-z0-9_.-]{0,119}$", options: .regularExpression) != nil else {
            throw fail("集合、记录或连接标识无效。")
        }
        return value
    }
    static func encode<T: Encodable>(_ value: T, limit: Int) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(value)
        guard data.count <= limit else { throw fail("quota_exceeded", "内容超过小应用存储或传输额度。") }
        return data
    }
    static func validate(_ value: WorkshopJSON, limit: Int) throws {
        var nodes = 0
        func visit(_ value: WorkshopJSON, _ depth: Int) throws {
            nodes += 1
            guard depth <= 32, nodes <= 20000 else { throw fail("quota_exceeded", "JSON 内容层级或项目过多。") }
            switch value {
            case .object(let object): for child in object.values { try visit(child, depth + 1) }
            case .array(let array): for child in array { try visit(child, depth + 1) }
            case .number(let number): guard number.isFinite else { throw fail("JSON 数字必须是有限值。") }
            default: break
            }
        }
        try visit(value, 0); _ = try encode(value, limit: limit)
    }
    static func scalarEqual(_ left: WorkshopJSON?, _ right: WorkshopJSON) throws -> Bool {
        switch (left, right) {
        case (.some(.string(let a)), .string(let b)): return a == b
        case (.some(.number(let a)), .number(let b)): return a == b
        case (.some(.bool(let a)), .bool(let b)): return a == b
        case (.some(.null), .null): return true
        case (_, .array), (_, .object): throw fail("过滤条件只支持文字、数字、布尔和 null 的相等比较。")
        default: return false
        }
    }
    static func number(_ value: Int) -> WorkshopJSON { .number(Double(value)) }
}

/// Logical payload I/O and request attempts, not a claim about physical disk IOPS.
struct WorkshopApplicationIOBudget {
    private var began = Date()
    private var windowOperations = 0
    private var windowBytes = 0
    private(set) var operations = 0
    private(set) var readBytes = 0
    private(set) var writtenBytes = 0
    mutating func begin(now: Date = .now) throws {
        reset(now)
        guard windowOperations < 1000 else { throw WorkshopApplicationValues.fail("quota_exceeded", "小应用读写过于频繁，请稍后重试。") }
        windowOperations += 1; operations += 1
    }
    mutating func reserve(_ bytes: Int, now: Date = .now) throws {
        reset(now)
        guard bytes >= 0, bytes <= 256 * 1024 * 1024 - windowBytes else {
            throw WorkshopApplicationValues.fail("quota_exceeded", "小应用本分钟的读写流量已满。")
        }
        windowBytes += bytes
    }
    mutating func didRead(_ count: Int) { readBytes += count }
    mutating func didWrite(_ count: Int) { writtenBytes += count }
    private mutating func reset(_ now: Date) {
        if now.timeIntervalSince(began) >= 60 || now < began { began = now; windowOperations = 0; windowBytes = 0 }
    }
    var json: WorkshopJSON { .object(["operationAttempts": .number(Double(operations)), "readBytes": .number(Double(readBytes)),
        "writtenBytes": .number(Double(writtenBytes)), "operationsPerMinuteLimit": .number(1000),
        "ioBytesPerMinuteLimit": .number(268435456)]) }
}
