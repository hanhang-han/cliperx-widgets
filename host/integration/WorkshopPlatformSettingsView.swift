import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Uses the existing component details container; no separate window or web view.
struct WorkshopPlatformSettingsView: View {
    let instance: WidgetInstance
    let manifest: WorkshopManifest
    @ObservedObject var platform: WorkshopPlatformRuntime
    @State private var error: String?
    @State private var credentials: WorkshopIngressGrant?
    @State private var acceptsProgramPrivileges = false
    @State private var showsHistory = false
    @State private var modelEndpoint = ""
    @State private var modelName = ""
    @State private var modelKey = ""
    @State private var displayedDigest: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("实例能力与任务").font(.system(size: 12, weight: .semibold))
            Text("配置和凭据只属于当前实例。组件代码或执行程序变化后，需要重新确认对应授权。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let application = manifest.application {
                Toggle("启用此实例的应用能力", isOn: Binding(get: { platform.applicationEnabled(for: instance) }, set: { enabled in
                    attempt { try platform.setApplicationEnabled(enabled, instance: instance) }
                }))
                Text("运行方式：" + (application.runtime == "web" ? "Web 小应用" : "原生组件") + " · 声明能力：" + application.capabilities.map { ["state": "本地状态", "records": "记录管理", "attachments": "文件附件", "network": "网络请求", "timers": "应用内计时", "events": "实例事件", "navigation": "页面导航", "resources": "运行资源", "location": "近似位置", "background": "后台网络观察", "notifications": "本地通知"][$0] ?? $0 }.joined(separator: "、"))
                    .font(.caption2).foregroundStyle(.secondary)
                if application.capabilities.contains("location") {
                    Text("定位由 macOS 单独授权，只返回一次近似位置；隐藏或关闭应用时取消定位，不持续追踪。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                if application.capabilities.contains("background") {
                    Text("已配置的后台网络观察在 App 运行时继续；隐藏页面不停止，暂停运行或撤销授权会停止。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                if application.capabilities.contains("notifications") {
                    Text("本地通知需 macOS 单独授权，只在你开启提醒后使用；通知点击回到当前实例。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                if application.capabilities.contains("network") {
                    Text("允许的网络域名：" + manifest.permissions.network.joined(separator: "、"))
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Text("授权绑定当前组件代码。网络仅访问声明的域名；数据与附件仅属于当前实例；隐藏时前台计时器和连接暂停。")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Divider()
            }
            if manifest.permissions.modelGeneration {
                Picker("模型来源", selection: Binding(get: { platform.modelSourceID(for: instance) ?? "" }, set: { value in
                    attempt { try platform.setModelSource(value.isEmpty ? nil : value, instance: instance) }
                })) {
                    Text("选择自己的来源").tag("")
                    ForEach(platform.availableModelSources(for: instance), id: \.id) { source in Text(source.name).tag(source.id) }
                }
                Text("来源的账户与端点在宿主模型设置中管理；切换来源后，每日计划和 Agent 模型操作需要重新启用。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if manifest.permissions.modelGeneration {
                DisclosureGroup("当前实例的自有 AI") {
                    VStack(alignment: .leading, spacing: 6) {
                        TextField("兼容接口 HTTPS 地址，或 localhost 地址", text: $modelEndpoint)
                        TextField("模型名称", text: $modelName)
                        SecureField("API Key（只保存到 Keychain）", text: $modelKey)
                        Text("每个实例可以使用不同的端点、模型与账户。保存新来源会暂停原有模型计划并撤销相关后台授权。")
                            .font(.caption2).foregroundStyle(.secondary)
                        HStack {
                            Button("保存并选择") { attempt {
                                try platform.configureOwnModel(instance: instance, endpoint: modelEndpoint, model: modelName, apiKey: modelKey)
                                modelKey = ""
                            } }.disabled(modelEndpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || modelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            if platform.hasOwnModel(instance: instance) {
                                Button("撤销自有来源") { attempt { try platform.removeOwnModel(instance: instance) } }
                            }
                        }.controlSize(.small)
                    }.textFieldStyle(.roundedBorder)
                }.font(.caption)
                if platform.modelSourceID(for: instance) != nil && platform.modelSources(for: instance).isEmpty {
                    Text("已选模型来源不可用，请重新选择。任务不会自动切换到其他账户。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            if let tasks = manifest.platform?.localExecution, !tasks.isEmpty {
                Divider()
                Text("高级本机连接器").font(.system(size: 11, weight: .medium))
                Text("所选程序可使用你当前账户的文件、网络和程序权限，不受组件沙箱或工作目录限制。只选择你信任的程序与任务。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Toggle("我理解并允许这些程序权限", isOn: $acceptsProgramPrivileges).font(.caption)
                ForEach(tasks, id: \.id) { task in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(task.title ?? task.id).font(.caption)
                        Text(task.arguments.joined(separator: " · ")).font(.caption2).foregroundStyle(.secondary).textSelection(.enabled)
                        Text("超时 \(task.timeoutSeconds) 秒 · 输出上限 \(task.maxOutputBytes) 字节").font(.caption2).foregroundStyle(.secondary)
                        if let stdin = task.stdin, !stdin.isEmpty {
                            DisclosureGroup("查看固定标准输入 / 脚本") {
                                ScrollView { Text(stdin).font(.caption2.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 140)
                            }.font(.caption2)
                        }
                        HStack {
                            Text(platform.programDescription(taskID: task.id, instance: instance) ?? "尚未选择程序").font(.caption2).foregroundStyle(.secondary)
                            Spacer()
                            Button("选择程序…") { selectProgram(task) }.disabled(!acceptsProgramPrivileges)
                            if platform.hasProgram(taskID: task.id, instance: instance) {
                                Button("撤销") { attempt { try platform.removeProgram(taskID: task.id, instance: instance) } }
                            }
                        }
                    }
                }
            }
            ForEach(platform.scheduler.schedules.filter { $0.instanceID == instance.id }) { schedule in
                Toggle(isOn: Binding(get: {
                    platform.isScheduleEnabled(schedule)
                }, set: { enabled in attempt { try platform.setScheduleEnabled(schedule, instance: instance, enabled: enabled) } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(schedule.title ?? schedule.id)
                        Text(String(format: "%02d:%02d", schedule.hour, schedule.minute) + " · " + schedule.timeZoneID)
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }.font(.caption).toggleStyle(.switch).controlSize(.small)
            }
            if !(manifest.platform?.schedules ?? []).isEmpty {
                Text("仅 App 运行时执行。新启用从下一次到期开始；持续启用后错过的周期只合并补跑最近一期。启用同时允许操作读取此组件已声明并获准的资料。")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(manifest.platform?.operations ?? [], id: \.id) { operation in
                VStack(alignment: .leading, spacing: 4) {
                    if operation.origins.contains("user") {
                        Button("运行 · " + (operation.title ?? operation.id)) {
                            attempt { _ = try platform.run(operationID: operation.id, instance: instance) }
                        }.controlSize(.small)
                    }
                    if operation.origins.contains("agent") {
                        Toggle("允许 Agent · " + (operation.title ?? operation.id), isOn: Binding(get: {
                            platform.operationEnabled(operation.id, source: .agent, instance: instance)
                        }, set: { enabled in attempt {
                            try platform.setOperationEnabled(operation.id, source: .agent, instance: instance, enabled: enabled)
                        } })).font(.caption).toggleStyle(.switch).controlSize(.small)
                    }
                }
            }
            if manifest.platform?.operations.contains(where: { $0.origins.contains("agent") }) == true {
                Text("只有你已授权的可写 MCP 连接能调用启用的 Agent 操作；连接只能读取自己发起的任务结果。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if !(manifest.platform?.datasets ?? []).isEmpty {
                Divider()
                Toggle("启用本机内容接入", isOn: Binding(get: { platform.ingressEnabled }, set: { enabled in
                    attempt { try platform.setIngressEnabled(enabled) }
                })).font(.caption).toggleStyle(.switch).controlSize(.small)
                Text(platform.ingressServer.status).font(.caption2).foregroundStyle(.secondary)
                ForEach(manifest.platform?.datasets ?? [], id: \.id) { dataset in
                    Button("创建接入凭据 · " + (dataset.title ?? dataset.id)) {
                        attempt { credentials = try platform.createIngressGrant(instance: instance, datasetID: dataset.id, name: dataset.title ?? dataset.id) }
                    }.controlSize(.small)
                    HStack {
                        Button("导出记录") { attempt { try exportJSON(platform.exportDataset(instance: instance, datasetID: dataset.id), name: dataset.id + ".json") } }
                        Button("清空并撤销接入") { clearDataset(dataset) }
                    }.controlSize(.small)
                }
                if let credentials {
                    Text("凭据只显示本次，请交给你信任的本机程序。")
                        .font(.caption2).foregroundStyle(.secondary)
                    Text(credentials.endpoint).font(.caption2).textSelection(.enabled)
                    SecureField("接入令牌", text: .constant(credentials.token)).font(.caption2)
                    HStack {
                        Button("复制接入配置") {
                            let object: [String: String] = ["endpoint": credentials.endpoint, "token": credentials.token,
                                "instanceID": instance.id.uuidString, "datasetID": credentials.authorization.datasetID]
                            if let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(String(decoding: data, as: UTF8.self), forType: .string)
                            }
                        }
                        Button("隐藏凭据") { self.credentials = nil }
                    }.controlSize(.small)
                }
                ForEach(platform.ingressServer.authorizations.filter { $0.instanceID == instance.id }) { authorization in
                    HStack {
                        Text(authorization.name + " · " + authorization.datasetID).font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                        Button("撤销") { attempt { try platform.revokeIngress(authorization.id) } }.controlSize(.small)
                    }
                }
            }
            Button("导出当前实例任务记录") { attempt { try exportJSON(platform.exportJobs(instance: instance), name: "widget-jobs.json") } }.controlSize(.small)
            DisclosureGroup("任务记录", isExpanded: $showsHistory) {
                WorkshopJobListView(receipts: platform.jobs.receipts.filter { $0.instanceID == instance.id },
                    pendingCommitIDs: platform.jobs.pendingCommitIDs, onCancel: platform.cancel, onRetry: platform.retryDelivery)
            }.font(.caption)
            if platform.configurationNeedsSave {
                Button("重试保存能力配置") { attempt { try platform.retryConfigurationSave() } }.controlSize(.small)
            }
            if let value = error ?? platform.message ?? platform.jobs.message { Text(value).font(.caption2).foregroundStyle(.secondary).textSelection(.enabled) }
        }
        .onAppear {
            do { displayedDigest = try platform.identityDigest(instance: instance); try platform.reconcile() }
            catch { self.error = error.localizedDescription }
        }
        .onDisappear { credentials = nil; acceptsProgramPrivileges = false; modelKey = "" }
    }
    private func attempt(_ work: () throws -> Void) {
        do {
            guard let displayedDigest, try platform.identityDigest(instance: instance) == displayedDigest else {
                throw WorkshopPlatformError.invalid("组件代码已变化，请重新打开配置后确认当前版本。")
            }
            try work(); error = nil
        } catch { self.error = error.localizedDescription }
    }
    private func exportJSON(_ data: Data, name: String) throws {
        let panel = NSSavePanel(); panel.allowedContentTypes = [.json]; panel.nameFieldStringValue = name
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        try data.write(to: url, options: .atomic)
    }
    private func clearDataset(_ dataset: WorkshopPlatformDataset) {
        let alert = NSAlert()
        alert.messageText = "清空当前实例的“" + (dataset.title ?? dataset.id) + "”？"
        alert.informativeText = "将撤销该数据集全部接入凭据并清空已保存记录；此操作不能撤销。请先导出需要保留的记录。"
        alert.addButton(withTitle: "取消"); alert.addButton(withTitle: "清空并撤销接入")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        attempt { try platform.clearDataset(instance: instance, datasetID: dataset.id) }
    }
    private func selectProgram(_ task: WorkshopLocalExecutionTask) {
        let panel = NSOpenPanel()
        panel.title = "选择本机执行程序"
        panel.prompt = "绑定程序"
        panel.canChooseDirectories = false; panel.canChooseFiles = true; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        attempt { try platform.bindProgram(url, task: task, instance: instance, acknowledgesUnrestrictedAccess: acceptsProgramPrivileges) }
    }
}
