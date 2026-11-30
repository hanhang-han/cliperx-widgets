import AppKit
import SwiftUI

/// Draft ownership and a short debounce are generic to all editable package surfaces.
@MainActor final class WorkshopSurfaceSession: ObservableObject {
    let instance: WidgetInstance
    private unowned let store: WidgetWorkshopStore
    @Published private(set) var drafts: [String: String] = [:]
    private var debounce: Task<Void, Never>?
    private var interaction: Task<Void, Never>?

    init(instance: WidgetInstance, store: WidgetWorkshopStore) { self.instance = instance; self.store = store }

    func value(_ node: WorkshopSurfaceNode) -> String { drafts[node.id] ?? node.value ?? "" }
    var images: WorkshopImageLibrary { store.images }
    func embeddedImage(_ reference: String) -> String? {
        reference.hasPrefix("asset:") ? store.package(instance.kind.pluginID)?.assets?[String(reference.dropFirst(6))] : nil
    }

    func edit(_ node: WorkshopSurfaceNode, value: String) {
        guard value.count <= (node.maxLength ?? (node.kind == "input" ? 300 : 200_000)) else {
            store.runtime(instance.id).error = "此处最多输入 \(node.maxLength ?? 200_000) 字，本次输入未接受，已有内容保持不变。"
            return
        }
        drafts[node.id] = value
        store.rememberSurfaceInput(.init(id: node.event ?? "input", value: value, source: node.id, origin: "input"), instance: instance)
        debounce?.cancel()
        debounce = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(280)) } catch { return }
            await self?.flush()
        }
    }

    func flush() async {
        for event in store.pendingSurfaceInputs(instance.id) {
            let accepted = await store.sendSurfaceEvent(event, instance: instance)
            if accepted, event.origin != "model", let source = event.source, drafts[source] == event.value { drafts[source] = nil }
        }
    }

    func act(_ node: WorkshopSurfaceNode, value: String? = nil) {
        guard let event = node.event else { return }
        debounce?.cancel()
        let popoverToken = WorkshopSurfacePresentation.shared.instance?.id == instance.id ? WorkshopSurfacePresentation.shared.token : nil
        let wasWorkspace = WorkshopToolWorkspace.shared.activeID == instance.id
        let previous = interaction
        interaction = Task { @MainActor [weak self] in
            await previous?.value
            guard let self else { return }
            await self.flush()
            // Preserve edits and keep the current document when a save fails.
            guard self.store.runtime(self.instance.id).pendingInputs == 0 else { return }
            guard popoverToken == nil || popoverToken == WorkshopSurfacePresentation.shared.token,
                  !wasWorkspace || WorkshopToolWorkspace.shared.activeID == self.instance.id else { return }
            _ = await self.store.sendSurfaceEvent(.init(id: event, value: value ?? node.value ?? "", source: node.id, origin: "action"), instance: self.instance)
        }
    }

    func submit(_ node: WorkshopSurfaceNode) {
        guard node.kind == "input", node.disabled != true, let event = node.submitEvent else { return }
        // Capture the current draft before flush replaces it with a new render.
        // The existing action queue refuses submission when saving that draft fails.
        let submittedValue = value(node)
        var action = node
        action.event = event
        act(action, value: submittedValue)
    }

    func reconcile(_ root: WorkshopSurfaceNode?) {
        var inputs = Set<String>()
        func collect(_ node: WorkshopSurfaceNode) {
            if node.kind == "input" || node.kind == "editor" { inputs.insert(node.id) }
            for child in node.children ?? [] { collect(child) }
        }
        if let root { collect(root) }
        let retained = drafts.filter { inputs.contains($0.key) }
        if retained != drafts { drafts = retained }
    }

    func leave() { debounce?.cancel(); Task { @MainActor [weak self] in await self?.flush() } }
    func stop() { debounce?.cancel(); interaction?.cancel() }

    func restoreDrafts(_ events: [WorkshopSurfaceEvent]) {
        for event in events { if let source = event.source { drafts[source] = event.value } }
    }

    func copyUnsavedInputs() {
        guard store.manifest(instance.kind.pluginID)?.permissions.clipboardWrite == true else { return }
        let text = store.pendingSurfaceInputs(instance.id).map(\.value).joined(separator: "\n\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

struct WorkshopSurfaceWorkbench: View {
    let instance: WidgetInstance
    let allocatedHeight: CGFloat
    var previewing = false
    @ObservedObject private var store = WidgetWorkshopStore.shared
    @ObservedObject private var workspace = WorkshopToolWorkspace.shared
    @ObservedObject private var preferences = IslandWidgetPreferences.shared
    @ObservedObject private var monitor = ClipboardMonitor.shared
    @ObservedObject private var workspaceState = IslandWorkspaceState.shared
    @ObservedObject private var runtime: WorkshopInstanceRuntime
    @Environment(\.workshopContentVisible) private var containerVisible
    private let session: WorkshopSurfaceSession

    init(instance: WidgetInstance, allocatedHeight: CGFloat, previewing: Bool = false) {
        self.instance = instance; self.allocatedHeight = allocatedHeight; self.previewing = previewing
        runtime = WidgetWorkshopStore.shared.runtime(instance.id)
        session = WidgetWorkshopStore.shared.surfaceSession(for: instance)
    }

    var body: some View {
        IslandTaskSurface(height: allocatedHeight, isCollapsed: !previewing && workspace.isCollapsed) {
            HStack(spacing: 8) {
                IslandTaskIcon(symbol: store.manifest(instance.kind.pluginID)?.symbol ?? "square.grid.2x2")
                Text(store.manifest(instance.kind.pluginID)?.name ?? "组件").font(.system(size: 12, weight: .medium))
                Spacer(minLength: 0)
                if runtime.pendingInputs > 0 || runtime.busy || runtime.importingImage {
                    Text(runtime.importingImage ? "正在处理照片…" : "保存中").font(.system(size: 10)).foregroundStyle(.tertiary)
                }
                Button { workspace.toggleCollapsed() } label: { Image(systemName: workspace.isCollapsed ? "chevron.down" : "chevron.up") }
                    .buttonStyle(IslandControlStyle(role: .inline)).accessibilityLabel("收起或展开组件")
                Button { session.leave(); workspace.close() } label: { Image(systemName: "xmark") }
                    .buttonStyle(IslandControlStyle(role: .inline)).accessibilityLabel("关闭组件工作区")
            }
        } content: {
            VStack(spacing: 0) {
                if store.manifest(instance.kind.pluginID)?.application?.runtime == "web" {
                    WorkshopApplicationPane(instance: instance, visible: contentVisible)
                } else if let root = runtime.snapshot?.surface {
                    if store.manifest(instance.kind.pluginID)?.application != nil {
                        WorkshopApplicationControls(session: store.applicationSession(for: instance), visible: contentVisible)
                    }
                    WorkshopSurfaceNodeView(node: root, session: session)
                        .disabled(runtime.importingImage)
                        .environment(\.workshopSurfaceTint, preferences.skin.accent)
                        .environment(\.workshopContentVisible, contentVisible)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "square.grid.2x2").font(.system(size: 24, weight: .light)).foregroundStyle(.tertiary)
                        Text(runtime.busy ? "正在打开…" : "组件尚未提供界面").font(.system(size: 12)).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if let error = runtime.error {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.circle")
                        Text(error).textSelection(.enabled)
                        Spacer(minLength: 0)
                        if runtime.pendingInputs > 0, store.manifest(instance.kind.pluginID)?.permissions.clipboardWrite == true {
                            Button("复制未保存输入") { session.copyUnsavedInputs() }.buttonStyle(.plain)
                        }
                        Button("重试保存") { Task { await session.flush() } }.buttonStyle(.plain)
                    }.font(.system(size: 11)).foregroundStyle(.secondary)
                        .padding(.horizontal, 16).padding(.vertical, 10).background(.primary.opacity(0.035))
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: runtime.snapshot?.surface?.id, initial: true) { _, _ in session.reconcile(runtime.snapshot?.surface) }
        .onChange(of: runtime.busy) { _, busy in if !busy { session.reconcile(runtime.snapshot?.surface) } }
        .onDisappear { if !previewing { session.leave() } }
        .accessibilityIdentifier("widget-package-surface")
    }

    private var contentVisible: Bool {
        containerVisible && (previewing || (monitor.islandState == .expanded && !workspace.isCollapsed
            && workspace.activeID == instance.id && workspaceState.page == .clipboard
            && workspaceState.activeWorkspace == .plugin(instanceID: instance.id, rendererID: workspace.rendererID)))
    }
}

struct WorkshopSurfaceNodeView: View {
    let node: WorkshopSurfaceNode
    let session: WorkshopSurfaceSession
    @Environment(\.workshopSurfaceTint) private var inheritedTint
    @Environment(\.workshopSurfaceFontDesign) private var inheritedFontDesign
    @Environment(\.colorScheme) private var inheritedScheme
    @Environment(\.workshopContentVisible) private var contentVisible
    @State private var confirming = false
    @State private var confirmationAction: WorkshopSurfaceNode?
    @State private var feedbackScale: CGFloat = 1
    @State private var feedbackTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content
            .foregroundStyle(Color.primary)
            .padding(node.padding.map { CGFloat($0) } ?? 0)
            .frame(width: ["split", "flow"].contains(node.kind) ? nil : node.width.map { CGFloat($0) }, height: node.height.map { CGFloat($0) })
            .frame(maxWidth: node.maxWidth.map { CGFloat($0) })
            .background {
                Group {
                    if let background = node.background {
                        WorkshopSurfaceBackgroundView(background: background, session: session, scheme: resolvedScheme)
                    } else {
                        RoundedRectangle(cornerRadius: backgroundRadius).fill(surfaceColor)
                        if node.style == "sidebar" { Color.primary.opacity(0.025) }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: backgroundRadius))
                .allowsHitTesting(false).accessibilityHidden(true)
            }
            .tint(resolvedTint)
            .accentColor(resolvedTint)
            .environment(\.workshopSurfaceTint, resolvedTint)
            .environment(\.workshopSurfaceFontDesign, resolvedFontDesign)
            .environment(\.colorScheme, resolvedScheme)
            .fontDesign(WorkshopAppearanceColors.fontDesign(resolvedFontDesign))
            .accessibilityIdentifier("widget-surface-" + node.id)
            .disabled(node.disabled == true)
            .scaleEffect(feedbackScale)
            .onChange(of: node.transitionKey) { _, key in
                guard key != nil, !reduceMotion, contentVisible else { return }
                feedbackTask?.cancel()
                withAnimation(.easeOut(duration: 0.16)) { feedbackScale = 1.035 }
                feedbackTask = Task { @MainActor in
                    do { try await Task.sleep(for: .milliseconds(170)) } catch { return }
                    withAnimation(.easeOut(duration: 0.18)) { feedbackScale = 1 }
                }
            }
            .onChange(of: reduceMotion) { _, reduced in if reduced { feedbackTask?.cancel(); feedbackScale = 1 } }
            .onChange(of: contentVisible) { _, visible in if !visible { feedbackTask?.cancel(); feedbackScale = 1 } }
            .onDisappear { feedbackTask?.cancel(); feedbackScale = 1 }
            .alert(confirmationAction?.confirmation ?? "确认操作", isPresented: $confirming) {
                Button("取消", role: .cancel) { confirmationAction = nil }
                Button(confirmationAction?.label ?? "确认", role: confirmationAction?.variant == "destructive" ? .destructive : nil) {
                    if let action = confirmationAction { session.act(action) }
                    confirmationAction = nil
                }
            }
    }

    private var resolvedTint: Color {
        switch node.tint {
        case "green": Color(red: 0.29, green: 0.47, blue: 0.32)
        case "blue": .blue
        case "orange": .orange
        default: inheritedTint
        }
    }

    private var resolvedFontDesign: String? { node.fontDesign ?? inheritedFontDesign }
    private var backgroundRadius: CGFloat { CGFloat(node.cornerRadius ?? (node.style == "badge" ? 8 : 0)) }
    private var resolvedScheme: ColorScheme {
        guard let background = node.background else { return inheritedScheme }
        return WorkshopAppearanceColors.scheme(kind: background.kind, color: background.color, secondaryColor: background.secondaryColor,
                                               opacity: background.opacity ?? 1, foreground: background.foreground, inherited: inheritedScheme)
    }

    private var surfaceColor: Color {
        switch node.style {
        case "sidebar": Color(nsColor: .windowBackgroundColor)
        case "surface": Color(nsColor: .textBackgroundColor)
        case "chrome": Color(nsColor: .windowBackgroundColor)
        case "field", "keycap": Color.primary.opacity(0.045)
        case "warning": Color.orange.opacity(0.1)
        case "error": Color.red.opacity(0.08)
        case "badge": Color.accentColor.opacity(0.12)
        default: .clear
        }
    }

    private var font: Font {
        let size: Double
        switch node.style {
        case "title": size = 22
        case "heading": size = 13
        case "caption": size = 10
        default: size = node.kind == "button" ? 11 : node.kind == "icon" ? 28 : node.kind == "editor" ? 14 : 13
        }
        let weight: Font.Weight
        switch node.weight {
        case "regular": weight = .regular
        case "medium": weight = .medium
        case "semibold": weight = .semibold
        case "bold": weight = .bold
        default: weight = ["title", "heading"].contains(node.style ?? "") ? .semibold : node.kind == "icon" ? .light : .regular
        }
        return .system(size: CGFloat(node.fontSize ?? size), weight: weight, design: WorkshopAppearanceColors.fontDesign(resolvedFontDesign))
    }

    private var foreground: Color {
        if node.foreground == "accent" { return resolvedTint }
        if node.foreground == "warning" { return .orange }
        if node.foreground == "error" { return .red }
        if node.foreground == "secondary" { return .primary.opacity(0.58) }
        return node.style == "badge" ? .accentColor : node.style == "caption" || node.style == "secondary" ? .primary.opacity(0.58) : .primary
    }

    private var horizontalAlignment: HorizontalAlignment {
        node.alignment == "center" ? .center : node.alignment == "trailing" ? .trailing : .leading
    }
    private var alignment: Alignment {
        node.alignment == "center" ? .top : node.alignment == "trailing" ? .topTrailing : .topLeading
    }
    private func request(_ action: WorkshopSurfaceNode) {
        if action.confirmation != nil { confirmationAction = action; confirming = true }
        else { session.act(action) }
    }

    private var content: AnyView {
        switch node.kind {
        case "checklist":
            return AnyView(WorkshopChecklist(node: node, session: session, tint: resolvedTint))
        case "imageGrid":
            return AnyView(WorkshopImageGrid(node: node, session: session, tint: resolvedTint))
        case "progress":
            return AnyView(GeometryReader { geometry in
                HStack(spacing: 5) {
                    ForEach(0..<(node.segments ?? 1), id: \.self) { index in
                        Capsule().fill(Double(index) < (node.progress ?? 0) * Double(node.segments ?? 1) ? resolvedTint : Color.primary.opacity(0.12))
                    }
                }.frame(width: geometry.size.width, height: geometry.size.height)
            }.accessibilityLabel(node.label ?? "进度").accessibilityValue("\(Int((node.progress ?? 0) * 100))%"))
        case "countdown":
            if let target = node.countdownTo.flatMap(WorkshopDate.parse) {
                let start = Date.now
                return AnyView(Text(timerInterval: start...max(start, target), countsDown: true, showsHours: false)
                    .font(font).monospacedDigit().foregroundStyle(foreground)
                    .lineLimit(1).minimumScaleFactor(0.75))
            }
            return AnyView(Text("00:00").font(font).monospacedDigit())
        case "column":
            return AnyView(VStack(alignment: horizontalAlignment, spacing: node.spacing.map { CGFloat($0) } ?? 8) {
                ForEach(node.children ?? []) { WorkshopSurfaceNodeView(node: $0, session: session) }
            }.frame(maxWidth: .infinity, maxHeight: node.grow == false ? nil : .infinity, alignment: alignment))
        case "row":
            return AnyView(HStack(alignment: node.rowAlignment == "top" ? .top : node.rowAlignment == "bottom" ? .bottom : .center, spacing: node.spacing.map { CGFloat($0) } ?? 8) {
                ForEach(node.children ?? []) { WorkshopSurfaceNodeView(node: $0, session: session) }
            })
        case "flow":
            return AnyView(WorkshopSurfaceFlow(breakpoint: CGFloat(node.collapseWidth ?? 480), leadingWidth: node.width.map { CGFloat($0) },
                spacing: CGFloat(node.spacing ?? 24), topAligned: node.rowAlignment == "top") {
                ForEach(node.children ?? []) { WorkshopSurfaceNodeView(node: $0, session: session) }
            })
        case "split":
            return AnyView(GeometryReader { geometry in
                let nodes = node.children ?? []
                if nodes.count == 2 {
                    HStack(spacing: 0) {
                        WorkshopSurfaceNodeView(node: nodes[0], session: session)
                            .frame(width: min(CGFloat(node.width ?? 230), max(160, geometry.size.width * 0.34)))
                        Rectangle().fill(.primary.opacity(0.07)).frame(width: 0.7).accessibilityHidden(true)
                        WorkshopSurfaceNodeView(node: nodes[1], session: session).frame(maxWidth: .infinity)
                    }
                }
            })
        case "text":
            return AnyView(Text(node.text ?? "").font(font).foregroundStyle(foreground)
                .multilineTextAlignment(node.alignment == "center" ? .center : node.alignment == "trailing" ? .trailing : .leading)
                .fixedSize(horizontal: false, vertical: true))
        case "icon":
            return AnyView(Image(systemName: node.symbol ?? "square").font(font).foregroundStyle(foreground)
                .accessibilityLabel(node.label ?? "").accessibilityHidden(node.label == nil))
        case "image":
            if node.event != nil {
                return AnyView(Button { session.act(node) } label: {
                    Group {
                        if let image = node.image {
                            WorkshopResourceImage(reference: image, instance: session.instance.id,
                                library: session.images, fit: node.imageFit ?? "cover", label: node.label ?? "照片", embedded: session.embeddedImage(image),
                                sequence: node.imageSequence, pixelated: node.pixelated == true, playbackKey: node.transitionKey ?? "")
                        } else {
                            VStack(spacing: 10) {
                                Image(systemName: node.symbol ?? "photo.badge.plus").font(.system(size: 25, weight: .light))
                                Text(node.label ?? "选择照片").font(.system(size: 11))
                            }.frame(maxWidth: .infinity, maxHeight: .infinity).foregroundStyle(.secondary)
                        }
                    }.frame(height: CGFloat(node.height ?? 134)).clipped().contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(node.label ?? "选择照片"))
            }
            return AnyView(WorkshopResourceImage(reference: node.image ?? "", instance: session.instance.id,
                library: session.images, fit: node.imageFit ?? "cover", label: node.label ?? "照片", embedded: session.embeddedImage(node.image ?? ""),
                sequence: node.imageSequence, pixelated: node.pixelated == true, playbackKey: node.transitionKey ?? "")
                .frame(height: CGFloat(node.height ?? 226)).clipped())
        case "heatmap":
            return AnyView(WorkshopSurfaceHeatmap(node: node, tint: resolvedTint) { session.act(node, value: $0) })
        case "ranking":
            return AnyView(WorkshopSurfaceRanking(node: node, tint: resolvedTint) { session.act(node, value: $0) })
        case "segmented":
            return AnyView(Picker(node.label ?? "选择", selection: Binding(get: { node.value ?? "" }, set: { session.act(node, value: $0) })) {
                ForEach(node.items ?? []) { item in Text(item.title).tag(item.id) }
            }.labelsHidden().pickerStyle(.segmented).controlSize(.small).accessibilityLabel(node.label ?? "选择"))
        case "toggle":
            return AnyView(Toggle(node.label ?? "开关", isOn: Binding(get: { node.value == "true" }, set: { session.act(node, value: $0 ? "true" : "false") }))
                .toggleStyle(.checkbox).controlSize(.mini).font(font).foregroundStyle(.secondary))
        case "scroll":
            if node.grow == true {
                return AnyView(GeometryReader { geometry in ScrollView {
                    if let child = node.children?.first { WorkshopSurfaceNodeView(node: child, session: session).frame(minHeight: geometry.size.height, alignment: .topLeading) }
                } })
            }
            return AnyView(ScrollView { if let child = node.children?.first { WorkshopSurfaceNodeView(node: child, session: session) } })
        case "input", "editor":
            return AnyView(WorkshopSurfaceInputView(node: node, session: session, font: font))
        case "list":
            if (node.items ?? []).isEmpty, let placeholder = node.placeholder {
                return AnyView(VStack(spacing: 10) {
                    if let symbol = node.symbol {
                        Image(systemName: symbol).font(.system(size: 23, weight: .light)).foregroundStyle(.primary.opacity(0.25))
                    }
                    Text(placeholder).font(.system(size: 11)).foregroundStyle(.primary.opacity(0.48))
                        .multilineTextAlignment(.center)
                }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityLabel(node.label ?? "列表"))
            }
            return AnyView(ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(node.items ?? []) { item in
                        Button { session.act(node, value: item.id) } label: {
                            HStack(spacing: 8) {
                                if let image = item.image {
                                    WorkshopResourceImage(reference: image, instance: session.instance.id, library: session.images,
                                                          fit: "contain", label: "", embedded: session.embeddedImage(image))
                                        .frame(width: 22, height: 24).accessibilityHidden(true)
                                }
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 6) {
                                        if let symbol = item.symbol { Image(systemName: symbol).font(.system(size: 9)).foregroundStyle(.secondary) }
                                        Text(item.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.primary).lineLimit(1)
                                        Spacer(minLength: 0)
                                    }
                                    if let subtitle = item.subtitle, !subtitle.isEmpty {
                                        Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    if node.metaPlacement != "trailing", let meta = item.meta { Text(meta).font(.system(size: 10)).foregroundStyle(.primary.opacity(0.45)).monospacedDigit() }
                                }
                                if node.metaPlacement == "trailing", let meta = item.meta {
                                    Spacer(minLength: 0)
                                    Text(meta).font(.system(size: 10)).foregroundStyle(item.selected == true ? Color.accentColor : .primary.opacity(0.5)).monospacedDigit().lineLimit(1)
                                }
                            }
                            .padding(11).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.accentColor.opacity(item.selected == true ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 7))
                            .overlay(alignment: .leading) {
                                if item.selected == true { Capsule().fill(Color.accentColor.opacity(0.8)).frame(width: 2, height: 22) }
                            }
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(item.title + (item.subtitle.map { "，" + $0 } ?? ""))
                            .accessibilityAddTraits(item.selected == true ? .isSelected : [])
                    }
                }
            }.accessibilityLabel(node.label ?? "列表"))
        case "button":
            return AnyView(Button { request(node) } label: {
                HStack(spacing: 5) {
                    if let symbol = node.symbol { Image(systemName: symbol).font(.system(size: 12, weight: .regular))
                        .foregroundStyle(Color.primary.opacity(node.variant == "primary" ? 1 : 0.65)) }
                    if node.variant != "icon" { Text(node.label ?? "操作").font(font) }
                }
                .padding(.horizontal, node.variant == "icon" ? 0 : 6)
                .frame(height: CGFloat(node.height ?? (node.variant == "primary" ? 32 : 28)))
                .frame(maxWidth: node.width == nil ? nil : .infinity)
                .foregroundStyle(.primary)
                .contentShape(Rectangle())
            }
            .buttonStyle(IslandControlStyle(role: node.variant == "primary" ? .primary : node.variant == "icon" ? .inline : .text,
                                            selected: node.selected == true, accentOverride: node.tint == nil ? nil : resolvedTint))
            .help(node.label ?? "操作").accessibilityLabel(node.label ?? "操作"))
        case "menu":
            return AnyView(Menu {
                ForEach(node.children ?? []) { child in
                    if child.kind == "divider" { Divider() }
                    else {
                        Button(role: child.variant == "destructive" ? .destructive : nil) { request(child) } label: {
                            if let symbol = child.symbol { Label(child.label ?? "操作", systemImage: symbol) }
                            else { Text(child.label ?? "操作") }
                        }.disabled(child.disabled == true)
                    }
                }
            } label: {
                Group {
                    if node.variant == "icon", let symbol = node.symbol { Image(systemName: symbol) }
                    else if let symbol = node.symbol { Label(node.label ?? "菜单", systemImage: symbol) }
                    else { Text(node.label ?? "菜单") }
                }.font(font).foregroundStyle(.primary).frame(height: 28).contentShape(Rectangle())
            }.menuStyle(.borderlessButton).menuIndicator(node.variant == "icon" ? .hidden : .visible)
                .tint(.primary).fixedSize()
                .help(node.label ?? "菜单").accessibilityLabel(node.label ?? "菜单"))
        case "spacer": return AnyView(Spacer(minLength: 0))
        case "divider": return AnyView(Rectangle().fill(.primary.opacity(0.065)).frame(height: 0.7).accessibilityHidden(true))
        default: return AnyView(EmptyView())
        }
    }
}

private struct WorkshopSurfaceInputView: View {
    let node: WorkshopSurfaceNode
    @ObservedObject var session: WorkshopSurfaceSession
    let font: Font
    @FocusState private var focused: Bool
    private var binding: Binding<String> {
        Binding(get: { session.value(node) }, set: { session.edit(node, value: $0) })
    }
    var body: some View {
        Group {
            if node.kind == "input" {
                HStack(spacing: 7) {
                    if let symbol = node.symbol { Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(.tertiary) }
                    TextField(node.placeholder ?? "", text: binding).textFieldStyle(.plain).font(font).focused($focused)
                        .onSubmit { session.submit(node) }
                }
                .padding(node.style == "title" ? 0 : 8)
                .background(node.style == "title" ? Color.clear : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 7))
            } else {
                TextEditor(text: binding).focused($focused)
                    .font(font).lineSpacing(6).scrollContentBackground(.hidden)
                    .autocorrectionDisabled().scrollIndicators(.automatic)
                    .overlay(alignment: .topLeading) {
                        if session.value(node).isEmpty {
                            Text(node.placeholder ?? "").font(font).foregroundStyle(.tertiary)
                                .padding(.horizontal, 5).padding(.top, 1).allowsHitTesting(false)
                        }
                    }
                    .padding(.horizontal, -5)
            }
        }
        .onAppear { if node.focus == true { focused = true } }
        .accessibilityLabel(node.label ?? "输入")
        .accessibilityIdentifier("widget-surface-input-" + node.id)
    }
}

private struct WorkshopSurfaceBackgroundView: View {
    let background: WorkshopSurfaceBackground
    let session: WorkshopSurfaceSession
    let scheme: ColorScheme
    private func color(_ hex: String?) -> Color { Color(nsColor: WorkshopAppearanceColors.nsColor(hex ?? "#34445a")) }
    var body: some View {
        ZStack {
            switch background.kind {
            case "solid": color(background.color)
            case "gradient": LinearGradient(colors: [color(background.color), color(background.secondaryColor)], startPoint: .topLeading, endPoint: .bottomTrailing)
            case "image":
                if let image = background.image {
                    WorkshopResourceImage(reference: image, instance: session.instance.id, library: session.images,
                                          fit: background.imageFit ?? "cover", label: "", embedded: session.embeddedImage(image))
                    // A bounded overlay gives semantic text a predictable surface;
                    // the background asset is not sampled and the island shell is untouched.
                    (scheme == .dark ? Color.black : Color.white).opacity(0.35)
                }
            default: Color.clear
            }
        }.opacity(background.opacity ?? 1)
    }
}

private struct WorkshopSurfaceTintKey: EnvironmentKey { static let defaultValue = Color.accentColor }
private struct WorkshopSurfaceFontDesignKey: EnvironmentKey { static let defaultValue: String? = nil }
extension EnvironmentValues {
    var workshopSurfaceTint: Color {
        get { self[WorkshopSurfaceTintKey.self] }
        set { self[WorkshopSurfaceTintKey.self] = newValue }
    }
    var workshopSurfaceFontDesign: String? {
        get { self[WorkshopSurfaceFontDesignKey.self] }
        set { self[WorkshopSurfaceFontDesignKey.self] = newValue }
    }
}

/// Responsive two-column composition without re-running package JavaScript on resize.
private struct WorkshopSurfaceFlow: Layout {
    let breakpoint: CGFloat
    let leadingWidth: CGFloat?
    let spacing: CGFloat
    let topAligned: Bool
    private func sizes(width: CGFloat, subviews: Subviews) -> [CGSize] {
        let horizontal = width >= breakpoint
        return subviews.enumerated().map { index, view in
            let proposed: CGFloat
            if !horizontal { proposed = width }
            else if let leadingWidth { proposed = index == 0 ? min(leadingWidth, width / 2) : max(0, width - min(leadingWidth, width / 2) - spacing) }
            else { proposed = max(0, (width - spacing * CGFloat(max(0, subviews.count - 1))) / CGFloat(max(1, subviews.count))) }
            return view.sizeThatFits(.init(width: proposed, height: nil))
        }
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 700, measured = sizes(width: width, subviews: subviews)
        return .init(width: width, height: width >= breakpoint ? measured.map(\.height).max() ?? 0 : measured.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, subviews.count - 1)))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let measured = sizes(width: bounds.width, subviews: subviews), horizontal = bounds.width >= breakpoint
        var x = bounds.minX, y = bounds.minY
        for (index, view) in subviews.enumerated() {
            let size = measured[index]
            view.place(at: .init(x: x, y: horizontal && !topAligned ? bounds.minY + (bounds.height - size.height) / 2 : y), anchor: .topLeading, proposal: .init(width: size.width, height: size.height))
            if horizontal { x += size.width + spacing } else { y += size.height + spacing }
        }
    }
}
