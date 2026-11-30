import Foundation

enum WorkshopError: LocalizedError {
    case invalid(String)
    var errorDescription: String? {
        switch self { case .invalid(let message): return message }
    }
}

struct WorkshopHTTPPermissions: Codable, Equatable, Sendable {
    var methods: [String] = ["GET"]
    var secrets: [String] = []
    private enum CodingKeys: String, CodingKey { case methods, secrets }
    init() {}
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        methods = try values.decodeIfPresent([String].self, forKey: .methods) ?? ["GET"]
        secrets = try values.decodeIfPresent([String].self, forKey: .secrets) ?? []
    }
}

struct WorkshopLocalSource: Codable, Equatable, Sendable {
    let id: String
    let label: String
    let types: [String]
    let maxBytes: Int?
}

struct WorkshopPermissions: Codable, Equatable, Sendable {
    var network: [String] = []
    var openURL = false
    var clipboardWrite = false
    var systemMetrics = false
    var contextPreparation = false
    var textProcessing = false
    var modelGeneration = false
    var aiUsage = false
    var collectionBasket = false
    var musicControl = false
    var agentConversations = false
    var providerConfiguration = false
    var powerManagement = false
    var fileRead = false
    var fileWrite = false
    var keyboardUsage = false
    var imageImport = false
    var notifications = false
    var fileAccess = false
    var fileManagement = false
    var filePermanentDelete = false
    var processControl = false
    var metrics: [String] = []
    var calendar: [String] = []
    var reminders: [String] = []
    var clipboardRead: [String] = []
    var localData = false
    var actions: [String] = []
    var shortcuts = false
    var networkInfo = false
    var processSummary = false
    var deviceInfo = false
    var frontmostApp = false
    var http: WorkshopHTTPPermissions? = nil
    var nativeEngines: [String] = []

    private enum CodingKeys: String, CodingKey { case network, openURL, clipboardWrite, systemMetrics, contextPreparation, textProcessing, modelGeneration, aiUsage, collectionBasket, musicControl, agentConversations, providerConfiguration, powerManagement, fileRead, fileWrite, keyboardUsage, imageImport, notifications, fileAccess, fileManagement, filePermanentDelete, processControl, metrics, calendar, reminders, clipboardRead, localData, actions, shortcuts, networkInfo, processSummary, deviceInfo, frontmostApp, http, nativeEngines }
    init() {}
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        network = try values.decodeIfPresent([String].self, forKey: .network) ?? []
        openURL = try values.decodeIfPresent(Bool.self, forKey: .openURL) ?? false
        clipboardWrite = try values.decodeIfPresent(Bool.self, forKey: .clipboardWrite) ?? false
        systemMetrics = try values.decodeIfPresent(Bool.self, forKey: .systemMetrics) ?? false
        contextPreparation = try values.decodeIfPresent(Bool.self, forKey: .contextPreparation) ?? false
        textProcessing = try values.decodeIfPresent(Bool.self, forKey: .textProcessing) ?? false
        modelGeneration = try values.decodeIfPresent(Bool.self, forKey: .modelGeneration) ?? false
        aiUsage = try values.decodeIfPresent(Bool.self, forKey: .aiUsage) ?? false
        collectionBasket = try values.decodeIfPresent(Bool.self, forKey: .collectionBasket) ?? false
        musicControl = try values.decodeIfPresent(Bool.self, forKey: .musicControl) ?? false
        agentConversations = try values.decodeIfPresent(Bool.self, forKey: .agentConversations) ?? false
        providerConfiguration = try values.decodeIfPresent(Bool.self, forKey: .providerConfiguration) ?? false
        powerManagement = try values.decodeIfPresent(Bool.self, forKey: .powerManagement) ?? false
        fileRead = try values.decodeIfPresent(Bool.self, forKey: .fileRead) ?? false
        fileWrite = try values.decodeIfPresent(Bool.self, forKey: .fileWrite) ?? false
        keyboardUsage = try values.decodeIfPresent(Bool.self, forKey: .keyboardUsage) ?? false
        imageImport = try values.decodeIfPresent(Bool.self, forKey: .imageImport) ?? false
        notifications = try values.decodeIfPresent(Bool.self, forKey: .notifications) ?? false
        fileAccess = try values.decodeIfPresent(Bool.self, forKey: .fileAccess) ?? false
        fileManagement = try values.decodeIfPresent(Bool.self, forKey: .fileManagement) ?? false
        filePermanentDelete = try values.decodeIfPresent(Bool.self, forKey: .filePermanentDelete) ?? false
        processControl = try values.decodeIfPresent(Bool.self, forKey: .processControl) ?? false
        metrics = try values.decodeIfPresent([String].self, forKey: .metrics) ?? []
        calendar = try values.decodeIfPresent([String].self, forKey: .calendar) ?? []
        reminders = try values.decodeIfPresent([String].self, forKey: .reminders) ?? []
        clipboardRead = try values.decodeIfPresent([String].self, forKey: .clipboardRead) ?? []
        localData = try values.decodeIfPresent(Bool.self, forKey: .localData) ?? false
        actions = try values.decodeIfPresent([String].self, forKey: .actions) ?? []
        shortcuts = try values.decodeIfPresent(Bool.self, forKey: .shortcuts) ?? false
        networkInfo = try values.decodeIfPresent(Bool.self, forKey: .networkInfo) ?? false
        processSummary = try values.decodeIfPresent(Bool.self, forKey: .processSummary) ?? false
        deviceInfo = try values.decodeIfPresent(Bool.self, forKey: .deviceInfo) ?? false
        frontmostApp = try values.decodeIfPresent(Bool.self, forKey: .frontmostApp) ?? false
        http = try values.decodeIfPresent(WorkshopHTTPPermissions.self, forKey: .http)
        nativeEngines = try values.decodeIfPresent([String].self, forKey: .nativeEngines) ?? []
    }

    var summary: String {
        var parts = network.isEmpty ? [] : ["访问 " + network.joined(separator: "、")]
        if openURL { parts.append("点击后打开网页") }
        if clipboardWrite { parts.append("点击后写入剪贴板") }
        if systemMetrics { parts.append("读取系统性能数据") }
        if contextPreparation { parts.append("打开原生上下文选材，读取选材数量与估算用量") }
        if textProcessing { parts.append("打开原生文字处理，模型与发送内容由用户选择") }
        if modelGeneration { parts.append("仅在点击生成时，将组件明确提交的内容交给选定的 AI 来源；联网来源会远端处理，不附加其他资料或任务历史") }
        if aiUsage { parts.append("通过本机 CodexBar 读取标准化用量与重置时间") }
        if collectionBasket { parts.append("打开原生收集篮，读取条数和自动收集状态") }
        if keyboardUsage { parts.append("读取本机按天汇总的按键次数；用户操作后可启用、暂停或恢复统计，需要 macOS 输入监控授权") }
        if fileRead { parts.append("通过系统对话框导入文字文件") }
        if fileWrite { parts.append("通过系统对话框导出文字文件") }
        if imageImport { parts.append("通过系统对话框选择照片，将缩图保存在当前组件的本机数据中") }
        if notifications { parts.append("经系统授权后，在本组件已授权的事件发生时发送本地提醒") }
        if !nativeEngines.isEmpty { parts.append("调用原生引擎（" + nativeEngines.joined(separator: "、") + "），扫描本机用户目录与应用；范围不限于文件选择器目录") }
        if fileAccess { parts.append("读取用户通过系统选择器授权的目录、文件元数据与缩略图") }
        if fileManagement { parts.append("用户核对后将授权文件移入废纸篓、恢复或合并相同副本") }
        if filePermanentDelete { parts.append("仅在每次原生确认后永久删除所选文件，无法恢复") }
        if processControl { parts.append("核对进程身份与授权项目目录后，可由用户手动结束后台进程") }
        if musicControl { parts.append("查看 Apple Music 或 Spotify 状态并在点击后控制播放") }
        if agentConversations { parts.append("查看 Agent 任务摘要并打开系统工作区") }
        if providerConfiguration { parts.append("通过原生界面管理服务商凭据，点击切换时备份并修改编程工具的本机配置") }
        if powerManagement { parts.append("监测本机 Codex 执行状态并保持唤醒，点击后可授权安装合盖运行辅助程序") }
        if !metrics.isEmpty { parts.append("读取系统指标：" + metrics.joined(separator: "、")) }
        if !calendar.isEmpty { parts.append("读取日历（只读）：" + calendar.joined(separator: "、")) }
        if !reminders.isEmpty { parts.append("读取提醒事项（只读）") }
        if !clipboardRead.isEmpty { parts.append("读取剪贴板摘要：" + clipboardRead.joined(separator: "、")) }
        if localData { parts.append("读取用户通过系统选择器授权的本地文件内容") }
        if !actions.isEmpty { parts.append("执行系统动作：" + actions.joined(separator: "、")) }
        if shortcuts { parts.append("运行用户选定并授权的快捷指令") }
        if networkInfo { parts.append("读取本机网络接口与 VPN 状态") }
        if processSummary { parts.append("读取前几个进程的 CPU 与内存摘要") }
        if deviceInfo { parts.append("读取显示器与音频输出设备列表") }
        if frontmostApp { parts.append("读取当前前台 App 名称") }
        if let http { parts.append("通过宿主代理发起 HTTP " + http.methods.joined(separator: "/") + " 请求" + (http.secrets.isEmpty ? "" : "，使用 Keychain 密钥")) }
        return parts.isEmpty ? "本地计算与组件独立存储" : parts.joined(separator: "\n")
    }
}

/// A package selects host renderers through stable, permission-checked identifiers.
struct WorkshopPresentation: Codable, Equatable, Sendable {
    let card: String
    let workspace: String?
    let metric: String?
    let multipleInstances: Bool?
    var compactCountdown: Bool? = nil
    var popover: Bool? = nil
    var popoverWidth: Double? = nil
    var popoverHeight: Double? = nil
    var workspaceHeight: Double? = nil
    var islandActivity: Bool? = nil

    func validate(permissions: WorkshopPermissions) throws {
        if let workspaceHeight {
            guard workspace == "app", workspaceHeight.isFinite, (300...600).contains(workspaceHeight) else { throw WorkshopError.invalid("工作区高度无效。") }
        }
        switch card {
        case "standard": break
        case "metric":
            guard let metric, ["cpu", "memory", "network", "battery", "disk", "clock"].contains(metric),
                  metric == "clock" || permissions.systemMetrics else {
                throw WorkshopError.invalid("指标卡需要有效指标和系统数据权限。")
            }
        case "music":
            guard permissions.musicControl else { throw WorkshopError.invalid("音乐卡需要播放控制权限。") }
        case "todo":
            guard workspace == "todo" else { throw WorkshopError.invalid("待办卡需要对应工作区。") }
        case "ccswitch":
            guard permissions.providerConfiguration, workspace == nil else { throw WorkshopError.invalid("CC Switch 卡需要本机服务商配置权限。") }
        case "agent":
            guard permissions.agentConversations, workspace == "agent" else { throw WorkshopError.invalid("Agent 卡需要对应权限和工作区。") }
        case "basket":
            guard permissions.collectionBasket, workspace == "basket" else { throw WorkshopError.invalid("收集篮卡需要对应权限和工作区。") }
        default: throw WorkshopError.invalid("当前宿主不支持这个卡片渲染器。")
        }
        if let workspace {
            let allowed: [String: Bool] = ["context": permissions.contextPreparation, "text": permissions.textProcessing,
                                          "basket": permissions.collectionBasket, "agent": permissions.agentConversations, "tool": card == "standard", "app": card == "standard",
                                          "music": card == "music" && permissions.musicControl, "todo": card == "todo"]
            guard allowed[workspace] == true else { throw WorkshopError.invalid("工作区类型或对应权限无效。") }
        }
    }
}

struct WorkshopSetting: Codable, Equatable, Identifiable, Sendable {
    let key: String
    let title: String
    let defaultValue: String
    var required: Bool? = nil
    var type: String? = nil
    var options: [WorkshopFieldOption]? = nil
    var min: Double? = nil
    var max: Double? = nil
    var placeholder: String? = nil
    var id: String { key }
    var fieldType: String { type ?? "text" }
    private enum CodingKeys: String, CodingKey { case key, title, required, type, options, min, max, placeholder; case defaultValue = "default" }

    func validate(apiVersion: Int) throws {
        guard ["text", "multiline", "number", "select", "toggle", "secret"].contains(fieldType),
              apiVersion >= 5 || type == nil && options == nil && min == nil && max == nil,
              apiVersion >= 13 || fieldType != "secret",
              fieldType != "secret" || defaultValue.isEmpty && required != true,
              (placeholder?.count ?? 0) <= 120 else { throw WorkshopError.invalid("字段类型或 API 版本无效。") }
        guard min == nil || fieldType == "number" && min!.isFinite,
              max == nil || fieldType == "number" && max!.isFinite,
              min == nil || max == nil || min! <= max! else { throw WorkshopError.invalid("数字字段范围无效。") }
        if fieldType == "select" {
            guard let options, !options.isEmpty, options.count <= 20,
                  Set(options.map(\.value)).count == options.count,
                  options.allSatisfy({ !$0.value.isEmpty && $0.value.count <= 500 && !$0.title.isEmpty && $0.title.count <= 60 }) else {
                throw WorkshopError.invalid("选择字段的选项无效。")
            }
        } else if options != nil { throw WorkshopError.invalid("只有选择字段可以声明选项。") }
        try validateValue(defaultValue, requireValue: false)
    }

    func validateValue(_ value: String, requireValue: Bool = true) throws {
        guard value.count <= (fieldType == "secret" ? 4096 : 500) else { throw WorkshopError.invalid("\(title)内容过长。") }
        if fieldType == "secret" { return }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if requireValue && required == true && trimmed.isEmpty { throw WorkshopError.invalid("请填写\(title)。") }
        if value.isEmpty && (!requireValue || required != true) { return }
        if fieldType == "toggle", !["true", "false"].contains(value) { throw WorkshopError.invalid("\(title)必须是开关值。") }
        if fieldType == "select", options?.contains(where: { $0.value == value }) != true { throw WorkshopError.invalid("请选择有效的\(title)。") }
        if fieldType == "number" {
            guard trimmed.range(of: #"^[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?$"#, options: .regularExpression) != nil,
                  let number = Double(trimmed), number.isFinite,
                  min == nil || number >= min!, max == nil || number <= max! else { throw WorkshopError.invalid("\(title)超出数字范围。") }
        }
    }
}
struct WorkshopFieldOption: Codable, Equatable, Sendable {
    let value: String
    let title: String
}
typealias WorkshopTaskParameter = WorkshopSetting

struct WorkshopHTTPSource: Codable, Equatable, Sendable {
    let url: String
    var method: String? = nil
    var headers: [String: String]? = nil
    var body: String? = nil
}

struct WorkshopTaskInput: Codable, Equatable, Sendable {
    let types: [String]
    let minItems: Int
    let maxItems: Int
}

struct WorkshopTaskOutput: Codable, Equatable, Sendable {
    let format: String
}

struct WorkshopTaskDefinition: Codable, Equatable, Sendable {
    var execution: String? = nil
    let input: WorkshopTaskInput
    let parameters: [WorkshopTaskParameter]
    let prompt: String
    let output: WorkshopTaskOutput

    func validate(apiVersion: Int = 5) throws {
        guard execution == nil || ["codex", "model"].contains(execution),
              apiVersion >= 5 || execution == nil,
              execution != "model" || input.types.allSatisfy({ $0 == "text" }) else { throw WorkshopError.invalid("模型任务需要 API 5，图片任务请使用 Codex 执行端。") }
        guard !input.types.isEmpty, input.types.count <= 2,
              Set(input.types).count == input.types.count,
              input.types.allSatisfy({ ["text", "image"].contains($0) }),
              input.minItems >= 0, input.maxItems >= input.minItems, input.maxItems <= 20 else {
            throw WorkshopError.invalid("AI 任务的输入类型或数量无效。")
        }
        guard parameters.count <= 8, Set(parameters.map(\.key)).count == parameters.count,
              parameters.allSatisfy({ WorkshopManifest.validKey($0.key) && !$0.title.isEmpty && $0.title.count <= 60 && $0.defaultValue.count <= 500 && $0.fieldType != "secret" }) else {
            throw WorkshopError.invalid("AI 任务参数无效或重复。")
        }
        for parameter in parameters { try parameter.validate(apiVersion: apiVersion) }
        guard !prompt.isEmpty, prompt.count <= 12000, output.format == "markdown" else {
            throw WorkshopError.invalid("AI 任务指令或结果格式无效。")
        }
        let expression = try NSRegularExpression(pattern: #"\{\{([^{}]+)\}\}"#)
        let matches = expression.matches(in: prompt, range: NSRange(prompt.startIndex..., in: prompt))
        let names = Set(parameters.map { "parameters." + $0.key }).union(["question"])
        guard matches.allSatisfy({ match in
            guard let range = Range(match.range(at: 1), in: prompt) else { return false }
            return names.contains(String(prompt[range]))
        }), !expression.stringByReplacingMatches(in: prompt, range: NSRange(prompt.startIndex..., in: prompt), withTemplate: "").contains("{{") else {
            throw WorkshopError.invalid("AI 任务指令包含未声明的模板变量。")
        }
    }

    func render(parameters values: [String: String], question: String) throws -> String {
        try validate()
        var substitutions = ["question": question]
        for parameter in parameters {
            let value = values[parameter.key] ?? parameter.defaultValue
            guard value.count <= 500 else { throw WorkshopError.invalid("\(parameter.title)最多 500 字。") }
            guard parameter.required != true || !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw WorkshopError.invalid("请填写\(parameter.title)。")
            }
            try parameter.validateValue(value)
            substitutions["parameters." + parameter.key] = value
        }
        let expression = try NSRegularExpression(pattern: #"\{\{([^{}]+)\}\}"#)
        let matches = expression.matches(in: prompt, range: NSRange(prompt.startIndex..., in: prompt))
        var rendered = prompt
        // Replace original spans backwards so user values remain literal and never become another template.
        for match in matches.reversed() {
            guard let keyRange = Range(match.range(at: 1), in: prompt), let range = Range(match.range, in: rendered) else { continue }
            rendered.replaceSubrange(range, with: substitutions[String(prompt[keyRange])] ?? "")
        }
        if !prompt.contains("{{question}}"), !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rendered += "\n\n用户补充\n" + question
        }
        return rendered
    }
}

/// API 6 appearance is shared by package defaults and local instance overrides.
enum WorkshopAppearance {
    static let choices: [String: [String]] = [
        "iconSource": ["symbol", "image"], "background": ["theme", "solid", "gradient", "image"], "foreground": ["automatic", "light", "dark"],
        "font": ["system", "rounded", "serif", "monospaced"], "textSize": ["small", "medium", "large"],
        "weight": ["regular", "medium", "semibold", "bold"], "layout": ["standard", "centered", "value"],
        "animation": ["none", "numeric", "pulse"]]
    static func validate(_ value: [String: String]) throws {
        let keys = Set(choices.keys).union(["icon", "iconImage", "backgroundImage", "color", "secondaryColor", "backgroundOpacity"])
        guard Set(value.keys).isSubset(of: keys) else { throw WorkshopError.invalid("包含未知外观字段。") }
        for (key, options) in choices {
            if let setting = value[key], !options.contains(setting) { throw WorkshopError.invalid("外观选项无效：" + key) }
        }
        if let opacity = value["backgroundOpacity"], opacity.range(of: #"^(?:0(?:\.[0-9]+)?|1(?:\.0+)?)$"#, options: .regularExpression) == nil {
            throw WorkshopError.invalid("背景透明度应为 0 到 1。")
        }
        if let icon = value["icon"], icon.isEmpty || icon.count > 80 { throw WorkshopError.invalid("图标名称无效。") }
        for key in ["color", "secondaryColor"] {
            if let color = value[key], color.range(of: #"^#[0-9a-fA-F]{6}$"#, options: .regularExpression) == nil {
                throw WorkshopError.invalid("颜色应为 #RRGGBB。")
            }
        }
        for key in ["iconImage", "backgroundImage"] {
            if let image = value[key] {
                if image.hasPrefix("asset:") {
                    guard WorkshopManifest.validKey(String(image.dropFirst(6))) else { throw WorkshopError.invalid("资源名称无效。") }
                } else { _ = try imageData(image) }
            }
        }
        guard value["background"] != "image" || value["backgroundImage"] != nil else { throw WorkshopError.invalid("请选择背景图片。") }
    }
    static func imageData(_ value: String) throws -> Data {
        let png = value.hasPrefix("data:image/png;base64,")
        let prefix = png ? "data:image/png;base64," : "data:image/jpeg;base64,"
        guard value.utf8.count <= 699100, value.hasPrefix(prefix),
              let data = Data(base64Encoded: String(value.dropFirst(prefix.count))),
              !data.isEmpty, data.count <= 524288,
              data.base64EncodedString() == String(value.dropFirst(prefix.count)) else {
            throw WorkshopError.invalid("图片必须为 512 KB 以内的 PNG 或 JPEG。")
        }
        let valid = png ? data.count >= 24 && Array(data.prefix(8)) == [137,80,78,71,13,10,26,10]
            : data.count >= 4 && Array(data.prefix(3)) == [255,216,255]
        guard valid else { throw WorkshopError.invalid("图片内容与格式不匹配。") }
        return data
    }
    static func validateAssets(_ assets: [String: String], manifest: WorkshopManifest) throws {
        guard assets.count <= 8, assets.isEmpty || manifest.apiVersion >= 6 else { throw WorkshopError.invalid("图片资源需要 API 6，最多八个。") }
        var total = 0
        for (key, image) in assets {
            guard WorkshopManifest.validKey(key) else { throw WorkshopError.invalid("资源名称无效。") }
            total += try imageData(image).count
        }
        guard total <= 1048576 else { throw WorkshopError.invalid("图片资源总大小超过 1 MB。") }
        for key in ["iconImage", "backgroundImage"] {
            if let reference = manifest.appearance?[key], reference.hasPrefix("asset:"), assets[String(reference.dropFirst(6))] == nil {
                throw WorkshopError.invalid("组件缺少外观图片资源。")
            }
        }
    }
}

/// API 17 uses a closed, primitive record schema, not arbitrary JSON Schema.
struct WorkshopPlatformRecordProperty: Codable, Equatable, Sendable {
    let type: String
    var maxLength: Int? = nil
    var minimum: Double? = nil
    var maximum: Double? = nil
    func validate() throws {
        guard ["string", "number", "integer", "boolean"].contains(type),
              maxLength.map({ type == "string" && (1...32768).contains($0) }) ?? true,
              minimum.map({ ["number", "integer"].contains(type) && $0.isFinite }) ?? true,
              maximum.map({ ["number", "integer"].contains(type) && $0.isFinite }) ?? true,
              minimum == nil || maximum == nil || minimum! <= maximum! else { throw WorkshopError.invalid("记录字段类型或边界无效。") }
    }
}
struct WorkshopPlatformRecordSchema: Codable, Equatable, Sendable {
    let type: String
    let properties: [String: WorkshopPlatformRecordProperty]
    var required: [String]? = nil
    let additionalProperties: Bool
    static func decode(_ data: Data) throws -> Self {
        guard data.count <= 65536 else { throw WorkshopError.invalid("记录 Schema 过长。") }
        let schema = try JSONDecoder().decode(Self.self, from: data)
        try schema.validate(); return schema
    }
    func validate() throws {
        let keys = required ?? []
        guard type == "object", !additionalProperties, !properties.isEmpty, properties.count <= 32,
              properties.keys.allSatisfy(WorkshopManifest.validKey), keys.count <= 32,
              Set(keys).count == keys.count, keys.allSatisfy({ properties[$0] != nil }) else { throw WorkshopError.invalid("记录需要有界、封闭的对象 Schema。") }
        for field in properties.values { try field.validate() }
    }
    func validateRecord(_ data: Data) throws {
        try validate()
        guard data.count <= 65536 else { throw WorkshopError.invalid("单条记录超过 64 KiB。") }
        let record = try JSONDecoder().decode([String: WorkshopJSON].self, from: data)
        guard record.keys.allSatisfy({ properties[$0] != nil }), (required ?? []).allSatisfy({ record[$0] != nil }) else { throw WorkshopError.invalid("记录缺少必填字段或包含未声明字段。") }
        for (key, value) in record {
            let field = properties[key]!
            switch (field.type, value) {
            case ("string", .string(let text)):
                guard text.unicodeScalars.count <= (field.maxLength ?? 32768) else { throw WorkshopError.invalid("记录文字超过字段上限。") }
            case ("boolean", .bool): break
            case ("number", .number(let number)), ("integer", .number(let number)):
                guard number.isFinite, field.type != "integer" || number.rounded(.towardZero) == number && abs(number) <= 9_007_199_254_740_991,
                      field.minimum.map({ number >= $0 }) ?? true, field.maximum.map({ number <= $0 }) ?? true else { throw WorkshopError.invalid("记录数值超过字段边界。") }
            default: throw WorkshopError.invalid("记录字段类型不匹配。")
            }
        }
    }
}
struct WorkshopPlatformDataset: Codable, Equatable, Sendable {
    let id: String
    var title: String? = nil
    let recordSchema: WorkshopPlatformRecordSchema
    let maxRecords: Int
}
struct WorkshopPlatformOperation: Codable, Equatable, Sendable {
    let id: String
    var title: String? = nil
    let eventID: String
    let origins: [String]
    let effects: [String]
    var localExecutionTaskID: String? = nil
    var modelGeneration: Bool { effects.contains("model.request") }
}
struct WorkshopPlatformSchedule: Codable, Equatable, Sendable {
    let id: String
    var title: String? = nil
    let operationID: String
    let hour: Int
    let minute: Int
    let timeZone: String
}
struct WorkshopLocalExecutionTask: Codable, Equatable, Sendable {
    let id: String
    var title: String? = nil
    let arguments: [String]
    var stdin: String? = nil
    let timeoutSeconds: Int
    let maxOutputBytes: Int
}
struct WorkshopPlatformDefinition: Codable, Equatable, Sendable {
    var datasets: [WorkshopPlatformDataset]? = nil
    let operations: [WorkshopPlatformOperation]
    var schedules: [WorkshopPlatformSchedule]? = nil
    var localExecution: [WorkshopLocalExecutionTask]? = nil
    static let origins: Set<String> = ["user", "schedule", "agent", "ingress"]
    static let eventOrigins: Set<String> = ["schedule", "agent", "ingress", "job"]
    static let effectTypes: Set<String> = ["model.request", "exec.request", "openURL", "clipboard.write", "file.save", "file.open", "image.open", "keyboard.authorize", "keyboard.setPaused", "keyboard.retry", "surface.close", "surface.open", "notification.authorize", "notification.post", "tool.open", "context.prepare", "text.process", "aiUsage.refresh", "basket.open", "music.playPause", "music.previous", "music.next", "agent.open", "power.setMode", "power.toggleLid", "system.volume", "system.brightness", "system.mute", "system.darkMode", "system.openApp", "shortcut.run", "settings.open", "files.engine", "files.authorize", "files.revoke", "files.scan", "files.cancel", "files.query", "files.apply", "files.restore", "files.reveal", "files.inspect", "files.system", "files.terminate"]
    func validate(manifest: WorkshopManifest) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        guard manifest.apiVersion >= 17, manifest.cardRenderer == "standard", manifest.presentation?.workspace == "app",
              !operations.isEmpty, operations.count <= 32, (datasets?.count ?? 0) <= 8,
              (schedules?.count ?? 0) <= 16, (localExecution?.count ?? 0) <= 8,
              try encoder.encode(self).count <= 65536 else { throw WorkshopError.invalid("平台声明需要 API17 标准工作区并遵守数量上限。") }
        func identities(_ values: [(String, String?)]) throws {
            guard Set(values.map(\.0)).count == values.count, values.allSatisfy({ WorkshopSurfaceNode.validID($0.0) && ($0.1.map({ !$0.isEmpty && $0.count <= 80 }) ?? true) }) else { throw WorkshopError.invalid("平台声明 ID 或标题无效。") }
        }
        try identities(operations.map { ($0.id, $0.title) }); try identities((datasets ?? []).map { ($0.id, $0.title) })
        try identities((schedules ?? []).map { ($0.id, $0.title) }); try identities((localExecution ?? []).map { ($0.id, $0.title) })
        for dataset in datasets ?? [] {
            guard (1...10000).contains(dataset.maxRecords) else { throw WorkshopError.invalid("数据集记录数上限无效。") }
            try dataset.recordSchema.validate()
        }
        for task in localExecution ?? [] {
            guard task.arguments.count <= 32, task.arguments.allSatisfy({ $0.utf8.count <= 1024 && !$0.contains("\0") }),
                  (task.stdin?.utf8.count ?? 0) <= 65536, !(task.stdin?.contains("\0") ?? false),
                  (1...60).contains(task.timeoutSeconds), (1024...1048576).contains(task.maxOutputBytes) else { throw WorkshopError.invalid("固定本地任务参数或额度无效。") }
        }
        for operation in operations {
            guard WorkshopManifest.validKey(operation.eventID), !operation.origins.isEmpty, operation.origins.count <= 4,
                  Set(operation.origins).count == operation.origins.count, operation.origins.allSatisfy(Self.origins.contains),
                  operation.effects.count <= 4, Set(operation.effects).count == operation.effects.count,
                  operation.effects.allSatisfy(Self.effectTypes.contains), !operation.modelGeneration || manifest.permissions.modelGeneration else { throw WorkshopError.invalid("操作来源、effect 或模型声明无效。") }
            guard operation.effects.contains("exec.request") == (operation.localExecutionTaskID != nil),
                  operation.localExecutionTaskID.map({ id in (localExecution ?? []).contains { $0.id == id } }) ?? true else { throw WorkshopError.invalid("执行操作需要对应的固定任务声明。") }
        }
        for schedule in schedules ?? [] {
            guard (0...23).contains(schedule.hour), (0...59).contains(schedule.minute), schedule.timeZone.utf8.count <= 80,
                  TimeZone(identifier: schedule.timeZone) != nil,
                  operations.contains(where: { $0.id == schedule.operationID && $0.origins.contains("schedule") }) else { throw WorkshopError.invalid("每日任务需要有效时间、时区与 schedule 操作。") }
        }
    }
}
struct WorkshopExecRequest: Codable, Equatable, Sendable {
    let requestID: String
    let taskID: String
    static func decode(_ value: String) throws -> Self {
        let data = Data(value.utf8)
        guard data.count <= 4096 else { throw WorkshopError.invalid("本地任务请求过长。") }
        let request = try JSONDecoder().decode(Self.self, from: data)
        guard WorkshopSurfaceNode.validID(request.requestID), WorkshopSurfaceNode.validID(request.taskID) else { throw WorkshopError.invalid("本地任务请求 ID 无效。") }
        return request
    }
}
enum WorkshopPlatformContract {
    static func validateEvent(_ event: WorkshopSurfaceEvent?, manifest: WorkshopManifest) throws {
        guard let event else { return }
        if event.operationID != nil || WorkshopPlatformDefinition.eventOrigins.contains(event.origin ?? "") {
            guard manifest.apiVersion >= 17, let operationID = event.operationID,
                  let operation = manifest.platform?.operations.first(where: { $0.id == operationID }), operation.eventID == event.id,
                  event.origin == "job" || operation.origins.contains(event.origin == "action" ? "user" : event.origin ?? "") else { throw WorkshopError.invalid("平台事件缺少对应的 API17 操作声明。") }
        }
    }
}

/// API18 applications reuse the native renderer or a package-owned Web document.
struct WorkshopApplicationDefinition: Codable, Equatable, Sendable {
    let runtime: String
    var entry: String? = nil
    let capabilities: [String]
    static let capabilityNames: Set<String> = ["state", "records", "attachments", "network", "timers", "events", "navigation", "resources", "location", "background", "notifications"]
    func validate(manifest: WorkshopManifest) throws {
        guard manifest.apiVersion >= 18, manifest.cardRenderer == "standard", manifest.presentation?.workspace == "app",
              ["native", "web"].contains(runtime), capabilities.count <= 11, Set(capabilities).count == capabilities.count,
              capabilities.allSatisfy(Self.capabilityNames.contains) else { throw WorkshopError.invalid("通用应用需要 API18 标准工作区与有效能力声明。") }
        if let entry { guard WorkshopWebFiles.validPath(entry) else { throw WorkshopError.invalid("应用入口路径无效。") } }
        if runtime == "web" { guard let entry, (entry as NSString).pathExtension.lowercased() == "html" else { throw WorkshopError.invalid("Web 应用需要随包 HTML 入口。") } }
    }
}
enum WorkshopWebFiles {
    static let maximumFiles = 64
    static let maximumFileBytes = 524_288
    static let maximumTotalBytes = 2_097_152
    static func validPath(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return !path.isEmpty && path.utf8.count <= 240 && !path.hasPrefix("/")
            && !path.contains(where: { "\\%?#:".contains($0) || $0.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f }) })
            && parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." })
            && ["html", "js", "css", "svg", "json"].contains((path as NSString).pathExtension.lowercased())
    }
    static func validate(_ files: [String: String]?, manifest: WorkshopManifest) throws {
        if let files {
            guard manifest.apiVersion >= 18, files.count <= maximumFiles,
                  files.allSatisfy({ validPath($0.key) && $0.value.utf8.count <= maximumFileBytes && !$0.value.contains("\0") }),
                  files.values.reduce(0, { $0 + $1.utf8.count }) <= maximumTotalBytes else { throw WorkshopError.invalid("Web 文件路径、类型、数量或大小超过上限。") }
        }
        if manifest.application?.runtime == "web" {
            guard let entry = manifest.application?.entry, files?[entry] != nil else { throw WorkshopError.invalid("组件包缺少 Web 应用入口。") }
        }
    }
}
struct WorkshopApplicationBridgeError: Codable, Equatable, Sendable {
    let code: String
    let message: String
}
struct WorkshopApplicationBridgeRequest: Codable, Sendable {
    static let maximumBytes = 1_048_576
    static let methodCapabilities: [String: String] = [
        "state.get": "state", "state.set": "state",
        "location.current": "location",
        "background.configure": "background", "background.remove": "background", "background.status": "background",
        "notifications.status": "notifications", "notifications.authorize": "notifications",
        "records.list": "records", "records.get": "records", "records.create": "records", "records.update": "records", "records.remove": "records",
        "attachments.list": "attachments", "attachments.choose": "attachments", "attachments.read": "attachments", "attachments.write": "attachments", "attachments.remove": "attachments", "attachments.export": "attachments",
        "network.fetch": "network", "network.openStream": "network", "network.closeStream": "network", "network.sendStream": "network", "network.cancel": "network",
        "timers.set": "timers", "timers.clear": "timers", "events.subscribe": "events", "events.unsubscribe": "events", "events.emit": "events",
        "navigation.push": "navigation", "navigation.replace": "navigation", "navigation.back": "navigation", "navigation.get": "navigation", "navigation.openExternal": "navigation",
        "resources.usage": "resources", "resources.suspend": "resources"
    ]
    static let methodParameters: [String: Set<String>] = [
        "state.get": [],
        "state.set": ["value"],
        "location.current": [],
        "background.configure": ["id", "key", "intervalSeconds", "request"],
        "background.remove": ["id"], "background.status": ["id"],
        "notifications.status": [], "notifications.authorize": [],
        "records.list": ["collection", "offset", "limit", "where", "sort"],
        "records.get": ["collection", "id"],
        "records.create": ["collection", "id", "value"],
        "records.update": ["collection", "id", "value", "patch"],
        "records.remove": ["collection", "id"],
        "attachments.list": ["offset", "limit"],
        "attachments.choose": [],
        "attachments.read": ["ref", "offset", "length"],
        "attachments.write": ["name", "mimeType", "base64", "ref"],
        "attachments.remove": ["ref"],
        "attachments.export": ["ref"],
        "network.fetch": ["url", "method", "headers", "body", "timeoutSeconds", "requestID"],
        "network.openStream": ["id", "url", "format", "method", "headers", "body", "timeoutSeconds"],
        "network.closeStream": ["id"],
        "network.sendStream": ["id", "data"],
        "network.cancel": ["id"],
        "timers.set": ["id", "milliseconds", "repeats"],
        "timers.clear": ["id"],
        "events.subscribe": ["name"],
        "events.unsubscribe": ["name"],
        "events.emit": ["name", "data"],
        "navigation.push": ["path"],
        "navigation.replace": ["path"],
        "navigation.back": [],
        "navigation.get": [],
        "navigation.openExternal": ["url"],
        "resources.usage": [],
        "resources.suspend": ["suspended"]
    ]
    let id: String
    let method: String
    var params: [String: WorkshopJSON] = [:]
    var sessionID: String? = nil
    var epoch: String? = nil
    static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumBytes else { throw WorkshopError.invalid("应用桥请求超过 1 MiB。") }
        let request = try JSONDecoder().decode(Self.self, from: data)
        guard WorkshopSurfaceNode.validID(request.id), methodCapabilities[request.method] != nil,
              request.sessionID.map({ !$0.isEmpty && $0.utf8.count <= 120 }) ?? true,
              request.epoch.map({ !$0.isEmpty && $0.utf8.count <= 120 }) ?? true else { throw WorkshopError.invalid("应用桥请求 ID、方法或会话无效。") }
        guard let allowed = methodParameters[request.method], request.params.keys.allSatisfy(allowed.contains) else { throw WorkshopError.invalid("应用桥参数包含未支持或秘密字段。") }
        if request.method == "resources.suspend", let suspended = request.params["suspended"] {
            guard case .bool(true) = suspended else { throw WorkshopError.invalid("只有宿主可以恢复暂停的应用。") }
        }
        if request.method.hasPrefix("network."), let headers = request.params["headers"] {
            guard case .object(let values) = headers else { throw WorkshopError.invalid("动态网络 headers 无效。") }
            for (name, value) in values {
                let lower = name.lowercased()
                guard case .string(let text) = value, !text.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f }),
                      !["cookie", "set-cookie", "host", "origin", "referer", "referrer", "forwarded", "content-length", "connection", "upgrade", "transfer-encoding", "user-agent"].contains(lower),
                      !["proxy-", "sec-", "x-forwarded-"].contains(where: lower.hasPrefix) else { throw WorkshopError.invalid("动态网络不能接收宿主凭据或敏感 headers。") }
            }
        }
        return request
    }
    static func decode(_ value: String) throws -> Self { try decode(Data(value.utf8)) }
    func validate(manifest: WorkshopManifest) throws {
        guard manifest.apiVersion >= 18, let capability = Self.methodCapabilities[method],
              manifest.application?.capabilities.contains(capability) == true else { throw WorkshopError.invalid("应用未声明该桥能力。") }
        // Exact resource validation and installer authorization remain at the host service boundary.
        let encoder = JSONEncoder(); encoder.outputFormatting = [.withoutEscapingSlashes]
        _ = try Self.decode(encoder.encode(self))
    }
}
enum WorkshopApplicationContract {
    static func validateEffects(_ effects: [WorkshopEffect], manifest: WorkshopManifest, userAction: Bool, event: WorkshopSurfaceEvent?) throws {
        if event?.origin == "applicationBackground" {
            guard manifest.apiVersion >= 18, manifest.application?.capabilities.contains("background") == true,
                  event?.id == "background.updated", effects.allSatisfy({ $0.type == "notification.post" }),
                  effects.isEmpty || manifest.permissions.notifications && manifest.application?.capabilities.contains("notifications") == true else {
                throw WorkshopError.invalid("后台应用回调仅能发送已声明的通知。")
            }
        }
        if event?.origin == "application" {
            guard manifest.apiVersion >= 18, manifest.application?.runtime == "native", ["applicationResult", "applicationEvent"].contains(event?.id ?? ""),
                  effects.allSatisfy({ $0.type == "application.request" }) else { throw WorkshopError.invalid("原生应用回调只能继续调用应用桥。") }
        }
        for effect in effects where effect.type == "application.request" {
            guard manifest.apiVersion >= 18, manifest.application?.runtime == "native",
                  userAction && (event == nil || event?.origin == "action") || event?.origin == "application" else { throw WorkshopError.invalid("原生应用桥需要真实用户操作或同实例应用回调。") }
            try WorkshopApplicationBridgeRequest.decode(effect.value).validate(manifest: manifest)
        }
    }
}

struct WorkshopManifest: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let version: String
    let apiVersion: Int
    let author: String
    let description: String
    let license: String
    let symbol: String
    let sizes: [String]
    let refreshSeconds: Int
    let permissions: WorkshopPermissions
    let settings: [WorkshopSetting]?
    let sources: [String: WorkshopHTTPSource]?
    var presentation: WorkshopPresentation? = nil
    var subscriptions: [String]? = nil
    var task: WorkshopTaskDefinition? = nil
    var appearance: [String: String]? = nil
    var localSources: [WorkshopLocalSource]? = nil
    var platform: WorkshopPlatformDefinition? = nil
    var application: WorkshopApplicationDefinition? = nil

    var cardRenderer: String { presentation?.card ?? "standard" }
    var allowsMultipleInstances: Bool { presentation?.multipleInstances ?? true }
    func supportsWorkspace(_ id: String) -> Bool {
        if let declared = presentation?.workspace { return declared == id }
        if id == "music", cardRenderer == "music" { return permissions.musicControl }
        let allowed = ["app": apiVersion >= 7 && cardRenderer == "standard", "tool": apiVersion >= 5 && cardRenderer == "standard", "context": permissions.contextPreparation, "text": permissions.textProcessing,
                       "basket": permissions.collectionBasket, "agent": permissions.agentConversations]
        return allowed[id] == true
    }
    var workspaceRenderer: String? {
        if let workspace = presentation?.workspace { return workspace }
        if cardRenderer == "music", permissions.musicControl { return "music" }
        if permissions.contextPreparation && !permissions.textProcessing { return "context" }
        if permissions.textProcessing && !permissions.contextPreparation { return "text" }
        if permissions.collectionBasket { return "basket" }
        if permissions.agentConversations { return "agent" }
        return nil
    }

    var defaultSettings: [String: String] {
        Dictionary((settings ?? []).map { ($0.key, $0.defaultValue) }, uniquingKeysWith: { first, _ in first })
    }

    func validate() throws {
        guard permissions.nativeEngines.count <= 4, permissions.nativeEngines.allSatisfy({ $0.range(of: "^[a-z][a-z0-9-]{0,39}$", options: .regularExpression) != nil }), permissions.nativeEngines.isEmpty || apiVersion >= 12 && permissions.fileAccess else { throw WorkshopError.invalid("原生引擎声明无效。") }
        guard (1...18).contains(apiVersion) else { throw WorkshopError.invalid("组件需要其他版本的开发 API。") }
        try platform?.validate(manifest: self)
        try application?.validate(manifest: self)
        guard !permissions.modelGeneration || apiVersion >= 15 && cardRenderer == "standard" && presentation?.workspace == "app" else { throw WorkshopError.invalid("模型生成需要 API 15 包内组件及权限声明。") }
        guard apiVersion >= 12 || !(permissions.fileAccess || permissions.fileManagement || permissions.filePermanentDelete || permissions.processControl) else { throw WorkshopError.invalid("目录与文件能力需要 API 12。") }
        guard permissions.fileAccess || !(permissions.fileManagement || permissions.filePermanentDelete || permissions.processControl) else { throw WorkshopError.invalid("文件操作需要目录访问权限。") }
        guard presentation?.islandActivity == nil || apiVersion >= 11 && presentation?.workspace == "app" && cardRenderer == "standard" else { throw WorkshopError.invalid("刘海活动需要 API 11 包内组件。") }
        guard presentation?.islandActivity != true || presentation?.compactCountdown != true else { throw WorkshopError.invalid("刘海活动不能同时注册旧版紧凑倒计时。") }
        guard apiVersion >= 10 || !permissions.notifications else { throw WorkshopError.invalid("本地提醒需要 API 10。") }
        guard apiVersion >= 9 || !permissions.imageImport && presentation?.workspaceHeight == nil else { throw WorkshopError.invalid("照片导入需要 API 9。") }
        guard apiVersion >= 3 || presentation == nil && subscriptions == nil && !permissions.musicControl && !permissions.agentConversations && !permissions.providerConfiguration && !permissions.powerManagement else {
            throw WorkshopError.invalid("声明式原生组件需要 Widget API 3。")
        }
        try presentation?.validate(permissions: permissions)
        guard apiVersion >= 7 || presentation?.workspace != "app" && !permissions.fileRead && !permissions.fileWrite else { throw WorkshopError.invalid("包内交互界面和文件操作需要 API 7。") }
        guard apiVersion >= 8 || !permissions.keyboardUsage && presentation?.popover == nil && presentation?.popoverWidth == nil && presentation?.popoverHeight == nil else { throw WorkshopError.invalid("键盘汇总与包内弹窗需要 API 8。") }
        if presentation?.popover == true {
            guard presentation?.workspace == "app", cardRenderer == "standard",
                  presentation?.popoverWidth.map({ $0.isFinite && (380...1200).contains($0) }) ?? true,
                  presentation?.popoverHeight.map({ $0.isFinite && (240...800).contains($0) }) ?? true else { throw WorkshopError.invalid("包内弹窗的尺寸或工作区无效。") }
        } else if presentation?.popoverWidth != nil || presentation?.popoverHeight != nil { throw WorkshopError.invalid("弹窗尺寸需要声明弹窗呈现。") }
        if let appearance {
            guard apiVersion >= 6, cardRenderer == "standard" else { throw WorkshopError.invalid("自定义外观需要 API 6 标准卡片。") }
            try WorkshopAppearance.validate(appearance)
            for key in ["iconImage", "backgroundImage"] {
                if let reference = appearance[key], !reference.hasPrefix("asset:") { throw WorkshopError.invalid("作者图片应引用随包资源。") }
            }
        }
        guard apiVersion >= 5 || presentation?.workspace != "tool" && presentation?.compactCountdown == nil else {
            throw WorkshopError.invalid("工具工作区与紧凑倒计时声明需要 API 5。")
        }
        if let task {
            guard apiVersion >= 4, permissions.contextPreparation,
                  cardRenderer == "standard", presentation?.workspace == "context" else {
                throw WorkshopError.invalid("AI 任务需要 Widget API 4 和原生上下文任务区权限。")
            }
            try task.validate(apiVersion: apiVersion)
        }
        let events = subscriptions ?? []
        let allowedEvents = ["metrics": permissions.systemMetrics || !permissions.metrics.isEmpty, "music": permissions.musicControl,
                             "agent": permissions.agentConversations, "context": permissions.contextPreparation,
                             "text": permissions.textProcessing, "basket": permissions.collectionBasket, "power": permissions.powerManagement, "keyboard": permissions.keyboardUsage, "files": permissions.fileAccess]
        guard events.count <= 8, Set(events).count == events.count,
              events.allSatisfy({ allowedEvents[$0] == true }) else {
            throw WorkshopError.invalid("事件订阅需要对应的宿主能力权限。")
        }
        guard apiVersion >= 2 || !(permissions.contextPreparation || permissions.textProcessing || permissions.aiUsage || permissions.collectionBasket) else {
            throw WorkshopError.invalid("原生任务能力需要 Widget API 2。")
        }
        guard Self.validID(id), id.utf8.count <= 100 else { throw WorkshopError.invalid("组件 ID 格式无效。") }
        guard version.range(of: #"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$"#, options: .regularExpression) != nil else {
            throw WorkshopError.invalid("版本号应为 x.y.z。")
        }
        guard !name.isEmpty, name.count <= 60, !author.isEmpty, author.count <= 80,
              !description.isEmpty, description.count <= 300, !license.isEmpty, license.count <= 80,
              !symbol.isEmpty, symbol.count <= 80 else { throw WorkshopError.invalid("组件说明、作者或图标无效。") }
        guard !sizes.isEmpty, sizes.count <= 2, Set(sizes).count == sizes.count,
              sizes.allSatisfy({ ["small", "wide"].contains($0) }), (10...86400).contains(refreshSeconds) else {
            throw WorkshopError.invalid("组件尺寸或刷新间隔无效，刷新间隔为 10～86400 秒。")
        }

        let metricFields = ["cpu", "memory", "network", "disk", "battery", "thermal", "temperature", "gpuTemperature", "fan", "power", "batteryHealth", "load", "gpu"]
        let calendarFields = ["nextEvent", "todayEvents"]
        let reminderFields = ["due"]
        let clipboardFields = ["summary", "lastItem"]
        let actionFields = ["volume", "mute", "darkMode", "brightness", "openApp"]
        let localSources = self.localSources ?? []
        let hasExtendedCapabilities = !permissions.metrics.isEmpty || !permissions.calendar.isEmpty || !permissions.reminders.isEmpty
            || !permissions.clipboardRead.isEmpty || permissions.localData || !permissions.actions.isEmpty
            || permissions.shortcuts || permissions.networkInfo || permissions.processSummary || permissions.deviceInfo
            || permissions.frontmostApp || permissions.http != nil || !localSources.isEmpty
        guard apiVersion >= 13 || !hasExtendedCapabilities else { throw WorkshopError.invalid("扩展能力需要 Widget API 13。") }
        guard apiVersion < 13 || (Set(permissions.metrics).count == permissions.metrics.count && permissions.metrics.allSatisfy(metricFields.contains)) else { throw WorkshopError.invalid("系统指标字段无效。") }
        guard apiVersion < 13 || (Set(permissions.calendar).count == permissions.calendar.count && permissions.calendar.allSatisfy(calendarFields.contains)) else { throw WorkshopError.invalid("日历字段无效。") }
        guard apiVersion < 13 || (Set(permissions.reminders).count == permissions.reminders.count && permissions.reminders.allSatisfy(reminderFields.contains)) else { throw WorkshopError.invalid("提醒字段无效。") }
        guard apiVersion < 13 || (Set(permissions.clipboardRead).count == permissions.clipboardRead.count && permissions.clipboardRead.allSatisfy(clipboardFields.contains)) else { throw WorkshopError.invalid("剪贴板字段无效。") }
        guard apiVersion < 13 || (Set(permissions.actions).count == permissions.actions.count && permissions.actions.allSatisfy(actionFields.contains)) else { throw WorkshopError.invalid("系统动作字段无效。") }
        if let http = permissions.http {
            guard !http.methods.isEmpty, http.methods.count <= 2, Set(http.methods).count == http.methods.count,
                  http.methods.allSatisfy(["GET", "POST"].contains), http.secrets.count <= 8,
                  Set(http.secrets).count == http.secrets.count, http.secrets.allSatisfy(Self.validKey),
                  !permissions.network.isEmpty else { throw WorkshopError.invalid("认证 HTTP 需要有效方法、密钥名和网络域名。") }
        }
        guard permissions.localData || localSources.isEmpty, !permissions.localData || !localSources.isEmpty else { throw WorkshopError.invalid("本地数据需要 localSources 与 localData 同时声明。") }
        guard localSources.count <= 8, Set(localSources.map(\.id)).count == localSources.count else { throw WorkshopError.invalid("本地数据源无效。") }
        for source in localSources {
            guard Self.validKey(source.id), !source.label.isEmpty, source.label.count <= 60,
                  (1...3).contains(source.types.count), Set(source.types).count == source.types.count,
                  source.types.allSatisfy(["text", "json", "csv"].contains),
                  source.maxBytes.map({ (1024...1_048_576).contains($0) }) ?? true else {
                throw WorkshopError.invalid("本地数据源字段无效。")
            }
        }

        guard permissions.network.count <= 8,
              permissions.network.allSatisfy(Self.validNetworkHost) else { throw WorkshopError.invalid("网络权限应填写明确的 HTTPS 域名。") }
        let fields = settings ?? []
        guard fields.count <= 12, Set(fields.map(\.key)).count == fields.count,
              fields.allSatisfy({ Self.validKey($0.key) && !$0.title.isEmpty && $0.title.count <= 60 && $0.defaultValue.count <= 500 }) else {
            throw WorkshopError.invalid("组件配置项无效。")
        }
        for field in fields { try field.validate(apiVersion: apiVersion) }
        let secretFields = fields.filter { $0.fieldType == "secret" }
        guard secretFields.allSatisfy({ (permissions.http?.secrets ?? []).contains($0.key) }) else { throw WorkshopError.invalid("密钥字段必须与认证 HTTP 的密钥声明一致。") }
        guard (sources ?? [:]).count <= 4 else { throw WorkshopError.invalid("最多声明四个网络数据源。") }
        let syntheticSecrets = Dictionary(uniqueKeysWithValues: (permissions.http?.secrets ?? []).map { ($0, "x") })
        for (key, source) in sources ?? [:] {
            guard Self.validKey(key), source.url.utf8.count <= 2048 else { throw WorkshopError.invalid("数据源格式无效。") }
            if source.method != nil || source.headers != nil || source.body != nil {
                guard apiVersion >= 13, let http = permissions.http,
                      (http.methods.contains(source.method ?? "GET")),
                      let headers = source.headers, headers.count <= 8,
                      headers.allSatisfy({ $0.key.range(of: #"^[A-Za-z][A-Za-z0-9-]{0,63}$"#, options: .regularExpression) != nil
                        && !$0.value.contains("\n") && $0.value.utf8.count <= 1024 }),
                      (source.body?.utf8.count ?? 0) <= 2048 else { throw WorkshopError.invalid("认证 HTTP 数据源声明无效。") }
            }
            _ = try sourceRequest(source, settings: defaultSettings, secrets: syntheticSecrets)
        }
    }

    func sourceRequest(_ source: WorkshopHTTPSource, settings values: [String: String], secrets: [String: String]) throws -> URLRequest {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        func expand(_ template: String, encoded: Bool) throws -> String {
            var text = template
            for field in settings ?? [] {
                guard field.fieldType != "secret" else { continue }
                let value = values[field.key] ?? field.defaultValue
                guard value.count <= 500 else { throw WorkshopError.invalid("配置内容过长。") }
                let replacement = encoded ? value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" : value
                text = text.replacingOccurrences(of: "{{\(field.key)}}", with: replacement)
            }
            for name in permissions.http?.secrets ?? [] {
                let value = secrets[name] ?? ""
                guard value.utf8.count <= 4096 else { throw WorkshopError.invalid("密钥内容过长。") }
                let replacement = encoded ? value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" : value
                text = text.replacingOccurrences(of: "{{secret.\(name)}}", with: replacement)
            }
            guard !text.contains("{{") else { throw WorkshopError.invalid("数据源包含未声明的模板变量。") }
            return text
        }
        let method = source.method ?? "GET"
        guard method == "GET" || permissions.http?.methods.contains(method) == true else { throw WorkshopError.invalid("数据源请求方法未授权。") }
        let urlText = try expand(source.url, encoded: true)
        guard let url = URL(string: urlText), url.scheme == "https",
              url.user == nil, url.password == nil, url.port == nil || url.port == 443,
              let host = url.host?.lowercased(), Self.validNetworkHost(host),
              permissions.network.contains(host) else { throw WorkshopError.invalid("数据源地址超出组件声明的网络权限。") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("CliperX-Widgets/0.1", forHTTPHeaderField: "User-Agent")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        for (name, template) in source.headers ?? [:] {
            request.setValue(try expand(template, encoded: false), forHTTPHeaderField: name)
        }
        if let body = source.body { request.httpBody = Data(try expand(body, encoded: false).utf8) }
        return request
    }

    static func validID(_ value: String) -> Bool {
        value.range(of: #"^[a-z][a-z0-9-]*(\.[a-z][a-z0-9-]*)+$"#, options: .regularExpression) != nil
    }
    static func validKey(_ value: String) -> Bool {
        value.range(of: #"^[a-zA-Z][a-zA-Z0-9_]{0,39}$"#, options: .regularExpression) != nil
    }
    static func validNetworkHost(_ value: String) -> Bool {
        value == value.lowercased() && value.count <= 253 && !value.hasSuffix(".local")
            && value.range(of: #"^(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,63}$"#, options: .regularExpression) != nil
    }
}

struct WorkshopPackage: Codable, Equatable, Sendable {
    let formatVersion: Int
    let manifest: WorkshopManifest
    let script: String
    var assets: [String: String]? = nil
    var webFiles: [String: String]? = nil

    func validate() throws {
        let validScript = manifest.cardRenderer == "standard" ? !script.isEmpty : script.isEmpty
        guard formatVersion == 1, validScript, script.utf8.count <= 131072 else {
            throw WorkshopError.invalid("组件包格式无效或脚本超过 128 KB。")
        }
        try manifest.validate()
        try WorkshopAppearance.validateAssets(assets ?? [:], manifest: manifest)
        try WorkshopWebFiles.validate(webFiles, manifest: manifest)
        if manifest.apiVersion >= 18 {
            let encoder = JSONEncoder(); encoder.outputFormatting = [.withoutEscapingSlashes]
            guard try encoder.encode(self).count <= 6_291_456 else { throw WorkshopError.invalid("API18 组件包超过 6 MiB。") }
        }
    }
    static func decode(_ data: Data) throws -> Self {
        guard data.count <= 6_291_456 else { throw WorkshopError.invalid("组件包超过最大大小。") }
        let package = try JSONDecoder().decode(Self.self, from: data)
        guard data.count <= (package.manifest.apiVersion >= 18 ? 6_291_456 : 2_097_152) else { throw WorkshopError.invalid("旧 API 组件包超过 2 MiB。") }
        try package.validate()
        return package
    }
}

struct WorkshopCatalog: Codable, Sendable {
    let schemaVersion: Int
    let widgets: [WorkshopCatalogEntry]
}

struct WorkshopCatalogMetadata: Codable, Sendable {
    static let categories = ["clipboard", "ai", "productivity", "system", "monitor", "developer", "content", "lifestyle", "other"]
    var category: String? = nil
    var tags: [String]? = nil
    var screenshots: [URL]? = nil
    var readme: String? = nil
    var changelog: String? = nil
    var minAppVersion: String? = nil
    var feedbackURL: URL? = nil

    func validate(allowedAssetOrigin: URL? = nil) throws {
        let validScreenshots = (screenshots ?? []).allSatisfy { url in
            let local = allowedAssetOrigin.map { origin in
                ["localhost", "127.0.0.1", "::1"].contains(origin.host ?? "")
                    && url.scheme == origin.scheme && url.host == origin.host && url.port == origin.port
            } ?? false
            return (url.scheme == "https" || local) && url.user == nil && url.password == nil
        }
        guard category == nil || Self.categories.contains(category!),
              (tags ?? []).count <= 8, (tags ?? []).allSatisfy({ !$0.isEmpty && $0.count <= 40 }),
              (screenshots ?? []).count <= 4,
              validScreenshots,
              (readme ?? "").count <= 20000, (changelog ?? "").count <= 5000,
              feedbackURL == nil || feedbackURL?.scheme == "https" && feedbackURL?.user == nil && feedbackURL?.password == nil,
              minAppVersion == nil || minAppVersion?.range(of: #"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$"#, options: .regularExpression) != nil else {
            throw WorkshopError.invalid("组件工坊说明或兼容要求无效。")
        }
    }
}

struct WorkshopCatalogEntry: Codable, Identifiable, Sendable {
    let manifest: WorkshopManifest
    let packageURL: URL
    let sha256: String
    let sourceURL: URL
    var metadata: WorkshopCatalogMetadata? = nil
    var publishedAt: String? = nil
    var id: String { manifest.id }

    func validate(allowedPackageOrigin: URL? = nil) throws {
        try manifest.validate()
        try metadata?.validate(allowedAssetOrigin: allowedPackageOrigin)
        let publicHost = ["github.com", "raw.githubusercontent.com", "api.cliperx.com"].contains(packageURL.host ?? "")
            && (packageURL.port == nil || packageURL.port == 443)
        func matchesLocalOrigin(_ url: URL) -> Bool {
            allowedPackageOrigin.map { origin in
                ["localhost", "127.0.0.1", "::1"].contains(origin.host ?? "")
                    && ["http", "https"].contains(origin.scheme ?? "")
                    && url.scheme == origin.scheme && url.host == origin.host && url.port == origin.port
            } ?? false
        }
        guard (packageURL.scheme == "https" && publicHost || matchesLocalOrigin(packageURL)),
              sourceURL.scheme == "https" || matchesLocalOrigin(sourceURL),
              packageURL.user == nil, packageURL.password == nil,
              sourceURL.user == nil, sourceURL.password == nil,
              sha256.range(of: #"^[0-9a-f]{64}$"#, options: .regularExpression) != nil else {
            throw WorkshopError.invalid("工坊下载地址或校验值无效。")
        }
    }
}

indirect enum WorkshopJSON: Codable, Sendable {
    case object([String: WorkshopJSON]), array([WorkshopJSON]), string(String), number(Double), bool(Bool), null
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([String: WorkshopJSON].self) { self = .object(value) }
        else { self = .array(try container.decode([WorkshopJSON].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}

struct WorkshopAction: Codable, Identifiable, Sendable {
    let id: String
    let title: String
    var usesCachedData: Bool? = nil
    var group: String? = nil
}
struct WorkshopDetailRow: Codable, Identifiable, Sendable {
    let label: String
    let value: String
    var id: String { label }
}
enum WorkshopDate {
    static func parse(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }
}
struct WorkshopSnapshot: Codable, Sendable {
    let title: String
    let value: String
    let subtitle: String?
    let symbol: String?
    let progress: Double?
    let series: [Double]?
    let countdownTo: String?
    let details: [WorkshopDetailRow]?
    let actions: [WorkshopAction]?
    let primaryAction: String?
    var compactTitle: String? = nil
    var blocks: [WorkshopContentBlock]? = nil
    var surface: WorkshopSurfaceNode? = nil
    var image: String? = nil
    var coverText: WorkshopCoverText? = nil
    var deadline: WorkshopDeadline? = nil
    var activity: WorkshopIslandActivity? = nil
    var readings: [WorkshopDetailRow]? = nil

    func validateActivity(manifest: WorkshopManifest) throws {
        guard let activity else { return }
        guard manifest.apiVersion >= 11, manifest.presentation?.islandActivity == true else { throw WorkshopError.invalid("组件未声明刘海活动能力。") }
        guard activity.template != "summary" || manifest.apiVersion >= 18 else { throw WorkshopError.invalid("只读摘要需要 API18。") }
        guard activity.template != "progress" || manifest.apiVersion >= 12 else { throw WorkshopError.invalid("进度活动需要 API 12。") }
        try activity.validate(deadline: deadline)
        guard activity.open.container != "popover" || manifest.presentation?.popover == true else { throw WorkshopError.invalid("组件未声明快捷弹窗。") }
        guard (activity.actions ?? []).allSatisfy({ a in (actions ?? []).contains { $0.id == a.id } }) else { throw WorkshopError.invalid("刘海操作必须出现在卡片动作中。") }
    }

    func validate() throws {
        try surface?.validate()
        try deadline?.validate()
        try activity?.validate(deadline: deadline)
        guard readings == nil || readings!.count == 2 && readings!.allSatisfy({ !$0.label.isEmpty && $0.label.count <= 16 && $0.value.count <= 24 })
            && Set(readings!.map(\.label)).count == 2 else { throw WorkshopError.invalid("卡片双读数无效。") }
        if let coverText, coverText.caption.count > 16 || coverText.value.count > 16 { throw WorkshopError.invalid("封面文字过长。") }
        if let image, !WorkshopImageReference.isValid(image) { throw WorkshopError.invalid("卡片图片引用无效。") }
        guard title.count <= 60, value.count <= 120, (compactTitle?.count ?? 0) <= 20, (subtitle?.count ?? 0) <= 180,
              (symbol?.count ?? 0) <= 80, (series?.count ?? 0) <= 60,
              (series ?? []).allSatisfy(\.isFinite), (details?.count ?? 0) <= 20,
              (details ?? []).allSatisfy({ $0.label.count <= 80 && $0.value.count <= 500 }),
              Set((details ?? []).map(\.label)).count == (details?.count ?? 0),
              (actions?.count ?? 0) <= 4,
              (actions ?? []).allSatisfy({ WorkshopManifest.validKey($0.id) && !$0.title.isEmpty && $0.title.count <= 40 }),
              Set((actions ?? []).map(\.id)).count == (actions?.count ?? 0),
              (actions ?? []).allSatisfy({ $0.group == nil || !$0.group!.isEmpty && $0.group!.count <= 40 }) else {
            throw WorkshopError.invalid("组件返回的卡片内容超出协议限制。")
        }
        guard (blocks?.count ?? 0) <= 12 else { throw WorkshopError.invalid("最多 12 个内容区块。") }
        for block in blocks ?? [] { try block.validate() }
        if let primaryAction, !(actions ?? []).contains(where: { $0.id == primaryAction }) {
            throw WorkshopError.invalid("卡片主操作必须出现在 actions 中。")
        }
        if let progress, !progress.isFinite || !(0...1).contains(progress) { throw WorkshopError.invalid("进度值应为 0～1。") }
        if let countdownTo, WorkshopDate.parse(countdownTo) == nil { throw WorkshopError.invalid("倒计时时间应为 ISO 8601 格式。") }
    }
}

/// API 11 exposes a timer projection, not a window, an arbitrary priority or another timer.
struct WorkshopIslandActivity: Codable, Equatable, Sendable {
    struct Clock: Codable, Equatable, Sendable {
        var deadlineId: String? = nil
        let durationSeconds: Double
        var remainingSeconds: Double? = nil
    }
    struct Open: Codable, Equatable, Sendable {
        let container: String
        var event: String? = nil
    }
    struct Action: Codable, Equatable, Sendable {
        let id: String
        let label: String
        let symbol: String
        let placement: String
    }
    struct Attention: Codable, Equatable, Sendable {
        let key: String
        let reason: String
        var title: String? = nil
        var value: String? = nil
        var icon: String? = nil
    }
    let id: String
    let runId: String
    let template: String
    let state: String
    let title: String
    var value: String? = nil
    var icon: String? = nil
    var clock: Clock? = nil
    var progress: Double? = nil
    let open: Open
    var actions: [Action]? = nil
    var attention: Attention? = nil
    var summaryVisible: Bool? = nil
    var validUntil: String? = nil

    func accepts(_ token: WorkshopIslandActionToken) -> Bool {
        id == token.id && runId == token.runId && state == token.state && (actions ?? []).contains { $0.id == token.action }
    }

    func validate(deadline: WorkshopDeadline?) throws {
        guard WorkshopSurfaceNode.validID(id), WorkshopSurfaceNode.validID(runId), ["timer", "progress", "summary"].contains(template),
              ["running", "paused", "waiting", "completed", "failed", "active"].contains(state),
              !title.isEmpty, title.count <= 20, (value?.count ?? 0) <= 20,
              (icon?.count ?? 0) <= 80, icon == nil || icon!.hasPrefix("asset:") && WorkshopImageReference.isValid(icon!) || icon!.range(of: "^[A-Za-z0-9.-]+$", options: .regularExpression) != nil,
              ["popover", "workspace"].contains(open.container), open.event == nil || WorkshopManifest.validKey(open.event!),
              (actions?.count ?? 0) <= 1 else { throw WorkshopError.invalid("刘海活动声明无效。") }
        guard (template == "summary") == (state == "active"), (summaryVisible == nil && validUntil == nil || template == "summary"),
              validUntil == nil || validUntil!.hasSuffix("Z") && WorkshopDate.parse(validUntil!) != nil else { throw WorkshopError.invalid("只读摘要需要 active 状态。") }
        if template == "summary" {
            guard clock == nil, progress == nil, deadline == nil, (actions ?? []).isEmpty else { throw WorkshopError.invalid("只读摘要不能声明计时、进度或行内操作。") }
        } else if template == "progress" {
            guard clock == nil, deadline == nil, progress == nil || progress!.isFinite && (0...1).contains(progress!) else { throw WorkshopError.invalid("进度活动读数无效。") }
        } else if ["running", "paused"].contains(state) {
            guard let clock, clock.durationSeconds.isFinite, (1...31_536_000).contains(clock.durationSeconds) else { throw WorkshopError.invalid("刘海计时读数无效。") }
            if state == "running" {
                guard let deadline, clock.deadlineId == deadline.id, clock.remainingSeconds == nil else { throw WorkshopError.invalid("刘海读数必须引用同一截止事件。") }
            } else {
                guard deadline == nil, clock.deadlineId == nil, let remaining = clock.remainingSeconds, remaining.isFinite,
                      (0...clock.durationSeconds).contains(remaining) else { throw WorkshopError.invalid("暂停读数无效。") }
            }
        } else if clock != nil || deadline != nil { throw WorkshopError.invalid("非计时状态不能声明倒计时。") }
        for action in actions ?? [] {
            guard WorkshopManifest.validKey(action.id), !action.label.isEmpty, action.label.count <= 40,
                  action.placement == "inline", template == "progress" && state == "running" && action.symbol == "stop.fill" || template == "timer" && (state == "running" && action.symbol == "pause.fill" || state == "paused" && action.symbol == "play.fill") else { throw WorkshopError.invalid("刘海仅支持暂停或继续的行内操作。") }
        }
        if let attention {
            guard WorkshopSurfaceNode.validID(attention.key),
                  attention.reason == "needsInput" && state == "waiting" || attention.reason == "failed" && state == "failed" || attention.reason == "completed" && ["waiting", "completed"].contains(state) || attention.reason == "information" && template == "summary" && state == "active" else { throw WorkshopError.invalid("刘海提醒与实际状态不符。") }
            let hasOverrides = attention.title != nil || attention.value != nil || attention.icon != nil
            guard !hasOverrides || attention.reason == "information" && template == "summary",
                  attention.title.map({ !$0.isEmpty && $0.count <= 20 }) ?? true,
                  (attention.value?.count ?? 0) <= 40,
                  attention.icon.map({ !$0.isEmpty && $0.count <= 80 && ($0.hasPrefix("asset:") ? WorkshopImageReference.isValid($0) : $0.range(of: "^[A-Za-z0-9.-]+$", options: .regularExpression) != nil) }) ?? true else { throw WorkshopError.invalid("信息提醒内容无效。") }
        }
    }
}

struct WorkshopContentBlock: Codable, Sendable {
    let type: String
    var title: String? = nil
    var text: String? = nil
    var items: [String]? = nil
    var columns: [String]? = nil
    var rows: [[String]]? = nil
    func validate() throws {
        guard ["text", "list", "table"].contains(type), (title?.count ?? 0) <= 80 else { throw WorkshopError.invalid("内容区块无效。") }
        switch type {
        case "text": guard let text, text.count <= 8000 else { throw WorkshopError.invalid("文字区块超出限制。") }
        case "list": guard let items, items.count <= 50, items.allSatisfy({ $0.count <= 500 }) else { throw WorkshopError.invalid("列表超出限制。") }
        case "table": guard let columns, !columns.isEmpty, columns.count <= 6, columns.allSatisfy({ $0.count <= 80 }),
                           let rows, rows.count <= 50, rows.allSatisfy({ $0.count == columns.count && $0.allSatisfy({ $0.count <= 500 }) }) else { throw WorkshopError.invalid("表格超出限制。") }
        default: break
        }
    }
}

struct WorkshopEffect: Codable, Sendable {
    let type: String
    let value: String
}

/// One instance-scoped wakeup; the package owns what completing it means.
struct WorkshopDeadline: Codable, Equatable, Sendable {
    let id: String
    let at: String
    let event: String
    func validate() throws {
        guard WorkshopSurfaceNode.validID(id), WorkshopManifest.validKey(event),
              let date = WorkshopDate.parse(at), date.timeIntervalSince1970.isFinite else {
            throw WorkshopError.invalid("计时截止事件无效。")
        }
    }
}

struct WorkshopNotificationRequest: Codable {
    let id: String
    let title: String
    let body: String
    static func decode(_ value: String) throws -> Self {
        guard let data = value.data(using: .utf8), data.count <= 4096 else { throw WorkshopError.invalid("提醒内容过长。") }
        let request = try JSONDecoder().decode(Self.self, from: data)
        guard WorkshopSurfaceNode.validID(request.id), !request.title.isEmpty,
              request.title.count <= 80, request.body.count <= 240 else { throw WorkshopError.invalid("提醒内容无效。") }
        return request
    }
}
struct WorkshopResult: Codable, Sendable {
    let view: WorkshopSnapshot
    let state: [String: WorkshopJSON]
    let effects: [WorkshopEffect]
}

/// The runner receives only JSON and JavaScript through stdin. It has no host API bridge.
enum WorkshopScriptProtocol {
    static let bootstrap = """
    var __widgetDefinition;
    function defineWidget(definition) { __widgetDefinition = definition; }
    """
    static let evaluate = """
    (function () {
      if (!__widgetDefinition || typeof __widgetDefinition.render !== 'function') {
        throw new Error('Call defineWidget({ render(context) { ... } })');
      }
      var effects = [];
      if (typeof __event !== 'undefined' && __event !== null) {
        if (typeof __widgetDefinition.onEvent !== 'function') throw new Error('Missing onEvent');
        var update = __widgetDefinition.onEvent(__event, __context) || {};
        if (update.state !== undefined) __context.state = update.state;
        effects = update.effects || [];
      } else if (__action !== null) {
        if (typeof __widgetDefinition.onAction !== 'function') throw new Error('Missing onAction');
        var update = __widgetDefinition.onAction(__action, __context) || {};
        if (update.state !== undefined) __context.state = update.state;
        effects = update.effects || [];
      }
      return JSON.stringify({ view: __widgetDefinition.render(__context), state: __context.state, effects: effects });
    })()
    """
}

/// API 7: package-owned native interface, rendered by the shared host.
struct WorkshopIslandActionToken: Codable, Equatable, Sendable {
    let id: String
    let runId: String
    let state: String
    let action: String
}

struct WorkshopSurfaceEvent: Codable, Sendable {
    let id: String
    var value: String = ""
    var source: String? = nil
    var origin: String? = nil
    var island: WorkshopIslandActionToken? = nil
    var operationID: String? = nil
    /// A model response must never share a journal slot with an editable node's valid ID.
    var journalKey: String { origin == "model" ? "model:" + (source ?? id) : source ?? id }
}

struct WorkshopSurfaceItem: Codable, Sendable, Identifiable {
    let id: String
    let title: String
    var subtitle: String? = nil
    var meta: String? = nil
    var symbol: String? = nil
    var selected: Bool? = nil
    var progress: Double? = nil
    var image: String? = nil
    var disabled: Bool? = nil
    var badge: String? = nil
    var group: String? = nil
}

struct WorkshopSurfaceCell: Codable, Sendable, Identifiable {
    let id: String
    let label: String
    var detail: String? = nil
    let x: Double
    let y: Double
    let width: Double
    let height: Double
    var value: Double? = nil
    var selected: Bool? = nil
}

/// A bounded atlas sequence; frame order and timing belong to the package, playback to the host.
struct WorkshopImageSequence: Codable, Equatable, Sendable {
    let columns: Int
    let rows: Int
    let frames: [Int]
    let frameMilliseconds: Int
    var loop: Bool? = nil

    func validate() throws {
        guard (1...16).contains(columns), (1...16).contains(rows),
              (1...12).contains(frames.count), frames.allSatisfy({ (0..<(columns * rows)).contains($0) }),
              (100...2_000).contains(frameMilliseconds) else { throw WorkshopError.invalid("像素序列的网格、帧数或播放速度无效。") }
    }
}

/// API 16 backgrounds are bounded native paint and resource references, never executable content.
struct WorkshopSurfaceBackground: Codable, Equatable, Sendable {
    let kind: String
    var color: String? = nil
    var secondaryColor: String? = nil
    var image: String? = nil
    var opacity: Double? = nil
    var imageFit: String? = nil
    var foreground: String? = nil

    private enum CodingKeys: String, CodingKey { case kind, color, secondaryColor, image, opacity, imageFit, foreground }
    private struct Field: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    func validate() throws {
        let validColor: (String?) -> Bool = { value in
            value?.range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil
        }
        guard opacity == nil || opacity!.isFinite && (0...1).contains(opacity!),
              foreground == nil || ["automatic", "light", "dark"].contains(foreground!) else {
            throw WorkshopError.invalid("组件背景透明度或文字模式无效。")
        }
        switch kind {
        case "solid":
            guard validColor(color), secondaryColor == nil, image == nil, imageFit == nil else { throw WorkshopError.invalid("纯色背景需要一个有效颜色。") }
        case "gradient":
            guard validColor(color), validColor(secondaryColor), image == nil, imageFit == nil else { throw WorkshopError.invalid("渐变背景需要两个有效颜色。") }
        case "image":
            guard let image, WorkshopImageReference.isValid(image), color == nil, secondaryColor == nil,
                  imageFit == nil || ["cover", "contain"].contains(imageFit!) else { throw WorkshopError.invalid("图片背景需要有效资源与显示方式。") }
        default:
            throw WorkshopError.invalid("组件背景类型无效。")
        }
    }
}

extension WorkshopSurfaceBackground {
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Field.self)
        let allowed = Set(["kind", "color", "secondaryColor", "image", "opacity", "imageFit", "foreground"])
        guard Set(fields.allKeys.map(\.stringValue)).isSubset(of: allowed) else { throw WorkshopError.invalid("组件背景包含未知字段。") }
        let values = try decoder.container(keyedBy: CodingKeys.self)
        kind = try values.decode(String.self, forKey: .kind)
        color = try values.decodeIfPresent(String.self, forKey: .color)
        secondaryColor = try values.decodeIfPresent(String.self, forKey: .secondaryColor)
        image = try values.decodeIfPresent(String.self, forKey: .image)
        opacity = try values.decodeIfPresent(Double.self, forKey: .opacity)
        imageFit = try values.decodeIfPresent(String.self, forKey: .imageFit)
        foreground = try values.decodeIfPresent(String.self, forKey: .foreground)
    }
}

struct WorkshopSurfaceNode: Codable, Sendable, Identifiable {
    let id: String
    let kind: String
    var text: String? = nil
    var label: String? = nil
    var symbol: String? = nil
    var value: String? = nil
    var event: String? = nil
    var placeholder: String? = nil
    var style: String? = nil
    var variant: String? = nil
    var confirmation: String? = nil
    var focus: Bool? = nil
    var selected: Bool? = nil
    var disabled: Bool? = nil
    var width: Double? = nil
    var height: Double? = nil
    var spacing: Double? = nil
    var padding: Double? = nil
    var maxLength: Int? = nil
    var maxWidth: Double? = nil
    var alignment: String? = nil
    var grow: Bool? = nil
    var fontSize: Double? = nil
    var weight: String? = nil
    var tint: String? = nil
    var foreground: String? = nil
    var cornerRadius: Double? = nil
    var canvasWidth: Double? = nil
    var canvasHeight: Double? = nil
    var showValues: Bool? = nil
    var cells: [WorkshopSurfaceCell]? = nil
    var children: [WorkshopSurfaceNode]? = nil
    var items: [WorkshopSurfaceItem]? = nil
    var image: String? = nil
    var imageFit: String? = nil
    var imageSequence: WorkshopImageSequence? = nil
    var pixelated: Bool? = nil
    var rowAlignment: String? = nil
    var metaPlacement: String? = nil
    var secondaryEvent: String? = nil
    var collapseWidth: Double? = nil
    var countdownTo: String? = nil
    var transitionKey: String? = nil
    var progress: Double? = nil
    var segments: Int? = nil
    var background: WorkshopSurfaceBackground? = nil
    var fontDesign: String? = nil
    var submitEvent: String? = nil

    var requiresAPI16: Bool {
        background != nil || fontDesign != nil || submitEvent != nil || (children ?? []).contains(where: \.requiresAPI16)
    }

    var requiresAPI14: Bool {
        imageSequence != nil || pixelated != nil || (children ?? []).contains(where: \.requiresAPI14)
    }

    var requiresAPI12: Bool {
        ["checklist", "imageGrid"].contains(kind) || secondaryEvent != nil || (items ?? []).contains { $0.disabled != nil || $0.badge != nil || $0.group != nil } || (children ?? []).contains(where: \.requiresAPI12)
    }

    var requiresAPI10: Bool {
        ["countdown", "progress", "checklist", "imageGrid"].contains(kind) || countdownTo != nil || transitionKey != nil || progress != nil || segments != nil || (items ?? []).contains(where: { $0.image != nil }) || (children ?? []).contains(where: \.requiresAPI10)
    }

    var requiresAPI9: Bool {
        kind == "image" || kind == "flow" || collapseWidth != nil || image != nil || imageFit != nil || rowAlignment != nil || metaPlacement != nil || (children ?? []).contains(where: \.requiresAPI9)
    }

    var importsImages: Bool {
        image?.hasPrefix("media:") == true || background?.image?.hasPrefix("media:") == true || (items ?? []).contains(where: { $0.image?.hasPrefix("media:") == true }) || (children ?? []).contains(where: \.importsImages)
    }

    var requiresAPI8: Bool {
        ["heatmap", "segmented", "toggle", "ranking", "scroll"].contains(kind) || ["chrome", "field", "warning", "error", "keycap"].contains(style ?? "") || tint != nil || foreground != nil || cornerRadius != nil || cells != nil || (children ?? []).contains(where: \.requiresAPI8)
    }

    func validate() throws {
        var ids = Set<String>()
        var count = 0
        try validate(depth: 0, ids: &ids, count: &count)
    }

    private func validate(depth: Int, ids: inout Set<String>, count: inout Int) throws {
        count += 1
        try background?.validate()
        guard fontDesign == nil || ["system", "rounded", "serif", "monospaced"].contains(fontDesign!),
              submitEvent == nil || kind == "input" && WorkshopManifest.validKey(submitEvent!) else {
            throw WorkshopError.invalid("组件字体设计或单行提交事件无效。")
        }
        let kinds = ["checklist", "imageGrid", "column", "row", "split", "text", "icon", "input", "editor", "list", "button", "menu", "spacer", "divider", "heatmap", "segmented", "toggle", "ranking", "scroll", "image", "flow", "countdown", "progress"]
        guard progress == nil || kind == "progress" && progress!.isFinite && (0...1).contains(progress!),
              segments == nil || kind == "progress" && (1...12).contains(segments!),
              kind != "progress" || progress != nil else { throw WorkshopError.invalid("进度节点无效。") }
        guard countdownTo == nil || kind == "countdown" && WorkshopDate.parse(countdownTo!) != nil,
              kind != "countdown" || countdownTo != nil,
              transitionKey == nil || transitionKey!.count <= 120 else { throw WorkshopError.invalid("倒计时或反馈标识无效。") }
        guard collapseWidth == nil || kind == "flow" && collapseWidth!.isFinite && (240...1200).contains(collapseWidth!) else { throw WorkshopError.invalid("自适应分栏尺寸无效。") }
        guard metaPlacement == nil || ["list", "checklist"].contains(kind) && ["trailing", "below"].contains(metaPlacement!) else { throw WorkshopError.invalid("列表信息位置无效。") }
        guard rowAlignment == nil || ["row", "flow"].contains(kind) && ["top", "center", "bottom"].contains(rowAlignment!) else { throw WorkshopError.invalid("行对齐方式无效。") }
        guard image == nil || kind == "image" && WorkshopImageReference.isValid(image!),
              imageFit == nil || kind == "image" && ["cover", "contain"].contains(imageFit!),
              kind != "image" || image != nil || event != nil && label?.isEmpty == false else { throw WorkshopError.invalid("正文图片需要有效资源及显示方式。") }
        guard imageSequence == nil || kind == "image" && image?.hasPrefix("asset:") == true,
              pixelated == nil || kind == "image" else { throw WorkshopError.invalid("像素序列只能用于随包图片。") }
        try imageSequence?.validate()
        guard depth <= 10, count <= 80, Self.validID(id), ids.insert(id).inserted, kinds.contains(kind),
              (label?.count ?? 0) <= 100, (symbol?.count ?? 0) <= 80,
              (text?.count ?? 0) <= 200_000, (value?.count ?? 0) <= 200_000,
              (placeholder?.count ?? 0) <= 200, (confirmation?.count ?? 0) <= 300,
              style == nil || ["title", "heading", "body", "caption", "secondary", "sidebar", "surface", "badge", "chrome", "field", "warning", "error", "keycap"].contains(style!),
              variant == nil || ["primary", "quiet", "icon", "destructive"].contains(variant!),
              alignment == nil || ["leading", "center", "trailing"].contains(alignment!),
              weight == nil || ["regular", "medium", "semibold", "bold"].contains(weight!),
              maxWidth == nil || maxWidth!.isFinite && (24...1_200).contains(maxWidth!),
              fontSize == nil || fontSize!.isFinite && (9...40).contains(fontSize!),
              event == nil || WorkshopManifest.validKey(event!),
              width == nil || width!.isFinite && (24...1_200).contains(width!),
              height == nil || height!.isFinite && (1...800).contains(height!),
              padding == nil || padding!.isFinite && (0...32).contains(padding!),
              spacing == nil || spacing!.isFinite && (0...32).contains(spacing!),
              maxLength == nil || (1...200_000).contains(maxLength!) else {
            throw WorkshopError.invalid("组件交互界面的结构或内容无效。")
        }
        guard tint == nil || ["green", "blue", "orange"].contains(tint!),
              foreground == nil || ["primary", "secondary", "accent", "warning", "error"].contains(foreground!),
              cornerRadius == nil || cornerRadius!.isFinite && (0...24).contains(cornerRadius!) else { throw WorkshopError.invalid("组件表面样式无效。") }
        let containers = ["column", "row", "split", "menu", "scroll", "flow"]
        guard children == nil || containers.contains(kind), items == nil || ["list", "segmented", "ranking", "checklist", "imageGrid"].contains(kind),
              !["split", "flow"].contains(kind) || children?.count == 2 else { throw WorkshopError.invalid("组件界面的嵌套方式无效。") }
        if kind == "icon", symbol?.isEmpty != false { throw WorkshopError.invalid("图标需要系统符号。") }
        if kind == "menu" {
            guard label?.isEmpty == false, children?.isEmpty == false,
                  children!.allSatisfy({ ["button", "divider"].contains($0.kind) }) else { throw WorkshopError.invalid("菜单需要名称及操作项。") }
        }
        if ["input", "editor", "button", "list", "segmented", "toggle", "ranking", "heatmap", "checklist", "imageGrid"].contains(kind) {
            guard event != nil, label?.isEmpty == false else { throw WorkshopError.invalid("交互控件需要名称和事件。") }
        }
        if ["input", "editor"].contains(kind), (value?.count ?? 0) > (maxLength ?? (kind == "input" ? 300 : 200_000)) {
            throw WorkshopError.invalid("组件输入内容超过控件上限。")
        }
        if kind == "heatmap" {
            guard let canvasWidth, let canvasHeight, canvasWidth.isFinite, canvasHeight.isFinite,
                  (0.1...1000).contains(canvasWidth), (0.1...1000).contains(canvasHeight), let cells,
                  cells.count <= 256, Set(cells.map(\.id)).count == cells.count,
                  cells.allSatisfy({ cell in
                      Self.validID(cell.id) && !cell.label.isEmpty && cell.label.count <= 40 && (cell.detail?.count ?? 0) <= 200
                      && [cell.x, cell.y, cell.width, cell.height].allSatisfy(\.isFinite)
                      && cell.x >= 0 && cell.y >= 0 && cell.width > 0 && cell.height > 0
                      && cell.x + cell.width <= canvasWidth + 0.001 && cell.y + cell.height <= canvasHeight + 0.001
                      && (cell.value == nil || cell.value!.isFinite && (0...9_007_199_254_740_991).contains(cell.value!))
                  }) else { throw WorkshopError.invalid("热力图坐标或数据无效。") }
        } else if cells != nil || canvasWidth != nil || canvasHeight != nil || showValues != nil { throw WorkshopError.invalid("热力图字段需要热力图节点。") }
        if kind == "scroll", children?.count != 1 { throw WorkshopError.invalid("滚动容器需要一个子节点。") }
        if kind == "segmented", (items?.count ?? 0) > 12 { throw WorkshopError.invalid("分段控件最多十二项。") }
        guard secondaryEvent == nil || ["checklist", "imageGrid"].contains(kind) && WorkshopManifest.validKey(secondaryEvent!) else { throw WorkshopError.invalid("列表次要事件无效。") }
        let rows = items ?? []
        guard rows.count <= 1_000, Set(rows.map(\.id)).count == rows.count,
              rows.allSatisfy({ Self.validID($0.id) && $0.title.count <= 160 && ($0.subtitle?.count ?? 0) <= 300
                  && ($0.meta?.count ?? 0) <= 80 && ($0.badge?.count ?? 0) <= 40 && ($0.group?.count ?? 0) <= 80 && ($0.symbol?.count ?? 0) <= 80 && ($0.image == nil || WorkshopImageReference.isValid($0.image!)) && ($0.progress == nil || $0.progress!.isFinite && (0...1).contains($0.progress!)) }) else {
            throw WorkshopError.invalid("组件列表内容超出限制。")
        }
        for child in children ?? [] { try child.validate(depth: depth + 1, ids: &ids, count: &count) }
    }

    static func validID(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 120
            && value.range(of: #"^[A-Za-z][A-Za-z0-9_.-]*$"#, options: .regularExpression) != nil
    }
}

struct WorkshopFileRequest: Codable {
    var name: String? = nil
    var content: String? = nil
    var event: String? = nil
    var types: [String]? = nil

    static func decode(_ value: String, writing: Bool) throws -> Self {
        guard let bytes = value.data(using: .utf8), bytes.count <= 2_097_152 else { throw WorkshopError.invalid("文件操作内容过长。") }
        let request = try JSONDecoder().decode(Self.self, from: bytes)
        if writing {
            guard let name = request.name, !name.isEmpty, name.count <= 100,
                  !name.contains("/"), !name.contains("\\"), !name.hasPrefix("."),
                  let content = request.content, content.utf8.count <= 1_048_576 else {
                throw WorkshopError.invalid("导出文件无效。")
            }
        } else {
            guard let event = request.event, WorkshopManifest.validKey(event),
                  let types = request.types, !types.isEmpty, types.count <= 3,
                  types.allSatisfy({ ["json", "txt", "md"].contains($0) }) else { throw WorkshopError.invalid("导入文件请求无效。") }
        }
        return request
    }
}

/// API 9 images are opaque, instance-scoped resources, never file paths or URLs.
enum WorkshopImageReference {
    static func isValid(_ value: String) -> Bool {
        (value.hasPrefix("media:") && value.count == 42 && UUID(uuidString: String(value.dropFirst(6))) != nil) || (value.hasPrefix("asset:") && WorkshopManifest.validKey(String(value.dropFirst(6))))
    }
}
struct WorkshopImageRequest: Decodable {
    let event: String
    var context: String? = nil
    static func decode(_ value: String) throws -> Self {
        guard value.utf8.count <= 2048, let data = value.data(using: .utf8),
              let request = try? JSONDecoder().decode(Self.self, from: data), WorkshopManifest.validKey(request.event), (request.context?.count ?? 0) <= 120 else {
            throw WorkshopError.invalid("照片选择请求无效。")
        }
        return request
    }
}

struct WorkshopCoverText: Codable, Sendable { let caption: String; let value: String }

/// API 15 transports only the explicitly submitted text. Model configuration stays in the host.
struct WorkshopModelSource: Codable, Equatable, Sendable {
    let id: String
    let name: String
    let execution: String
    var dictionary: [String: String] { ["id": id, "name": name, "execution": execution] }
}

struct WorkshopModelRequest: Codable, Equatable, Sendable {
    static let maximumBytes = 131_072
    static let maximumInputBytes = 32_768
    static let maximumInstructionBytes = 4_096
    static let maximumOutputBytes = 65_536
    let requestID: String
    let sourceID: String
    /// An opaque revision of the caller's input data, not model credentials or configuration.
    let sourceFingerprint: String
    let input: String
    let instruction: String
    let event: String
    var metadata: String? = nil

    static func decode(_ value: String) throws -> Self {
        let bytes = Data(value.utf8)
        guard bytes.count <= maximumBytes,
              let object = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              Set(object.keys).isSubset(of: ["requestID", "sourceID", "sourceFingerprint", "input", "instruction", "event", "metadata"]),
              object.values.allSatisfy({ !($0 is NSNull) }) else { throw WorkshopError.invalid("模型请求格式或大小无效。") }
        let request = try JSONDecoder().decode(Self.self, from: bytes)
        guard WorkshopSurfaceNode.validID(request.requestID), WorkshopSurfaceNode.validID(request.sourceID),
              validFingerprint(request.sourceFingerprint), WorkshopManifest.validKey(request.event),
              !request.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              request.input.utf8.count <= maximumInputBytes,
              !request.instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              request.instruction.utf8.count <= maximumInstructionBytes,
              (request.metadata?.utf8.count ?? 0) <= 1_024 else { throw WorkshopError.invalid("模型请求字段超出范围。") }
        return request
    }

    static func validFingerprint(_ value: String) -> Bool {
        value.range(of: #"^[A-Za-z0-9_.:-]{1,128}$"#, options: .regularExpression) != nil
    }
}

enum WorkshopModelFailure: String, Codable, Error, Sendable {
    case unavailable, sourceChanged, outputTooLarge, interrupted, failed
    var message: String {
        switch self {
        case .unavailable: return "所选 AI 来源暂不可用，请检查来源后重试。"
        case .sourceChanged: return "AI 来源配置已变化，请重新选择来源后生成。"
        case .outputTooLarge: return "模型结果超过大小限制，原记录和已有小结保持不变。"
        case .interrupted: return "上次生成已中断，请点击重新生成；不会自动再次发送。"
        case .failed: return "模型生成失败，请检查来源或稍后重试；原记录和已有小结保持不变。"
        }
    }
}

struct WorkshopModelResponse: Codable, Equatable, Sendable {
    struct Failure: Codable, Equatable, Sendable {
        let code: WorkshopModelFailure
        let message: String
    }
    static let maximumBytes = 524_288
    let requestID: String
    let sourceID: String
    let sourceFingerprint: String
    let status: String
    let completedAt: String
    var metadata: String? = nil
    var text: String? = nil
    var error: Failure? = nil

    init(request: WorkshopModelRequest, text: String? = nil, failure: WorkshopModelFailure? = nil) {
        requestID = request.requestID; sourceID = request.sourceID; sourceFingerprint = request.sourceFingerprint
        metadata = request.metadata
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        completedAt = formatter.string(from: .now)
        status = failure == nil ? "success" : "error"
        self.text = failure == nil ? text : nil
        error = failure.map { Failure(code: $0, message: $0.message) }
    }

    static func decode(_ value: String) throws -> Self {
        let bytes = Data(value.utf8)
        guard bytes.count <= maximumBytes,
              let object = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              Set(object.keys).isSubset(of: ["requestID", "sourceID", "sourceFingerprint", "status", "completedAt", "metadata", "text", "error"]),
              object.values.allSatisfy({ !($0 is NSNull) }) else { throw WorkshopError.invalid("模型回调格式或大小无效。") }
        if let failure = object["error"] {
            guard let details = failure as? [String: Any], Set(details.keys) == ["code", "message"],
                  details.values.allSatisfy({ !($0 is NSNull) }) else { throw WorkshopError.invalid("模型错误回调无效。") }
        }
        let response = try JSONDecoder().decode(Self.self, from: bytes)
        guard WorkshopSurfaceNode.validID(response.requestID), WorkshopSurfaceNode.validID(response.sourceID),
              WorkshopModelRequest.validFingerprint(response.sourceFingerprint),
              response.completedAt.range(of: #"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z$"#, options: .regularExpression) != nil,
              WorkshopDate.parse(response.completedAt) != nil,
              (response.metadata?.utf8.count ?? 0) <= 1_024 else { throw WorkshopError.invalid("模型回调关联信息无效。") }
        if response.status == "success" {
            guard response.error == nil, let text = response.text,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  text.utf8.count <= WorkshopModelRequest.maximumOutputBytes else { throw WorkshopError.invalid("模型结果无效。") }
        } else {
            guard response.status == "error", response.text == nil, let error = response.error,
                  !error.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  error.message.utf8.count <= 500 else { throw WorkshopError.invalid("模型错误回调无效。") }
        }
        return response
    }

    func event(_ name: String) throws -> WorkshopSurfaceEvent {
        let value = String(decoding: try JSONEncoder().encode(self), as: UTF8.self)
        _ = try Self.decode(value)
        return .init(id: name, value: value, source: "model." + requestID, origin: "model")
    }
}

enum WorkshopModelContract {
    static func validateCallback(_ event: WorkshopSurfaceEvent, manifest: WorkshopManifest) throws {
        guard event.origin == "model" else { return }
        guard manifest.apiVersion >= 15, manifest.permissions.modelGeneration,
              manifest.presentation?.workspace == "app", WorkshopManifest.validKey(event.id) else {
            throw WorkshopError.invalid("模型回调需要 API 15 及对应权限。")
        }
        let response = try WorkshopModelResponse.decode(event.value)
        guard event.source == "model." + response.requestID else { throw WorkshopError.invalid("模型回调来源无效。") }
    }
    static func validateEffects(_ effects: [WorkshopEffect], manifest: WorkshopManifest, userAction: Bool, event: WorkshopSurfaceEvent?, authorizedPlatformOperation: Bool = false) throws {
        try WorkshopApplicationContract.validateEffects(effects, manifest: manifest, userAction: userAction, event: event)
        try WorkshopPlatformContract.validateEvent(event, manifest: manifest)
        guard !["model", "job", "ingress"].contains(event?.origin ?? "") || effects.isEmpty else { throw WorkshopError.invalid("模型、任务或接入回调不能执行外部操作。") }
        let operation = manifest.platform?.operations.first { $0.id == event?.operationID }
        if let operation { guard effects.allSatisfy({ operation.effects.contains($0.type) }) else { throw WorkshopError.invalid("effect 超过操作声明范围。") } }
        let platformModel = authorizedPlatformOperation && manifest.apiVersion >= 17 && ["schedule", "agent"].contains(event?.origin ?? "") && operation?.modelGeneration == true
        for effect in effects where effect.type == "model.request" {
            guard (userAction && (event == nil || event?.origin == "action")) || platformModel, manifest.apiVersion >= 15,
                  manifest.permissions.modelGeneration, manifest.presentation?.workspace == "app",
                  manifest.cardRenderer == "standard" else { throw WorkshopError.invalid("模型生成需要显式操作、API 15 及对应权限。") }
            _ = try WorkshopModelRequest.decode(effect.value)
        }
        for effect in effects where effect.type == "exec.request" {
            let request = try WorkshopExecRequest.decode(effect.value)
            guard manifest.apiVersion >= 17, operation?.localExecutionTaskID == request.taskID,
                  userAction && event?.origin == "action" || authorizedPlatformOperation && ["schedule", "agent"].contains(event?.origin ?? "") else { throw WorkshopError.invalid("本地任务需要已授权的固定操作。") }
        }
    }
}

/// Host-owned receipts prevent request replay. They never contain model input, instructions or keys.
/// Only a completed, uncommitted callback is retained for recovery.
@MainActor final class WorkshopModelRequestCoordinator {
    typealias Generator = @MainActor () async throws -> String
    typealias Delivery = @MainActor (WorkshopSurfaceEvent) async -> Bool
    private struct Receipt: Codable {
        let order: Int
        let requestID: String
        let sourceID: String
        let sourceFingerprint: String
        let event: String
        let metadata: String?
        var phase: String
        var response: WorkshopModelResponse?
        var request: WorkshopModelRequest {
            .init(requestID: requestID, sourceID: sourceID, sourceFingerprint: sourceFingerprint,
                  input: "", instruction: "", event: event, metadata: metadata)
        }
    }
    private struct Job {
        let requestID: String
        let token: UUID
        let task: Task<Void, Never>
    }
    private let directory: URL
    private var jobs: [UUID: Job] = [:]
    private var delivering = Set<String>()
    private var loaded = Set<UUID>()
    private var latest: [UUID: (id: String, order: Int)] = [:]

    init(directory: URL) { self.directory = directory }

    func submit(_ request: WorkshopModelRequest, instance: UUID, generate: @escaping Generator, deliver: @escaping Delivery) throws {
        _ = try WorkshopModelRequest.decode(String(decoding: JSONEncoder().encode(request), as: UTF8.self))
        try load(instance)
        if let receipt = try read(request.requestID, instance: instance) {
            guard receipt.sourceID == request.sourceID, receipt.sourceFingerprint == request.sourceFingerprint,
                  receipt.event == request.event, receipt.metadata == request.metadata else {
                throw WorkshopError.invalid("请求 ID 已被使用，重新生成请使用新的请求 ID。")
            }
            if jobs[instance]?.requestID == request.requestID { return }
            // A consumed ID cannot launch another model call, even after restarting the app.
            Task { await self.recover(receipt, instance: instance, deliver: deliver) }
            return
        }
        if let previous = jobs.removeValue(forKey: instance) {
            previous.task.cancel()
            if var old = try read(previous.requestID, instance: instance) {
                old.phase = "completed"; old.response = .init(request: old.request, failure: .interrupted)
                try write(old, instance: instance)
                Task { await self.recover(old, instance: instance, deliver: deliver) }
            }
        }
        let receipt = Receipt(order: (latest[instance]?.order ?? 0) + 1, requestID: request.requestID, sourceID: request.sourceID,
                              sourceFingerprint: request.sourceFingerprint, event: request.event,
                              metadata: request.metadata, phase: "pending")
        try write(receipt, instance: instance)
        latest[instance] = (request.requestID, receipt.order)
        let token = UUID()
        let task = Task { @MainActor [weak self] in
            // The containing state/event commit finishes before a completion can be delivered.
            await Task.yield()
            guard let self, !Task.isCancelled, self.jobs[instance]?.token == token else { return }
            let response: WorkshopModelResponse
            do {
                let text = try await generate()
                try Task.checkCancellation()
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw WorkshopModelFailure.failed }
                guard text.utf8.count <= WorkshopModelRequest.maximumOutputBytes else { throw WorkshopModelFailure.outputTooLarge }
                response = .init(request: request, text: text)
            } catch {
                response = .init(request: request, failure: error as? WorkshopModelFailure ?? .failed)
            }
            guard !Task.isCancelled, self.jobs[instance]?.token == token else { return }
            var completed = receipt
            completed.phase = "completed"; completed.response = response
            do {
                // Receipt persistence precedes delivery; a failed component save can be retried safely.
                try self.write(completed, instance: instance)
                self.jobs[instance] = nil
                await self.recover(completed, instance: instance, deliver: deliver)
            } catch {
                self.jobs[instance] = nil
                // The store journals this non-user callback before attempting a component save.
                if let event = try? response.event(request.event) { _ = await deliver(event) }
            }
        }
        jobs[instance] = Job(requestID: request.requestID, token: token, task: task)
    }

    func recover(instance: UUID, deliver: @escaping Delivery) async {
        guard (try? load(instance)) != nil else { return }
        let folder = directory.appendingPathComponent(instance.uuidString, isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where file.pathExtension == "json" {
            guard let receipt = try? read(String(file.deletingPathExtension().lastPathComponent), instance: instance),
                  jobs[instance]?.requestID != receipt.requestID else { continue }
            await recover(receipt, instance: instance, deliver: deliver)
        }
    }

    func cancel(instance: UUID) {
        guard let job = jobs.removeValue(forKey: instance) else { return }
        job.task.cancel()
        // Retain a pending receipt for an interrupted callback if this instance is re-enabled.
    }

    /// Checked again after the per-instance event queue, so a queued old result cannot win a race.
    func isCurrent(_ response: WorkshopModelResponse, instance: UUID) -> Bool {
        latest[instance]?.id == response.requestID
    }

    func eventForDelivery(_ event: WorkshopSurfaceEvent, instance: UUID) throws -> WorkshopSurfaceEvent {
        let response = try WorkshopModelResponse.decode(event.value)
        // An unavailable receipt directory must not block a safe terminal error from clearing pending.
        guard response.status == "success" else { return event }
        try load(instance)
        guard !isCurrent(response, instance: instance) else { return event }
        let request = WorkshopModelRequest(requestID: response.requestID, sourceID: response.sourceID,
                                          sourceFingerprint: response.sourceFingerprint, input: "", instruction: "",
                                          event: event.id, metadata: response.metadata)
        return try WorkshopModelResponse(request: request, failure: .interrupted).event(event.id)
    }

    private func recover(_ stored: Receipt, instance: UUID, deliver: @escaping Delivery) async {
        guard stored.phase == "pending" || stored.phase == "completed" else { return }
        let key = instance.uuidString + ":" + stored.requestID
        guard delivering.insert(key).inserted else { return }
        defer { delivering.remove(key) }
        var receipt = stored
        do {
            if latest[instance]?.id != receipt.requestID {
                receipt.phase = "completed"
                receipt.response = .init(request: receipt.request, failure: .interrupted)
                try write(receipt, instance: instance)
            }
            if receipt.phase == "pending" {
                receipt.phase = "completed"
                receipt.response = .init(request: receipt.request, failure: .interrupted)
                try write(receipt, instance: instance)
            }
            guard let response = receipt.response else { return }
            let event = try response.event(receipt.event)
            if await deliver(event) {
                receipt.phase = "delivered"; receipt.response = nil
                try? write(receipt, instance: instance)
            }
        } catch {
            // Receipt-path failure must not leave the component permanently pending.
            // Delivery owns its independent callback journal and never restarts a request.
            let response = receipt.response ?? WorkshopModelResponse(request: receipt.request, failure: .interrupted)
            if let event = try? response.event(receipt.event) { _ = await deliver(event) }
        }
    }

    private func file(_ requestID: String, instance: UUID) -> URL {
        directory.appendingPathComponent(instance.uuidString, isDirectory: true).appendingPathComponent(requestID + ".json")
    }
    private func load(_ instance: UUID) throws {
        guard !loaded.contains(instance) else { return }
        let folder = directory.appendingPathComponent(instance.uuidString, isDirectory: true)
        if FileManager.default.fileExists(atPath: folder.path) {
            for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "json" {
                guard let receipt = try read(file.deletingPathExtension().lastPathComponent, instance: instance) else { continue }
                if receipt.order > (latest[instance]?.order ?? 0) { latest[instance] = (receipt.requestID, receipt.order) }
            }
        }
        loaded.insert(instance)
    }
    private func read(_ requestID: String, instance: UUID) throws -> Receipt? {
        let url = file(requestID, instance: instance)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let bytes = try Data(contentsOf: url)
        guard bytes.count <= 786_432 else { throw WorkshopError.invalid("模型请求回执超过大小限制。") }
        let receipt = try JSONDecoder().decode(Receipt.self, from: bytes)
        guard receipt.order > 0, receipt.order < Int.max, receipt.requestID == requestID, WorkshopSurfaceNode.validID(receipt.requestID),
              WorkshopSurfaceNode.validID(receipt.sourceID), WorkshopManifest.validKey(receipt.event),
              WorkshopModelRequest.validFingerprint(receipt.sourceFingerprint),
              (receipt.metadata?.utf8.count ?? 0) <= 1_024,
              ["pending", "completed", "delivered", "superseded"].contains(receipt.phase) else { throw WorkshopError.invalid("模型请求回执无法读取。") }
        return receipt
    }
    private func write(_ receipt: Receipt, instance: UUID) throws {
        let url = file(receipt.requestID, instance: instance)
        let bytes = try JSONEncoder().encode(receipt)
        guard bytes.count <= 786_432 else { throw WorkshopError.invalid("模型请求回执超过大小限制。") }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                              attributes: [.posixPermissions: 0o700])
        try bytes.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}


private struct WorkshopPlatformCodingKey: CodingKey {
    let stringValue: String
    let intValue: Int? = nil
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}
private func workshopPlatformKeys(_ decoder: Decoder, _ allowed: Set<String>) throws {
    let keys = try decoder.container(keyedBy: WorkshopPlatformCodingKey.self).allKeys.map(\.stringValue)
    guard keys.allSatisfy(allowed.contains) else { throw WorkshopError.invalid("平台声明含有未支持字段；程序、密钥和授权必须由安装者管理。") }
}

extension WorkshopPlatformRecordProperty {
    init(from decoder: Decoder) throws {
        try workshopPlatformKeys(decoder, ["type", "maxLength", "minimum", "maximum"])
        let values = try decoder.container(keyedBy: CodingKeys.self)
        type = try values.decode(String.self, forKey: .type)
        maxLength = try values.decodeIfPresent(Int.self, forKey: .maxLength)
        minimum = try values.decodeIfPresent(Double.self, forKey: .minimum)
        maximum = try values.decodeIfPresent(Double.self, forKey: .maximum)
    }
}

extension WorkshopPlatformRecordSchema {
    init(from decoder: Decoder) throws {
        try workshopPlatformKeys(decoder, ["type", "properties", "required", "additionalProperties"])
        let values = try decoder.container(keyedBy: CodingKeys.self)
        type = try values.decode(String.self, forKey: .type)
        properties = try values.decode([String: WorkshopPlatformRecordProperty].self, forKey: .properties)
        required = try values.decodeIfPresent([String].self, forKey: .required)
        additionalProperties = try values.decode(Bool.self, forKey: .additionalProperties)
    }
}

extension WorkshopPlatformDataset {
    init(from decoder: Decoder) throws {
        try workshopPlatformKeys(decoder, ["id", "title", "recordSchema", "maxRecords"])
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        title = try values.decodeIfPresent(String.self, forKey: .title)
        recordSchema = try values.decode(WorkshopPlatformRecordSchema.self, forKey: .recordSchema)
        maxRecords = try values.decode(Int.self, forKey: .maxRecords)
    }
}

extension WorkshopPlatformOperation {
    init(from decoder: Decoder) throws {
        try workshopPlatformKeys(decoder, ["id", "title", "eventID", "origins", "effects", "localExecutionTaskID"])
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        title = try values.decodeIfPresent(String.self, forKey: .title)
        eventID = try values.decode(String.self, forKey: .eventID)
        origins = try values.decode([String].self, forKey: .origins)
        effects = try values.decode([String].self, forKey: .effects)
        localExecutionTaskID = try values.decodeIfPresent(String.self, forKey: .localExecutionTaskID)
    }
}

extension WorkshopPlatformSchedule {
    init(from decoder: Decoder) throws {
        try workshopPlatformKeys(decoder, ["id", "title", "operationID", "hour", "minute", "timeZone"])
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        title = try values.decodeIfPresent(String.self, forKey: .title)
        operationID = try values.decode(String.self, forKey: .operationID)
        hour = try values.decode(Int.self, forKey: .hour)
        minute = try values.decode(Int.self, forKey: .minute)
        timeZone = try values.decode(String.self, forKey: .timeZone)
    }
}

extension WorkshopLocalExecutionTask {
    init(from decoder: Decoder) throws {
        try workshopPlatformKeys(decoder, ["id", "title", "arguments", "stdin", "timeoutSeconds", "maxOutputBytes"])
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        title = try values.decodeIfPresent(String.self, forKey: .title)
        arguments = try values.decode([String].self, forKey: .arguments)
        stdin = try values.decodeIfPresent(String.self, forKey: .stdin)
        timeoutSeconds = try values.decode(Int.self, forKey: .timeoutSeconds)
        maxOutputBytes = try values.decode(Int.self, forKey: .maxOutputBytes)
    }
}

extension WorkshopPlatformDefinition {
    init(from decoder: Decoder) throws {
        try workshopPlatformKeys(decoder, ["datasets", "operations", "schedules", "localExecution"])
        let values = try decoder.container(keyedBy: CodingKeys.self)
        datasets = try values.decodeIfPresent([WorkshopPlatformDataset].self, forKey: .datasets)
        operations = try values.decode([WorkshopPlatformOperation].self, forKey: .operations)
        schedules = try values.decodeIfPresent([WorkshopPlatformSchedule].self, forKey: .schedules)
        localExecution = try values.decodeIfPresent([WorkshopLocalExecutionTask].self, forKey: .localExecution)
    }
}

extension WorkshopExecRequest {
    init(from decoder: Decoder) throws {
        try workshopPlatformKeys(decoder, ["requestID", "taskID"])
        let values = try decoder.container(keyedBy: CodingKeys.self)
        requestID = try values.decode(String.self, forKey: .requestID)
        taskID = try values.decode(String.self, forKey: .taskID)
    }
}

extension WorkshopManifest {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        version = try values.decode(String.self, forKey: .version)
        apiVersion = try values.decode(Int.self, forKey: .apiVersion)
        author = try values.decode(String.self, forKey: .author)
        description = try values.decode(String.self, forKey: .description)
        license = try values.decode(String.self, forKey: .license)
        symbol = try values.decode(String.self, forKey: .symbol)
        sizes = try values.decode([String].self, forKey: .sizes)
        refreshSeconds = try values.decode(Int.self, forKey: .refreshSeconds)
        permissions = try values.decode(WorkshopPermissions.self, forKey: .permissions)
        settings = try values.decodeIfPresent([WorkshopSetting].self, forKey: .settings)
        sources = try values.decodeIfPresent([String: WorkshopHTTPSource].self, forKey: .sources)
        presentation = try values.decodeIfPresent(WorkshopPresentation.self, forKey: .presentation)
        subscriptions = try values.decodeIfPresent([String].self, forKey: .subscriptions)
        task = try values.decodeIfPresent(WorkshopTaskDefinition.self, forKey: .task)
        appearance = try values.decodeIfPresent([String: String].self, forKey: .appearance)
        localSources = try values.decodeIfPresent([WorkshopLocalSource].self, forKey: .localSources)
        if values.contains(.platform) {
            guard apiVersion >= 17 else { throw WorkshopError.invalid("平台声明需要 API17。") }
            platform = try values.decode(WorkshopPlatformDefinition.self, forKey: .platform)
        } else { platform = nil }
        if values.contains(.application) {
            guard apiVersion >= 18 else { throw WorkshopError.invalid("应用声明需要 API18。") }
            application = try values.decode(WorkshopApplicationDefinition.self, forKey: .application)
        } else { application = nil }
    }
}

extension WorkshopApplicationDefinition {
    init(from decoder: Decoder) throws {
        try workshopPlatformKeys(decoder, ["runtime", "entry", "capabilities"])
        let values = try decoder.container(keyedBy: CodingKeys.self)
        runtime = try values.decode(String.self, forKey: .runtime)
        entry = try values.decodeIfPresent(String.self, forKey: .entry)
        capabilities = try values.decode([String].self, forKey: .capabilities)
    }
}
extension WorkshopApplicationBridgeRequest {
    init(from decoder: Decoder) throws {
        try workshopPlatformKeys(decoder, ["id", "method", "params", "sessionID", "epoch"])
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        method = try values.decode(String.self, forKey: .method)
        params = values.contains(.params) ? try values.decode([String: WorkshopJSON].self, forKey: .params) : [:]
        sessionID = try values.decodeIfPresent(String.self, forKey: .sessionID)
        epoch = try values.decodeIfPresent(String.self, forKey: .epoch)
    }
}
extension WorkshopPackage {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try values.decode(Int.self, forKey: .formatVersion)
        manifest = try values.decode(WorkshopManifest.self, forKey: .manifest)
        script = try values.decode(String.self, forKey: .script)
        assets = try values.decodeIfPresent([String: String].self, forKey: .assets)
        if values.contains(.webFiles) {
            guard manifest.apiVersion >= 18 else { throw WorkshopError.invalid("Web 文件需要 API18。") }
            webFiles = try values.decode([String: String].self, forKey: .webFiles)
        } else { webFiles = nil }
    }
}
