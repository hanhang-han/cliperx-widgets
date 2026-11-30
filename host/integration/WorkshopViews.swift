import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct CommunityWidgetCard: View {
    let instance: WidgetInstance
    let pluginID: String
    @ObservedObject private var store = WidgetWorkshopStore.shared
    @ObservedObject private var ai = IslandAIWorkspace.shared
    @ObservedObject private var basket = PasteQueueService.shared
    @ObservedObject private var monitor = ClipboardMonitor.shared
    @ObservedObject private var preferences = IslandWidgetPreferences.shared
    @ObservedObject private var plugins = WidgetPluginRegistry.shared
    @ObservedObject private var workspace = IslandWorkspaceState.shared
    @ObservedObject private var runtime: WorkshopInstanceRuntime
    @State private var showsDetails = false
    let isVisible: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.islandWidgetTint) private var tint
    @Environment(\.workshopContentVisible) private var containerVisible

    init(instance: WidgetInstance, pluginID: String, isVisible: Bool = true) {
        self.instance = instance
        self.pluginID = pluginID
        self.isVisible = isVisible
        runtime = WidgetWorkshopStore.shared.runtime(instance.id)
    }

    private var manifest: WorkshopManifest? { store.manifest(pluginID) }
    private var taskMode: IslandAIMode? {
        guard let manifest,
              let id = plugins.workspaceID(for: manifest, action: runtime.snapshot?.primaryAction) else { return nil }
        return IslandAIMode(rawValue: id)
    }
    private var isActive: Bool {
        if case .plugin(let id, _) = workspace.activeWorkspace, id == instance.id { return true }
        return ai.active?.id == instance.id || (basket.isOpen && manifest?.permissions.collectionBasket == true)
    }

    var body: some View {
        Button {
            if showsDetails { showsDetails = false; return }
            if manifest == nil {
                IslandWorkspaceState.shared.show(.widgets)
                store.isPresented = true
            } else if manifest?.presentation?.popover == true, !store.disabled.contains(pluginID) {
                WorkshopSurfacePresentation.shared.open(instance)
            } else if store.isDevelopmentPackage(pluginID), runtime.error != nil {
                showsDetails = true
            } else if manifest?.permissions.powerManagement == true {
                showsDetails = true
            } else if manifest?.presentation?.workspace != nil, !store.disabled.contains(pluginID) {
                plugins.activate(instance)
            } else if let primary = runtime.snapshot?.primaryAction, !store.disabled.contains(pluginID) {
                if !plugins.activate(instance, action: primary) {
                    Task { await store.refresh(instance: instance, action: primary) }
                }
            } else {
                showsDetails = true
            }
        } label: {
            cardContent
                .environment(\.workshopContentVisible, isVisible && containerVisible)
        }
        .buttonStyle(IslandCardButtonStyle())
        .disabled(runtime.performingAction && !showsDetails)
        .overlay {
            if isActive {
                RoundedRectangle(cornerRadius: preferences.skin.widgetRadius)
                    .strokeBorder(preferences.skin.accentEdge, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: monitor.islandState) { _, state in if state != .expanded { showsDetails = false } }
        .contextMenu { Button("详情与配置") { showsDetails = true } }
        .accessibilityLabel("社区组件，" + (manifest?.name ?? pluginID))
        .onChange(of: isVisible) { _, visible in if !visible { showsDetails = false } }
        .onChange(of: store.configurationRequest) { _, requested in
            guard requested == instance.id else { return }
            store.configurationRequest = nil
            showsDetails = true
        }
        .task(id: isVisible ? runtime.snapshot?.countdownTo : nil) {
            guard manifest?.apiVersion ?? 0 < 10 else { return }
            guard isVisible, let value = runtime.snapshot?.countdownTo, let deadline = WorkshopDate.parse(value) else { return }
            do { try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow))) }
            catch { return }
            while runtime.busy {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
            await store.refresh(instance: instance)
        }
        .islandPopover(isPresented: $showsDetails) {
            CommunityWidgetDetails(instance: instance, pluginID: pluginID, runtime: runtime)
        }
    }

    private var cardTitle: String {
        let title = runtime.snapshot?.title ?? manifest?.name ?? pluginID
        return title
    }

    private var cardSymbol: String {
        if manifest?.permissions.collectionBasket == true {
            return basket.queueIDs.isEmpty ? "tray" : "tray.full"
        }
        return runtime.snapshot?.symbol ?? manifest?.symbol ?? "puzzlepiece.extension"
    }

    @ViewBuilder private var cardContent: some View {
        let style = (manifest?.appearance ?? [:]).merging(instance.appearance ?? [:]) { _, new in new }
        let assets = store.package(pluginID)?.assets ?? [:]
        if let snapshot = runtime.snapshot, let readings = snapshot.readings, !store.disabled.contains(pluginID) {
            WorkshopReadingsCard(readings: readings, symbol: snapshot.symbol ?? manifest?.symbol ?? "chart.bar", style: style)
                .workshopCardAppearance(style: style, assets: assets, value: snapshot.value)
                .help([snapshot.title, snapshot.subtitle, runtime.error].compactMap { $0 }.joined(separator: "\n"))
        } else if let snapshot = runtime.snapshot, snapshot.image != nil || snapshot.coverText != nil, !store.disabled.contains(pluginID) {
            WorkshopImageCard(reference: snapshot.image, instance: instance.id, library: store.images,
                              title: snapshot.title, value: snapshot.value, subtitle: snapshot.subtitle,
                              embedded: snapshot.image.flatMap { $0.hasPrefix("asset:") ? assets[String($0.dropFirst(6))] : nil }, coverText: snapshot.coverText, style: style)
                .workshopCardAppearance(style: style, assets: assets, value: snapshot.value)
                .help([snapshot.title, snapshot.value, snapshot.subtitle, runtime.error].compactMap { $0 }.joined(separator: "\n"))
        } else if !style.isEmpty, let snapshot = runtime.snapshot, !store.disabled.contains(pluginID),
           runtime.error == nil || store.isDevelopmentPackage(pluginID) {
            let reading = taskMode.map { taskReading(mode: $0, compact: instance.size == .small) }
                ?? (runtime.performingAction || ai.busy(id: instance.id) ? "处理中" : snapshot.value)
            WorkshopAppearanceCard(title: snapshot.title, value: reading, subtitle: snapshot.subtitle, countdownTo: snapshot.countdownTo,
                                   symbol: snapshot.symbol ?? manifest?.symbol ?? "puzzlepiece.extension", style: style,
                                   assets: store.package(pluginID)?.assets ?? [:])
                .help([snapshot.title, snapshot.value, snapshot.subtitle].compactMap { $0 }.joined(separator: "\n"))
        } else { defaultCardContent }
    }

    private var defaultCardContent: some View {
        WidgetCardContent(title: cardTitle, compactTitle: runtime.snapshot?.compactTitle, symbol: cardSymbol,
                          isActive: isActive, isWorkspace: manifest?.workspaceRenderer != nil) { compact in
            cardStatus(compact: compact)
        }
        .help([cardTitle, runtime.snapshot?.value, runtime.snapshot?.subtitle, runtime.error]
            .compactMap { $0 }.joined(separator: "\n"))
    }

    @ViewBuilder private func cardStatus(compact: Bool) -> some View {
        if store.disabled.contains(pluginID) {
            Text("已停用")
        } else if manifest == nil {
            Text(compact ? "待安装" : "安装组件")
        } else if manifest?.permissions.collectionBasket == true && runtime.snapshot?.primaryAction == "open" {
            HStack(spacing: 4) {
                Text(basket.queueIDs.isEmpty ? (compact ? "空" : "暂无内容") : "\(basket.queueIDs.count) 条")
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: basket.queueIDs.count)
                if basket.isQueueMode {
                    Circle().fill(tint.accent).frame(width: 4, height: 4).accessibilityHidden(true)
                }
            }
        } else if let taskMode {
            Text(taskReading(mode: taskMode, compact: compact))
        } else if runtime.error != nil && (!store.isDevelopmentPackage(pluginID) || runtime.snapshot == nil) {
            Text("更新失败")
        } else if runtime.performingAction || ai.busy(id: instance.id) {
            Text("处理中")
        } else if let active = ai.active, active.id == instance.id {
            Text(active.mode == .text ? active.action.title : (active.selected.isEmpty ? "待提问" : "已选 \(active.selected.count) 条"))
        } else if let snapshot = runtime.snapshot {
            let now = Date.now
            if let target = snapshot.countdownTo.flatMap(WorkshopDate.parse), target > now {
                Text(timerInterval: now...target, countsDown: true)
            } else {
                Text(snapshotReading(snapshot.value, compact: compact))
                    .opacity(runtime.busy ? 0.55 : 1)
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: snapshot.value)
            }
        } else {
            Text("读取中")
        }
    }

    private func taskReading(mode: IslandAIMode, compact: Bool) -> String {
        let session = ai.session(id: instance.id, mode: mode)
        if mode == .context {
            if session.busy { return "回答中" }
            if session.loadingHistory { return "读取中" }
            if session.contextFailure != nil || !session.historyError.isEmpty { return "需重试" }
            if !session.selected.isEmpty { return "已选 \(session.selected.count) 项" }
            return session.hasResults ? (compact ? "继续" : "继续提问") : "待提问"
        }
        if session.busy { return compact ? "处理中" : "\(session.action.title)中" }
        if let result = session.currentResult {
            return result.isComplete ? (compact ? "已完成" : "处理完成") : "未完成"
        }
        return session.selected.isEmpty ? (compact ? "待处理" : "等待文本") : session.action.title
    }

    private func snapshotReading(_ value: String, compact: Bool) -> String {
        guard compact else { return value }
        if manifest?.permissions.aiUsage == true, value.hasPrefix("剩余 ") {
            return "剩 " + value.dropFirst(3)
        }
        if manifest?.permissions.powerManagement == true {
            switch value {
            case "等待 Codex": return "等待任务"
            case "等待管理员授权": return "待授权"
            default: return value.replacingOccurrences(of: " 个任务执行中", with: " 执行中")
            }
        }
        return value
    }

}

private struct CommunityWidgetDetails: View {
    @ObservedObject private var activities = IslandActivityController.shared
    let instance: WidgetInstance
    let pluginID: String
    @ObservedObject var runtime: WorkshopInstanceRuntime
    @ObservedObject private var store = WidgetWorkshopStore.shared
    @ObservedObject private var preferences = IslandWidgetPreferences.shared
    @Environment(\.islandDismissPopover) private var dismiss
    @State private var values: [String: String]
    @State private var showsConfiguration = true
    @State private var showsMoreInformation = false

    init(instance: WidgetInstance, pluginID: String, runtime: WorkshopInstanceRuntime) {
        self.instance = instance
        self.pluginID = pluginID
        self.runtime = runtime
        _values = State(initialValue: instance.settings)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            IslandPopoverHeader(title: store.manifest(pluginID)?.name ?? runtime.snapshot?.title ?? pluginID)
            IslandBoundedScroll(maximumHeight: IslandTaskLayout.popoverHeightLimit - 112) {
                VStack(alignment: .leading, spacing: 10) {
                    if store.manifest(pluginID)?.presentation?.islandActivity == true {
                        Toggle("在刘海显示活动", isOn: Binding(get: { !activities.isMuted(instance.id) }, set: { activities.mute(instance.id, !$0) }))
                            .font(.system(size: 11)).toggleStyle(.switch).controlSize(.small)
                    }

                    if let snapshot = runtime.snapshot {
                        if store.manifest(pluginID)?.permissions.powerManagement != true || showsMoreInformation {
                            Group {
                                let now = Date.now
                                if let target = snapshot.countdownTo.flatMap(WorkshopDate.parse), target > now {
                                    Text(timerInterval: now...target, countsDown: true)
                                } else { Text(snapshot.value) }
                            }
                            .font(.system(size: 13, weight: .medium)).monospacedDigit()
                            if let subtitle = snapshot.subtitle {
                                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                            WorkshopContentBlocks(blocks: snapshot.blocks ?? [])
                            ForEach(snapshot.details ?? []) { row in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(row.label).foregroundStyle(.secondary)
                                    Text(row.value).textSelection(.enabled)
                                }
                                .font(.system(size: 11))
                            }
                        }
                        if let actions = snapshot.actions, !actions.isEmpty {
                            actionGroup(store.manifest(pluginID)?.permissions.powerManagement == true && !showsMoreInformation
                                        ? actions.filter { ["automatic", "manual", "off"].contains($0.id) } : actions)
                        }
                    }
                    if let manifest = store.manifest(pluginID), !manifest.permissions.calendar.isEmpty || !manifest.permissions.reminders.isEmpty {
                        Button("授权已声明的日历与提醒读取…") {
                            Task {
                                await WorkshopCapabilityService.shared.requestAuthorization(permissions: manifest.permissions)
                                await store.refresh(instance: instance)
                            }
                        }.font(.caption)
                    }
                    if let manifest = store.manifest(pluginID), manifest.platform != nil || manifest.application != nil {
                        Divider()
                        WorkshopPlatformSettingsView(instance: instance, manifest: manifest, platform: store.platform)
                    }
                    if let error = runtime.error {
                        Text(error).font(.system(size: 11)).foregroundStyle(IslandTint.rose.foreground(in: preferences.skin)).textSelection(.enabled)
                    }
                    if showsConfiguration, let manifest = store.manifest(pluginID), !(manifest.settings ?? []).isEmpty || !(manifest.localSources ?? []).isEmpty {
                        Divider()
                        ForEach(manifest.settings ?? []) { field in
                            WorkshopFieldEditor(field: field, value: Binding(
                                get: { values[field.key] ?? field.defaultValue },
                                set: { values[field.key] = $0 }), secretWidgetID: manifest.id, secretInstanceID: manifest.apiVersion >= 17 ? instance.id : nil)
                        }
                        ForEach(manifest.localSources ?? [], id: \.id) { source in
                            WorkshopLocalSourceEditor(source: source, instanceID: instance.id, manifest: manifest)
                        }
                    }
                }
                .padding(.horizontal, 2).padding(.vertical, 10)
            }
            HStack {
                if runtime.performingAction { ProgressView().controlSize(.mini) }
                Menu {
                    Button("刷新") { Task { await store.refresh(instance: instance) } }.disabled(runtime.busy)
                    if !(store.manifest(pluginID)?.settings ?? []).isEmpty {
                        Button(showsConfiguration ? "收起组件配置" : "组件配置…") { showsConfiguration.toggle() }
                    }
                    if store.manifest(pluginID)?.permissions.powerManagement == true {
                        Button(showsMoreInformation ? "收起运行详情" : "运行详情与合盖设置…") { showsMoreInformation.toggle() }
                    }
                    if store.manifest(pluginID)?.cardRenderer == "standard" {
                        Button("自定义外观…") {
                            if let manifest = store.manifest(pluginID) {
                                WorkshopAppearanceWindow.show(instance: preferences.configuration.widgets.first(where: { $0.id == instance.id }) ?? instance,
                                                              manifest: manifest, snapshot: runtime.snapshot)
                            }
                        }.accessibilityLabel("自定义组件外观")
                    }
                    Divider()
                    Button(store.disabled.contains(pluginID) ? "启用组件" : "停用组件") {
                        store.setEnabled(pluginID, enabled: store.disabled.contains(pluginID))
                    }
                } label: {
                    V3DesignIcon(name: "more", size: 16).frame(width: 24, height: 24)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("更多组件操作")
                Spacer(minLength: 0)
                if showsConfiguration, !(store.manifest(pluginID)?.settings ?? []).isEmpty {
                    Button("保存") { preferences.configure(instance.id, settings: values) }
                        .buttonStyle(IslandControlStyle(role: .primary))
                        .disabled((store.manifest(pluginID)?.settings ?? []).contains { (try? $0.validateValue(values[$0.key] ?? $0.defaultValue)) == nil })
                }
            }
            .font(.system(size: 11)).padding(.top, 4)
        }
        .islandPopoverSurface(width: 300)
    }

    private func actionGroup(_ actions: [WorkshopAction]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                if index > 0, action.group != actions[index - 1].group { Divider() }
                if let group = action.group, index == 0 || group != actions[index - 1].group {
                    Text(group).font(.caption).foregroundStyle(.secondary)
                }
                actionButton(action)
            }
        }
    }

    private func actionButton(_ action: WorkshopAction) -> some View {
        let power = store.manifest(pluginID)?.permissions.powerManagement == true
        let modeNames = ["automatic": "自动", "manual": "手动开启", "off": "关闭"]
        return IslandPopoverRow(title: power ? modeNames[action.id] ?? action.title : action.title,
                                symbol: power ? "awake" : "open",
                                detail: power && action.id == "automatic" ? "跟随当前任务" : nil,
                                selected: power && WorkshopKeepAwakeService.shared.mode.rawValue == action.id) {
                Task {
                    await store.refresh(instance: instance, action: action.id)
                    if power, modeNames[action.id] != nil, runtime.error == nil { dismiss() }
                }
            }
            .disabled(runtime.performingAction || store.disabled.contains(pluginID)
                || (store.isDevelopmentPackage(pluginID) && runtime.error != nil))
    }
}

struct WidgetWorkshopView: View {
    var isEmbedded = false
    @ObservedObject private var store = WidgetWorkshopStore.shared
    @ObservedObject private var preferences = IslandWidgetPreferences.shared
    @Environment(\.dismiss) private var dismiss
    @State private var page: Int
    @State private var query = ""
    @State private var pendingUninstall: WorkshopManifest?
    @State private var configuredWidget: WidgetInstance?
    @State private var confirmDevelopment = false

    init(isEmbedded: Bool = false) {
        self.isEmbedded = isEmbedded
        _page = State(initialValue: isEmbedded ? 0 : 2)
    }

    private var layoutPages: [WidgetDisplayPage] {
        preferences.configuration.displayPages(columnsPerWing: preferences.columnsPerWing)
    }

    private var searchQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            header
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { sourcePicker; Spacer(minLength: 0); searchField }
                VStack(alignment: .leading, spacing: 10) { sourcePicker; searchField }
            }
            .padding(.horizontal, 20).padding(.bottom, 14)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) { pageContent }
                    .id(page)
                    .padding(.horizontal, 20).padding(.bottom, 16)
            }
            .scrollIndicators(.never)
            if page == 2, store.usingCachedCatalog {
                Text("正在显示本机缓存，安装时会重新检查发布状态。")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.bottom, 10)
            }
            if page == 1, let error = store.developmentErrors.first {
                Text(store.developmentErrors.count > 1 ? "\(error)（共 \(store.developmentErrors.count) 项）" : error)
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.bottom, 10)
            }
            if let message = store.message {
                Text(message).font(.system(size: 11)).foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.bottom, 10)
            }
            if !isEmbedded {
                HStack {
                    Link("开发与上传", destination: URL(string: "https://cliperx.com/workshop/develop")!)
                    Spacer()
                    Text("\(preferences.configuration.widgets.count) 个组件 · \(layoutPages.count) 页")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
                .font(.system(size: 11)).padding(20)
            }
        }
        .font(.system(size: 12))
        .frame(width: isEmbedded ? nil : 620, height: isEmbedded ? nil : 520)
        .frame(maxWidth: isEmbedded ? .infinity : nil, maxHeight: isEmbedded ? .infinity : nil)
        .background(isEmbedded ? SettingsFormPalette.pane : preferences.skin.workspace)
        .foregroundStyle(.primary)
        .environment(\.colorScheme, preferences.skin.scheme)
        .task(id: page) { if page == 2 { await store.refreshCatalog() } }
        .sheet(item: $store.pendingInstall) { pending in WorkshopInstallView(pending: pending) }
        .sheet(item: $configuredWidget) { instance in
            VStack(alignment: .trailing, spacing: 0) {
                Button("完成") { configuredWidget = nil }
                    .buttonStyle(.borderless).padding(.horizontal, 20).padding(.top, 16)
                CommunityWidgetDetails(instance: instance, pluginID: instance.kind.pluginID,
                                       runtime: store.runtime(instance.id))
            }
        }
        .alert("卸载组件？", isPresented: Binding(get: { pendingUninstall != nil }, set: { if !$0 { pendingUninstall = nil } })) {
            Button("取消", role: .cancel) { pendingUninstall = nil }
            Button("卸载", role: .destructive) {
                if let manifest = pendingUninstall {
                    do { try store.uninstall(manifest.id) } catch { store.message = error.localizedDescription }
                }
                pendingUninstall = nil
            }
        } message: { Text("重新安装后会恢复原有布局和配置。") }
        .alert("启用本地组件开发？", isPresented: $confirmDevelopment) {
            Button("取消", role: .cancel) {}
            Button("启用并打开文件夹") { setDevelopmentEnabled(true) }
        } message: {
            Text("灵剪会自动运行此文件夹中的组件及后续改动，并按组件清单开放宿主能力。请只放入你信任的源码。")
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            if !isEmbedded { Text("小组件").font(.system(size: 15, weight: .semibold)) }
            Button(action: editLayout) {
                Label("编辑布局", systemImage: "slider.horizontal.3")
            }
            .accessibilityIdentifier("widgets.manage.edit-layout")
            if page == 0, preferences.canUndo {
                Button { preferences.undo() } label: { Label("撤销", systemImage: "arrow.uturn.backward") }
            }
            Spacer(minLength: 0)
            Button("导入组件…", action: importPackage)
            Menu("本地开发") {
                if store.developmentEnabled {
                    Button("打开开发文件夹", action: openDevelopmentDirectory)
                    Button("关闭自动加载") { setDevelopmentEnabled(false) }
                } else {
                    Button("启用自动加载…") { confirmDevelopment = true }
                }
            }
            if page == 2 {
                Button { Task { await store.refreshCatalog() } } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(store.loading).accessibilityLabel("刷新创意工坊")
                if store.downloading { Button("取消下载") { store.cancelDownload() } }
            }
            if page == 0 {
                Menu {
                    Button("恢复默认布局") { preferences.restoreDefaults() }
                } label: { Image(systemName: "ellipsis").frame(width: 24, height: 24) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("小组件栏更多操作")
            }
            if !isEmbedded {
                Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 24, height: 24) }
                    .accessibilityLabel("关闭小组件管理")
            }
        }
        .buttonStyle(.borderless).padding(20)
    }

    private var sourcePicker: some View {
        Picker("小组件管理范围", selection: $page) {
            Text("栏中组件").tag(0)
            Text("已安装").tag(1)
            Text("创意工坊").tag(2)
        }
        .pickerStyle(.segmented).fixedSize()
        .accessibilityIdentifier("widgets.manage.source")
    }

    private var searchField: some View {
        TextField("搜索小组件", text: $query)
            .textFieldStyle(.roundedBorder).frame(width: 160)
            .accessibilityLabel("搜索小组件")
    }

    @ViewBuilder private var pageContent: some View {
        switch page {
        case 0:
            if preferences.configuration.widgets.isEmpty {
                emptyState("小组件栏还没有组件", detail: "在“已安装”中选择组件，添加到栏中。")
            } else if !preferences.configuration.widgets.contains(where: matchesWidget) {
                emptyState("没有匹配的小组件")
            } else {
                ForEach(Array(layoutPages.enumerated()), id: \.element.id) { index, layoutPage in
                    let widgets = layoutPage.widgets.filter(matchesWidget)
                    if !widgets.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("第 \(index + 1) 页").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                            ForEach(widgets) { instance in layoutRow(instance) }
                        }
                    }
                }
            }
        case 1:
            let installed = store.installed.filter(matches)
            let restorable = store.restorable.filter(matches)
            ForEach(installed) { manifest in installedRow(manifest) }
            if !restorable.isEmpty {
                Text("可恢复的内置组件").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                ForEach(restorable) { manifest in
                    HStack(spacing: 12) {
                        identity(manifest)
                        Spacer(minLength: 8)
                        Button("安装") {
                            do { try store.restoreBundled(manifest.id) }
                            catch { store.message = error.localizedDescription }
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(14).background { rowSurface }
                }
            }
            if installed.isEmpty && restorable.isEmpty { emptyState("没有匹配的小组件") }
        default:
            let entries = store.catalog.filter { matches($0.manifest) }
            let unavailable = store.unavailableComponents.filter { searchQuery.isEmpty || ($0.name + $0.id).localizedCaseInsensitiveContains(searchQuery) }
            ForEach(entries) { entry in catalogRow(entry) }
            ForEach(unavailable) { entry in
                VStack(alignment: .leading, spacing: 5) {
                    Text(entry.name).font(.system(size: 13, weight: .medium))
                    Text(entry.reason).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(14).background { rowSurface }
            }
            if store.catalog.isEmpty && store.unavailableComponents.isEmpty {
                emptyState(store.loading ? "正在读取创意工坊…" : "暂时无法读取组件目录",
                           detail: store.loading ? nil : "可刷新重试，或导入本地组件包。")
            } else if entries.isEmpty && unavailable.isEmpty { emptyState("没有匹配的小组件") }
        }
    }

    private func matches(_ manifest: WorkshopManifest) -> Bool {
        searchQuery.isEmpty || (manifest.name + manifest.description + manifest.author + manifest.id)
            .localizedCaseInsensitiveContains(searchQuery)
    }

    private func matchesWidget(_ instance: WidgetInstance) -> Bool {
        if let manifest = store.manifest(instance.kind.pluginID) ?? store.bundledPackages[instance.kind.pluginID]?.manifest {
            return matches(manifest)
        }
        return searchQuery.isEmpty || preferences.title(for: instance.kind).localizedCaseInsensitiveContains(searchQuery)
    }

    @ViewBuilder private var rowSurface: some View {
        if isEmbedded { SettingsFormSurface(level: .inset, radius: 10) }
        else { SkinSurface(role: .widget).clipShape(RoundedRectangle(cornerRadius: 12)) }
    }

    private func emptyState(_ title: String, detail: String? = nil) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "square.grid.2x2").font(.system(size: 24)).foregroundStyle(.secondary)
            Text(title).font(.system(size: 13, weight: .medium))
            if let detail { Text(detail).font(.system(size: 12)).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 40)
    }

    private func layoutRow(_ instance: WidgetInstance) -> some View {
        let id = instance.kind.pluginID
        let manifest = store.manifest(id)
        return HStack(spacing: 12) {
            Image(systemName: manifest?.symbol ?? instance.kind.symbol)
                .font(.system(size: 20)).frame(width: 36, height: 38)
            VStack(alignment: .leading, spacing: 5) {
                Text(preferences.title(for: instance.kind)).font(.system(size: 13, weight: .medium))
                HStack(spacing: 8) {
                    Text(instance.size.title)
                    if manifest == nil { Text("未安装") }
                    else if store.disabled.contains(id) { Text("已停用") }
                }
                .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button("定位") { locate(instance) }.buttonStyle(.borderless)
                .accessibilityLabel("定位" + preferences.title(for: instance.kind))
            Menu {
                ForEach(preferences.supportedSizes(for: instance.kind)) { size in
                    Button { preferences.resize(instance.id, to: size) } label: {
                        Label(size.title, systemImage: size == instance.size ? "checkmark" : "rectangle")
                    }
                }
                Divider()
                Button("向前移动") { preferences.move(instance.id, offset: -1) }
                    .disabled(preferences.configuration.widgets.first?.id == instance.id)
                Button("向后移动") { preferences.move(instance.id, offset: 1) }
                    .disabled(preferences.configuration.widgets.last?.id == instance.id)
                Button("移到上一页") { preferences.moveToAdjacentPage(instance.id, direction: -1) }
                    .disabled(layoutPages.first?.widgets.contains(where: { $0.id == instance.id }) == true)
                Button("移到下一页") { preferences.moveToAdjacentPage(instance.id, direction: 1) }
                if !(manifest?.settings ?? []).isEmpty {
                    Divider()
                    Button("配置…") { configuredWidget = instance }
                }
                Divider()
                Button("从栏中移除") { preferences.remove(instance.id) }
            } label: { Image(systemName: "ellipsis").frame(width: 26, height: 26) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("管理" + preferences.title(for: instance.kind))
        }
        .padding(12).background { rowSurface }
    }

    private func identity(_ manifest: WorkshopManifest) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: manifest.symbol).font(.system(size: 23))
                .frame(width: 42, height: 42)
                .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 5) {
                Text(manifest.name).font(.system(size: 13, weight: .medium))
                Text(manifest.description).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                Text("\(manifest.author) · v\(manifest.version)")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
    }

    private func catalogRow(_ entry: WorkshopCatalogEntry) -> some View {
        HStack(spacing: 14) {
            identity(entry.manifest)
            Spacer(minLength: 8)
            VStack(spacing: 7) {
                Button(store.manifest(entry.id) == nil ? "安装" : (store.manifest(entry.id)?.version == entry.manifest.version ? "已安装" : "更新")) {
                    Task { await store.download(entry) }
                }
                .buttonStyle(.bordered)
                .disabled(store.loading || store.manifest(entry.id)?.version == entry.manifest.version)
                Link("详情", destination: URL(string: "https://cliperx.com/workshop/\(entry.id)")!).font(.system(size: 10))
            }
        }
        .padding(14).background { rowSurface }
    }

    private func installedRow(_ manifest: WorkshopManifest) -> some View {
        let count = preferences.configuration.widgets.filter { $0.kind.pluginID == manifest.id }.count
        let disabled = store.disabled.contains(manifest.id)
        let isDevelopment = store.isDevelopmentPackage(manifest.id)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                identity(manifest)
                if isDevelopment {
                    Text("本地开发").font(.system(size: 10)).foregroundStyle(.secondary)
                }
                if let reason = store.revocationReason(manifest.id) {
                    Text("此版本已撤销 · \(reason)").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 8) {
                Button(count > 0 && !manifest.allowsMultipleInstances ? "已添加" : "添加到栏中") {
                    if preferences.addCommunity(manifest) { store.message = "已添加“\(manifest.name)”。" }
                    else { store.message = preferences.layoutMessage }
                }
                .buttonStyle(.bordered).disabled(!preferences.canAdd(.plugin(manifest.id)) || store.revocationReason(manifest.id) != nil)
                if count > 0 { Text("栏中 \(count) 个").font(.system(size: 10)).foregroundStyle(.secondary) }
                HStack(spacing: 12) {
                    Button(disabled ? "启用" : "停用") { store.setEnabled(manifest.id, enabled: disabled) }
                        .disabled(store.revocationReason(manifest.id) != nil)
                    if isDevelopment {
                        Button("在 Finder 中显示") {
                            NSWorkspace.shared.activateFileViewerSelecting([store.developmentDirectory.appendingPathComponent(manifest.id)])
                        }
                    } else {
                        Button("卸载") { pendingUninstall = manifest }
                    }
                }
                .font(.system(size: 11)).buttonStyle(.borderless)
                if let version = store.rollbackVersion(manifest.id) {
                    Button("恢复 v\(version)") {
                        do {
                            for (id, settings) in try store.rollback(manifest.id) { preferences.configure(id, settings: settings) }
                        } catch { store.message = error.localizedDescription }
                    }
                    .font(.system(size: 11)).buttonStyle(.borderless)
                }
            }
        }
        .padding(14).background { rowSurface }
    }

    private func editLayout() {
        IslandWorkspaceState.shared.show(.clipboard)
        preferences.startEditing()
        SettingsWindowController.shared.hide()
    }

    private func locate(_ instance: WidgetInstance) {
        preferences.locate(instance.id)
        IslandWorkspaceState.shared.show(.clipboard)
        SettingsWindowController.shared.hide()
    }

    private func importPackage() {
        let panel = NSOpenPanel()
        panel.title = "导入社区小组件"
        panel.allowedContentTypes = [UTType(filenameExtension: "cliperxwidget") ?? .json, .json]
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in store.importPackage(url) }
        }
    }

    private func setDevelopmentEnabled(_ enabled: Bool) {
        do {
            try store.setDevelopmentEnabled(enabled)
            if enabled {
                page = 1
                openDevelopmentDirectory()
            }
        } catch { store.message = error.localizedDescription }
    }

    private func openDevelopmentDirectory() {
        do {
            try FileManager.default.createDirectory(at: store.developmentDirectory, withIntermediateDirectories: true)
            NSWorkspace.shared.open(store.developmentDirectory)
        } catch { store.message = error.localizedDescription }
    }
}

private struct WorkshopInstallView: View {
    let pending: WorkshopPendingInstall
    @ObservedObject private var store = WidgetWorkshopStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?
    @State private var installing = false
    @State private var addToBar = true
    @ObservedObject private var preferences = IslandWidgetPreferences.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            IslandBoundedScroll(maximumHeight: IslandTaskLayout.popoverHeightLimit - 110) {
                VStack(alignment: .leading, spacing: 16) {
                    Label(pending.package.manifest.name, systemImage: pending.package.manifest.symbol)
                        .font(.system(size: 17, weight: .semibold))
                    Text("\(pending.package.manifest.author) · v\(pending.package.manifest.version)").foregroundStyle(.secondary)
                    Text(pending.package.manifest.description).font(.system(size: 12))
                    Divider()
                    Text("此组件的访问范围").font(.system(size: 12, weight: .medium))
                    Text(pending.package.manifest.permissions.summary).font(.system(size: 12)).foregroundStyle(.secondary)
                    if let application = pending.package.manifest.application {
                        Text(application.runtime == "web" ? "此包包含 Web 小应用，在当前组件工作区内运行。" : "此包使用原生应用能力桥。")
                            .font(.caption).foregroundStyle(.secondary)
                        Text("声明能力：" + application.capabilities.joined(separator: "、") + "。安装后需按实例启用；隐藏时停止页面、连接与计时器。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let platform = pending.package.manifest.platform {
                        if !(platform.schedules ?? []).isEmpty { Text("每日计划需按实例单独启用，仅在 App 运行时执行。").font(.caption).foregroundStyle(.secondary) }
                        if !(platform.datasets ?? []).isEmpty { Text("本机内容接入默认关闭；只有安装者创建的实例凭据才能追加数据。").font(.caption).foregroundStyle(.secondary) }
                        if !(platform.localExecution ?? []).isEmpty { Text("包含高级本机连接器：需另行选择程序并确认其真实账户权限，不是目录沙箱。").font(.caption).foregroundStyle(.secondary) }
                    }
                    if let old = store.manifest(pending.package.manifest.id) {
                        Text("将替换已安装的 v\(old.version)。").font(.system(size: 11)).foregroundStyle(.secondary)
                        if old.permissions != pending.package.manifest.permissions || old.platform != pending.package.manifest.platform || old.application != pending.package.manifest.application {
                            Text("本次更新变更了访问范围，请查看上方权限。")
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                    Toggle("安装后添加到小组件栏", isOn: $addToBar).font(.system(size: 12))
                    if let error { Text(error).font(.system(size: 11)).foregroundStyle(.secondary) }
                }
            }
            HStack {
                Button("取消") { store.pendingInstall = nil; dismiss() }.disabled(installing)
                Spacer()
                Button(installing ? "正在安装…" : "安装并允许") {
                    installing = true
                    Task { @MainActor in
                        defer { installing = false }
                        do {
                            try await store.confirmInstall(pending)
                            let manifest = pending.package.manifest
                            let exists = preferences.configuration.widgets.contains { $0.kind.pluginID == manifest.id }
                            if addToBar, !exists {
                                if !preferences.addCommunity(manifest) { store.message = preferences.layoutMessage }
                            }
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }
                }
                .buttonStyle(.borderedProminent).disabled(installing)
            }
        }
        .padding(26).frame(width: 440)
    }
}


/// Shared form controls for component settings, tool inputs and AI task parameters.
struct WorkshopFieldEditor: View {
    let field: WorkshopSetting
    @Binding var value: String
    var secretWidgetID: String? = nil
    var secretInstanceID: UUID? = nil
    @State private var secretError: String?
    private var validationMessage: String? {
        do { try field.validateValue(value); return nil } catch { return error.localizedDescription }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(field.title + (field.required == true ? " · 必填" : ""))
                .font(.system(size: 11)).foregroundStyle(.secondary)
            control
            if let secretError { Text(secretError).font(.caption2).foregroundStyle(.secondary) }
            if let validationMessage {
                Text(validationMessage).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("widget-field-" + field.key)
    }
    @ViewBuilder private var control: some View {
        switch field.fieldType {
        case "toggle":
            Toggle(field.title, isOn: Binding(get: { value == "true" }, set: { value = $0 ? "true" : "false" }))
                .toggleStyle(.switch).labelsHidden().accessibilityLabel(field.title)
        case "select":
            Picker(field.title, selection: $value) {
                if value.isEmpty { Text("请选择").tag("") }
                ForEach(field.options ?? [], id: \.value) { option in Text(option.title).tag(option.value) }
            }.labelsHidden()
        case "multiline":
            TextField(field.placeholder ?? field.title, text: boundedValue, axis: .vertical)
                .lineLimit(3...6).textFieldStyle(.roundedBorder).font(.system(size: 12))
                .accessibilityLabel(field.title)
        case "secret":
            VStack(alignment: .leading, spacing: 4) {
                SecureField(field.placeholder ?? "输入后保存到 Keychain", text: secretValue)
                    .textFieldStyle(.roundedBorder).font(.system(size: 12))
                    .accessibilityLabel(field.title)
                if let secretWidgetID, WorkshopSecrets.value(widgetID: secretWidgetID, key: field.key, instanceID: secretInstanceID) != nil {
                    HStack(spacing: 6) {
                        Text("已保存到 Keychain").font(.system(size: 10)).foregroundStyle(.secondary)
                        Button("清除") {
                            do {
                                try WorkshopSecrets.save(nil, widgetID: secretWidgetID, key: field.key, instanceID: secretInstanceID)
                                value = ""
                                secretError = nil
                            } catch { secretError = error.localizedDescription }
                        }.buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
            }
        default:
            TextField(field.placeholder ?? field.title, text: boundedValue)
                .textFieldStyle(.roundedBorder).font(.system(size: 12)).accessibilityLabel(field.title)
        }
    }
    private var boundedValue: Binding<String> { Binding(get: { value }, set: { value = String($0.prefix(field.fieldType == "secret" ? 4096 : 500)) }) }
    private var secretValue: Binding<String> { Binding(get: { value }, set: { value = String($0.prefix(4096)) }) }
}

/// System-picked local file per declared source; paths never enter the widget script.
struct WorkshopLocalSourceEditor: View {
    let source: WorkshopLocalSource
    let instanceID: UUID
    let manifest: WorkshopManifest
    @State private var path: String?

    var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(source.label).font(.system(size: 11)).foregroundStyle(.secondary)
                Text(path.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "未选择文件")
                    .font(.system(size: 11)).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button("选择…") {
                path = WorkshopLocalDataStore.shared.choose(instance: instanceID, manifest: manifest, source: source)
            }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary)
            if path != nil {
                Button("移除") {
                    WorkshopLocalDataStore.shared.setPath(nil, instance: instanceID, source: source.id)
                    path = nil
                }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .onAppear { path = WorkshopLocalDataStore.shared.path(instance: instanceID, source: source.id) }
    }
}

struct WorkshopContentBlocks: View {
    let blocks: [WorkshopContentBlock]
    var body: some View {
        ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
            VStack(alignment: .leading, spacing: 6) {
                if let title = block.title, !title.isEmpty { Text(title).font(.system(size: 12, weight: .medium)) }
                blockContent(block)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    @ViewBuilder private func blockContent(_ block: WorkshopContentBlock) -> some View {
        if block.type == "text" {
            Text(block.text ?? "").font(.system(size: 13)).lineSpacing(5).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        } else if block.type == "list" {
            ForEach(Array((block.items ?? []).enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top) { Text("•").accessibilityHidden(true); Text(item).textSelection(.enabled) }
                    .font(.system(size: 12))
            }
        } else if block.type == "table" {
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                    GridRow { ForEach(Array((block.columns ?? []).enumerated()), id: \.offset) { _, value in Text(value).fontWeight(.medium) } }
                    ForEach(Array((block.rows ?? []).enumerated()), id: \.offset) { _, row in
                        GridRow { ForEach(Array(row.enumerated()), id: \.offset) { _, value in Text(value).textSelection(.enabled) } }
                    }
                }.font(.system(size: 12)).padding(.bottom, 4)
            }
        }
    }
}

@MainActor final class WorkshopToolWorkspace: ObservableObject {
    static let shared = WorkshopToolWorkspace()
    @Published var activeID: UUID?
    @Published private(set) var isCollapsed = false
    @Published private(set) var rendererID = "tool"
    private var appHeight: CGFloat = 440
    var idealHeight: CGFloat { isCollapsed ? IslandTaskLayout.chromeHeight : rendererID == "app" ? appHeight : SettingsManager.shared.islandPanelWidth < 600 ? 410 : 330 }
    var minimumHeight: CGFloat { isCollapsed ? IslandTaskLayout.chromeHeight : rendererID == "app" ? 300 : 240 }
    func toggle(_ instance: WidgetInstance, rendererID: String = "tool") {
        IslandAIWorkspace.shared.exit()
        PasteQueueService.shared.closePanel()
        AgentService.shared.hide()
        if activeID == instance.id, self.rendererID == rendererID {
            close()
            return
        }
        isCollapsed = false
        activeID = instance.id
        self.rendererID = rendererID
        appHeight = CGFloat(WidgetWorkshopStore.shared.manifest(instance.kind.pluginID)?.presentation?.workspaceHeight ?? 440)
        IslandWorkspaceState.shared.activate(.plugin(instanceID: instance.id, rendererID: rendererID))
        IslandWorkspaceState.shared.show(.clipboard)
    }
    func toggleCollapsed() {
        isCollapsed.toggle()
        IslandWorkspaceState.shared.show(.clipboard)
    }
    func open(_ instance: WidgetInstance, rendererID: String = "tool") {
        if activeID == instance.id, self.rendererID == rendererID {
            isCollapsed = false
            IslandWorkspaceState.shared.show(.clipboard)
        } else { toggle(instance, rendererID: rendererID) }
    }
    func close() {
        guard activeID != nil else { return }
        activeID = nil
        isCollapsed = false
        IslandWorkspaceState.shared.clearPluginWorkspace(rendererID)
    }
}

/// Tool packages share the native task shell, editing proportions and persistent actions.
struct WorkshopToolWorkbench: View {
    let instance: WidgetInstance
    let allocatedHeight: CGFloat
    private let previewing: Bool
    @ObservedObject private var store = WidgetWorkshopStore.shared
    @ObservedObject private var preferences = IslandWidgetPreferences.shared
    @ObservedObject private var workspace = WorkshopToolWorkspace.shared
    @ObservedObject private var runtime: WorkshopInstanceRuntime
    @Environment(\.colorScheme) private var colorScheme
    @State private var values: [String: String]
    @State private var showsOptions = false
    @State private var completedAction: String?
    @State private var completionRevision = UUID()
    @FocusState private var focusedField: String?

    init(instance: WidgetInstance, allocatedHeight: CGFloat, previewing: Bool = false) {
        self.instance = instance; self.allocatedHeight = allocatedHeight; self.previewing = previewing
        runtime = WidgetWorkshopStore.shared.runtime(instance.id)
        _values = State(initialValue: instance.settings)
    }
    private var manifest: WorkshopManifest? { store.manifest(instance.kind.pluginID) }
    private var primaryField: WorkshopSetting? { manifest?.settings?.first(where: { $0.fieldType == "multiline" }) }
    private var optionFields: [WorkshopSetting] { (manifest?.settings ?? []).filter { $0.key != primaryField?.key } }
    private var palette: IslandSkin { colorScheme == .dark ? .matrix : .ticket }
    private var currentInstance: WidgetInstance { preferences.configuration.widgets.first(where: { $0.id == instance.id }) ?? instance }
    private var hasInvalidValues: Bool {
        (manifest?.settings ?? []).contains { field in (try? field.validateValue(value(field))) == nil }
    }
    private var updating: Bool { !hasInvalidValues && (values != currentInstance.settings || runtime.busy) }
    private var isCollapsed: Bool { !previewing && workspace.isCollapsed }
    private var mainAction: WorkshopAction? {
        let actions = runtime.snapshot?.actions ?? []
        return actions.first(where: { $0.id == runtime.snapshot?.primaryAction }) ?? actions.first
    }
    private var secondaryActions: [WorkshopAction] { (runtime.snapshot?.actions ?? []).filter { $0.id != mainAction?.id } }

    var body: some View {
        IslandTaskSurface(height: allocatedHeight, isCollapsed: isCollapsed, surface: palette.taskSurface) {
            header
        } content: {
            VStack(spacing: 0) {
                if primaryField != nil, !optionFields.isEmpty { optionsBar }
                GeometryReader { geometry in
                    if geometry.size.width >= 560 {
                        HStack(alignment: .top, spacing: 13) {
                            inputColumn.frame(width: max(0, geometry.size.width - 27) * 0.45).frame(maxHeight: .infinity)
                            Rectangle().fill(.primary.opacity(0.075)).frame(width: 1).accessibilityHidden(true)
                            outputColumn.frame(width: max(0, geometry.size.width - 27) * 0.55).frame(maxHeight: .infinity)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            inputColumn.frame(maxWidth: .infinity, maxHeight: .infinity)
                            Rectangle().fill(.primary.opacity(0.075)).frame(height: 0.7).accessibilityHidden(true)
                            outputColumn.frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }
                .padding(.horizontal, IslandTaskLayout.contentInset).padding(.top, 12).padding(.bottom, 10)
            }
        } footer: {
            footer
        }
        .accessibilityIdentifier("widget-tool-workbench")
        .islandPopover(isPresented: $showsOptions) {
            VStack(alignment: .leading, spacing: 14) {
                Text("处理选项").font(.system(size: 13, weight: .medium))
                ForEach(optionFields) { field in WorkshopFieldEditor(field: field, value: binding(field)) }
            }.islandPopoverSurface(width: 320)
        }
        .task(id: values) {
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            persistValues()
        }
        .task(id: completionRevision) {
            guard completedAction != nil else { return }
            do { try await Task.sleep(for: .milliseconds(1400)) } catch { return }
            completedAction = nil
        }
        .onDisappear { persistValues() }
    }

    private var header: some View {
        HStack(spacing: IslandLayoutSpacing.actionGap) {
            IslandTaskIcon(symbol: manifest?.symbol ?? "text.alignleft", tint: .blue)
            Text(manifest?.name ?? "工具").font(.system(size: 12, weight: .medium)).lineLimit(1)
            Spacer(minLength: 0)
            Button { workspace.toggleCollapsed() } label: {
                Image(systemName: isCollapsed ? "chevron.down" : "chevron.up").font(.system(size: 10, weight: .medium))
            }.buttonStyle(IslandControlStyle(role: .icon))
                .accessibilityLabel(isCollapsed ? "展开工具" : "收起工具")
            Button { workspace.close() } label: { Image(systemName: "xmark").font(.system(size: 10)) }
                .buttonStyle(IslandControlStyle(role: .icon)).accessibilityLabel("关闭工具")
        }
    }

    private var optionsBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { ForEach(optionFields) { compactOption($0).fixedSize() }; Spacer(minLength: 0) }
            HStack {
                Button { showsOptions = true } label: { Label("处理选项", systemImage: "slider.horizontal.3") }
                    .buttonStyle(IslandControlStyle(role: .text))
                Spacer(minLength: 0)
            }
        }
        .font(.system(size: 11)).foregroundStyle(.secondary)
        .padding(.horizontal, IslandTaskLayout.contentInset).frame(height: 38)
        .overlay(alignment: .bottom) { Rectangle().fill(.primary.opacity(0.055)).frame(height: 0.7) }
    }

    @ViewBuilder private func compactOption(_ field: WorkshopSetting) -> some View {
        if field.fieldType == "select" {
            Menu {
                ForEach(field.options ?? [], id: \.value) { option in
                    Button { values[field.key] = option.value } label: {
                        if option.value == value(field) { Label(option.title, systemImage: "checkmark") }
                        else { Text(option.title) }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(field.title + " · " + (field.options?.first(where: { $0.value == value(field) })?.title ?? "请选择"))
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .medium))
                }
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(field.title)
        } else if field.fieldType == "toggle" {
            Toggle(field.title, isOn: Binding(get: { value(field) == "true" }, set: { values[field.key] = $0 ? "true" : "false" }))
                .toggleStyle(.switch).controlSize(.mini).fixedSize()
        } else {
            Button { showsOptions = true } label: {
                HStack(spacing: 4) {
                    Text(field.title)
                    Text(value(field).isEmpty ? "未设置" : value(field)).foregroundStyle(.primary).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .medium))
                }
            }.buttonStyle(IslandControlStyle(role: .text)).help("设置" + field.title)
        }
    }

    private var inputColumn: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let field = primaryField {
                HStack {
                    Text(field.title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(value(field).count)/500").font(.system(size: 10)).monospacedDigit().foregroundStyle(.tertiary)
                    Button { values[field.key] = "" } label: { Image(systemName: "xmark.circle").font(.system(size: 11)) }
                        .buttonStyle(IslandControlStyle(role: .inline)).disabled(value(field).isEmpty).help("清空输入").accessibilityLabel("清空输入")
                }.frame(height: 20)
                TextEditor(text: binding(field))
                    .font(.system(size: 13)).lineSpacing(5).scrollContentBackground(.hidden).scrollIndicators(.hidden).autocorrectionDisabled()
                    .focused($focusedField, equals: field.key)
                    .padding(7)
                    .background(.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(focusedField == field.key ? palette.accent.opacity(0.45) : Color.primary.opacity(0.065), lineWidth: 0.7)
                            .allowsHitTesting(false)
                    }
                    .overlay(alignment: .topLeading) {
                        if value(field).isEmpty {
                            Text(field.placeholder ?? "输入或粘贴文字…").font(.system(size: 13)).foregroundStyle(.tertiary)
                                .padding(.horizontal, 12).padding(.vertical, 9).allowsHitTesting(false)
                        }
                    }
                    .accessibilityLabel(field.title).accessibilityIdentifier("widget-tool-primary-input")
            } else {
                Text("输入").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).frame(height: 20)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(manifest?.settings ?? []) { field in
                            WorkshopFieldEditor(field: field, value: binding(field), secretWidgetID: manifest?.id, secretInstanceID: (manifest?.apiVersion ?? 0) >= 17 ? instance.id : nil)
                        }
                        if let manifest {
                            ForEach(manifest.localSources ?? [], id: \.id) { source in
                                WorkshopLocalSourceEditor(source: source, instanceID: instance.id, manifest: manifest)
                            }
                        }
                    }
                }.scrollIndicators(.hidden)
            }
        }
    }

    private var outputColumn: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(runtime.snapshot?.blocks?.first?.title ?? "结果").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                Spacer()
                if updating { Text("更新中").font(.system(size: 10)).foregroundStyle(.tertiary) }
            }.frame(height: 20)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let error = runtime.error {
                        Label(error, systemImage: "exclamationmark.circle").font(.system(size: 12)).foregroundStyle(.secondary)
                        Button("重试") { Task { await store.refresh(instance: currentInstance) } }.buttonStyle(IslandControlStyle(role: .text))
                    } else if outputBlocks.isEmpty || outputBlocks.allSatisfy({ $0.type == "text" && ($0.text ?? "").isEmpty }) {
                        VStack(alignment: .leading, spacing: 8) {
                            Image(systemName: "text.alignleft").font(.system(size: 20, weight: .light)).foregroundStyle(.tertiary)
                            Text("结果会显示在这里").font(.system(size: 13)).foregroundStyle(.tertiary)
                        }.padding(.top, 8)
                    } else {
                        WorkshopContentBlocks(blocks: outputBlocks).opacity(updating ? 0.55 : 1)
                    }
                    ForEach(Array((runtime.snapshot?.details ?? []).dropFirst(4))) { row in
                        LabeledContent(row.label) { Text(row.value).textSelection(.enabled) }.font(.system(size: 12))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.scrollIndicators(.hidden)
        }.accessibilityIdentifier("widget-tool-output")
    }

    private var outputBlocks: [WorkshopContentBlock] {
        var blocks = runtime.snapshot?.blocks ?? []
        if blocks.isEmpty, primaryField == nil, let snapshot = runtime.snapshot { blocks = [.init(type: "text", text: snapshot.value)] }
        if !blocks.isEmpty { blocks[0].title = nil }
        return blocks
    }

    private var footer: some View {
        HStack(spacing: 12) {
            ViewThatFits(in: .horizontal) {
                summary(limit: 4).fixedSize()
                summary(limit: 2).fixedSize()
                summary(limit: 1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if hasInvalidValues {
                Label("请检查输入", systemImage: "exclamationmark.circle").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if let action = mainAction {
                HStack(spacing: 2) {
                    if !secondaryActions.isEmpty {
                        Menu {
                            ForEach(secondaryActions) { secondary in Button(secondary.title) { perform(secondary) } }
                        } label: { Image(systemName: "ellipsis").frame(width: 26, height: 26) }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden).accessibilityLabel("更多操作")
                        Rectangle().fill(.primary.opacity(0.10)).frame(width: 0.7, height: 14)
                    }
                    Button { perform(action) } label: {
                        HStack(spacing: 5) {
                            if completedAction == action.id { Image(systemName: "checkmark") }
                            Text(completedAction == action.id ? "已完成" : action.title)
                        }.font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(IslandControlStyle(role: .secondary))
                    .keyboardShortcut(.return, modifiers: .command)
                    .help(action.title + " · ⌘↵")
                }
                .padding(3)
                .background(.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 7))
                .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.primary.opacity(0.09), lineWidth: 0.7) }
                .fixedSize(horizontal: true, vertical: false)
                .disabled(updating || hasInvalidValues)
            }
        }
        .padding(.horizontal, IslandTaskLayout.contentInset).frame(height: 42)
        .overlay(alignment: .top) { Rectangle().fill(.primary.opacity(0.065)).frame(height: 0.7) }
    }

    private func summary(limit: Int) -> some View {
        HStack(spacing: 16) {
            ForEach(Array((runtime.snapshot?.details ?? []).prefix(limit))) { row in
                HStack(spacing: 4) {
                    Text(row.value).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.primary)
                    Text(row.label).font(.system(size: 11)).foregroundStyle(.secondary)
                }.lineLimit(1).help(row.label + "：" + row.value)
            }
        }
    }

    private func value(_ field: WorkshopSetting) -> String { values[field.key] ?? field.defaultValue }
    private func binding(_ field: WorkshopSetting) -> Binding<String> {
        Binding(get: { value(field) }, set: { values[field.key] = String($0.prefix(500)); completedAction = nil })
    }
    private func persistValues() {
        guard !hasInvalidValues, values != currentInstance.settings else { return }
        preferences.configure(instance.id, settings: values)
    }
    private func perform(_ action: WorkshopAction) {
        persistValues()
        Task {
            await store.refresh(instance: currentInstance, action: action.id)
            if runtime.error == nil { completedAction = action.id; completionRevision = UUID() }
        }
    }
}

@MainActor enum WorkshopWidgetPreview {
    static func capture(_ instance: WidgetInstance, requestID: String, directory: URL) async throws -> [String] {
        guard let manifest = WidgetWorkshopStore.shared.manifest(instance.kind.pluginID) else { return [] }
        var paths: [String] = []
        for size in manifest.sizes {
            for dark in [false, true] {
                var sample = instance
                sample.size = WidgetSize(rawValue: size) ?? .small
                let skin: IslandSkin = dark ? .matrix : .ticket
                let content = WidgetHost(instance: sample)
                    .frame(width: size == "wide" ? 240 : 112, height: 54).padding(8)
                    .background(skin.workspace).environment(\.colorScheme, skin.scheme)
                let url = directory.appendingPathComponent("\(requestID)-\(size)-\(dark ? "dark" : "light").png")
                try await captureNative(content, size: CGSize(width: size == "wide" ? 256 : 128, height: 70), skin: skin, to: url)
                paths.append(url.path)
            }
        }
        if ["tool", "app"].contains(manifest.workspaceRenderer ?? "") {
            for width in [760, 420] {
                for dark in [false, true] {
                    let skin: IslandSkin = dark ? .matrix : .ticket
                    let height: CGFloat = manifest.workspaceRenderer == "app" ? CGFloat(manifest.presentation?.workspaceHeight ?? 440) : width < 600 ? 410 : 330
                    let content = AnyView(manifest.presentation?.workspace == "app"
                        ? AnyView(WorkshopSurfaceWorkbench(instance: instance, allocatedHeight: height, previewing: true))
                        : AnyView(WorkshopToolWorkbench(instance: instance, allocatedHeight: height, previewing: true)))
                        .frame(width: CGFloat(width), height: height)
                        .background(skin.workspace).environment(\.colorScheme, skin.scheme)
                        .environment(\.controlActiveState, .active)
                    let url = directory.appendingPathComponent("\(requestID)-workspace-\(width)-\(dark ? "dark" : "light").png")
                    try await captureNative(content, size: CGSize(width: CGFloat(width), height: height), skin: skin, to: url)
                    paths.append(url.path)
                }
            }
        }
        return paths
    }

    /// A real AppKit host also captures NSTextView-backed editors, which ImageRenderer omits.
    private static func captureNative<Content: View>(_ content: Content, size: CGSize, skin: IslandSkin, to url: URL) async throws {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: skin.isDark ? .darkAqua : .aqua)
        window.collectionBehavior = [.transient, .ignoresCycle]
        window.setFrameOrigin(NSPoint(x: (NSScreen.screens.map { $0.frame.minX }.min() ?? 0) - 10000,
                                      y: (NSScreen.screens.map { $0.frame.minY }.min() ?? 0) - 10000))
        let hosting = NSHostingView(rootView: content)
        hosting.frame = CGRect(origin: .zero, size: size)
        window.contentView = hosting
        window.orderFront(nil)
        defer { window.orderOut(nil); window.close() }
        try await Task.sleep(for: .milliseconds(60))
        hosting.layoutSubtreeIfNeeded()
        hosting.displayIfNeeded()
        guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            throw WorkshopError.invalid("工作区预览图生成失败。")
        }
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw WorkshopError.invalid("工作区预览图编码失败。") }
        try data.write(to: url, options: .atomic)
    }

}
