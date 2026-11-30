import SwiftUI

/// Shared control sizes and feedback for the island and its task surfaces.
struct IslandControlStyle: ButtonStyle {
    enum Role { case primary, secondary, icon, inline, text, filter }
    var role: Role = .text
    var selected = false
    var iconOnly = false
    var accentOverride: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        Control(configuration: configuration, role: role, selected: selected, iconOnly: iconOnly, accentOverride: accentOverride)
    }

    private struct Control: View {
        let configuration: ButtonStyle.Configuration
        let role: Role
        let selected: Bool
        let iconOnly: Bool
        let accentOverride: Color?
        @Environment(\.colorScheme) private var colorScheme
        private var skin: IslandSkin { colorScheme == .dark ? .matrix : .ticket }
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var hovered = false

        private var height: CGFloat {
            switch role {
            case .icon: 32
            case .inline, .text: 24
            case .filter: 26
            case .primary, .secondary: 28
            }
        }

        private var background: Color {
            if role == .primary { return accentOverride ?? skin.accent }
            if selected && role == .filter { return skin.navigationSelection }
            if enabled && configuration.isPressed { return skin.pressedSurface }
            if enabled && hovered { return role == .icon ? skin.controlHoverSurface : skin.hoverSurface }
            return role == .secondary ? skin.widgetSurface : .clear
        }

        private var foreground: Color {
            if configuration.role == .destructive { return IslandTint.rose.foreground(in: skin) }
            if role == .primary, accentOverride != nil { return .primary }
            if role == .primary { return Color(red: 33 / 255, green: 24 / 255, blue: 15 / 255) }
            if selected { return accentOverride ?? skin.accentText }
            switch role {
            case .icon, .inline, .text: return hovered && enabled ? skin.primaryText : skin.secondaryText
            default: return skin.primaryText
            }
        }

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .regular))
                .padding(.horizontal, role == .icon || role == .inline || iconOnly ? 0 : 8)
                .frame(width: role == .icon ? 32 : iconOnly ? height : nil)
                .frame(minWidth: role == .inline ? 24 : nil, minHeight: height)
                .foregroundStyle(foreground)
                .background(background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .environment(\.colorScheme, role == .primary ? (accentOverride == nil ? .light : .dark) : skin.scheme)
                .contentShape(RoundedRectangle(cornerRadius: 8))
                .opacity(enabled ? 1 : 0.4)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.11), value: hovered && enabled)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.11), value: configuration.isPressed)
                .onHover { hovered = $0 && enabled }
        }
    }
}

/// Card labels already provide their surface and sizing. Keep their hit targets stable.
struct IslandCardButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(enabled ? (configuration.isPressed ? 0.82 : 1) : 0.4)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.11), value: configuration.isPressed)
    }
}

struct IslandCopyButton: View {
    let text: String
    var title = "复制"
    var iconOnly = false
    @State private var copied = false
    @State private var copyRevision = UUID()

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            copied = NSPasteboard.general.setString(text, forType: .string)
            copyRevision = UUID()
        } label: {
            Label(copied ? "已复制" : title, systemImage: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 11))
                .labelStyle(IslandCopyLabelStyle(iconOnly: iconOnly))
        }
        .buttonStyle(IslandControlStyle(role: iconOnly ? .inline : .text))
        .foregroundStyle(.secondary)
        .help(copied ? "已复制" : title)
        .accessibilityLabel(copied ? "已复制" : title)
        .onChange(of: text) { _, _ in copied = false }
        .task(id: copyRevision) {
            guard copied else { return }
            do { try await Task.sleep(for: .milliseconds(1400)) } catch { return }
            copied = false
        }
    }
}

struct IslandHorizontalEdgeFade: ViewModifier {
    var enabled = true
    func body(content: Content) -> some View {
        content.mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                    .frame(width: enabled ? 8 : 0)
                Rectangle().fill(.black)
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: enabled ? 8 : 0)
            }
            .allowsHitTesting(false)
        }
    }
}

private struct IslandCopyLabelStyle: LabelStyle {
    let iconOnly: Bool
    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        if iconOnly { configuration.icon }
        else { HStack(spacing: 5) { configuration.icon; configuration.title } }
    }
}

enum IslandTaskLayout {
    static let headerHeight: CGFloat = 49
    static let topInset: CGFloat = IslandLayoutSpacing.taskTopInset
    static let bottomInset: CGFloat = IslandLayoutSpacing.taskBottomInset
    static let chromeHeight = headerHeight + topInset + bottomInset
    static let contentInset = IslandLayoutSpacing.taskContentInset
    static let minimumAnswerHeight = IslandLayoutSpacing.minimumAnswerHeight
    static let agentCardHeight: CGFloat = 120
    static let agentCompactCardHeight: CGFloat = 78
    static let agentOverviewHeight = chromeHeight + agentCardHeight + 28
    static let agentWorkspaceHeight: CGFloat = 540

    static func bodyHeight(for totalHeight: CGFloat) -> CGFloat {
        max(0, totalHeight - chromeHeight)
    }

    @MainActor static var popoverHeightLimit: CGFloat {
        let screen = AppDelegate.shared?.panel?.screen ?? NSScreen.main
        return max(160, min(420, (screen?.visibleFrame.height ?? 660) * 0.72))
    }
}

struct IslandTaskIcon: View {
    let symbol: String
    var tint: IslandTint = .blue
    @Environment(\.colorScheme) private var colorScheme
    private var skin: IslandSkin { colorScheme == .dark ? .matrix : .ticket }

    var body: some View {
        V3DesignIcon(systemName: symbol, size: 18, duotone: true)
            .foregroundStyle(tint.foreground(in: skin))
            .frame(width: 24, height: 24)
            .accessibilityHidden(true)
    }
}

/// Tasks share a fixed header, a bounded content viewport and a persistent footer.
struct IslandTaskSurface<Header: View, Content: View, Footer: View>: View {
    @ObservedObject private var preferences = IslandWidgetPreferences.shared
    let height: CGFloat
    let isCollapsed: Bool
    private let surface: Color?
    private let header: Header
    private let content: Content
    private let footer: Footer

    init(height: CGFloat, isCollapsed: Bool = false, surface: Color? = nil,
         @ViewBuilder header: () -> Header, @ViewBuilder content: () -> Content,
         @ViewBuilder footer: () -> Footer) {
        self.height = height
        self.isCollapsed = isCollapsed
        self.surface = surface
        self.header = header()
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, IslandTaskLayout.contentInset)
                .frame(height: IslandTaskLayout.headerHeight)
                .overlay(alignment: .bottom) {
                    if !isCollapsed {
                        Rectangle().fill(preferences.skin.line).frame(height: 1)
                    }
                }
            if !isCollapsed {
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .clipped()
                footer
            }
        }
            .frame(height: max(0, height - IslandTaskLayout.topInset - IslandTaskLayout.bottomInset), alignment: .top)
            .clipped()
            .background(surface ?? preferences.skin.taskSurface,
                        in: RoundedRectangle(cornerRadius: 18))
            .overlay {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(preferences.skin.line, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .padding(.horizontal, IslandLayoutSpacing.shellSideInset)
            .padding(.top, IslandTaskLayout.topInset)
            .padding(.bottom, IslandTaskLayout.bottomInset)
            .foregroundStyle(preferences.skin.primaryText, preferences.skin.secondaryText, preferences.skin.mutedText)
            .tint(preferences.skin.accent)
    }
}

extension IslandTaskSurface where Footer == EmptyView {
    init(height: CGFloat, isCollapsed: Bool = false, surface: Color? = nil,
         @ViewBuilder header: () -> Header, @ViewBuilder content: () -> Content) {
        self.init(height: height, isCollapsed: isCollapsed, surface: surface, header: header, content: content, footer: { EmptyView() })
    }
}

/// Measures the full content so short popovers stay compact and long ones scroll.
struct IslandBoundedScroll<Content: View>: View {
    let maximumHeight: CGFloat
    @ViewBuilder let content: Content
    @State private var contentHeight: CGFloat = 1

    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .background {
                    GeometryReader { geometry in
                        Color.clear.preference(key: IslandNaturalHeightKey.self, value: geometry.size.height)
                    }
                }
        }
        .scrollIndicators(.never)
        .frame(height: min(max(1, contentHeight), max(0, maximumHeight)))
        .onPreferenceChange(IslandNaturalHeightKey.self) { contentHeight = ceil($0) }
    }
}

private struct IslandNaturalHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct IslandPopover<Panel: View>: ViewModifier {
    @Binding var isPresented: Bool
    var forwardsEscapeToIsland = true
    var highlightsAnchor = true
    var dismissOnAnchorClick = true
    var consumesAnchorClick: ((CGPoint, CGSize) -> Bool)? = nil
    @State private var id = UUID()
    @State private var presentation = IslandPopoverPresentation()
    @State private var dismissal: Task<Void, Never>?
    @State private var isAbove = false
    @ObservedObject private var preferences = IslandWidgetPreferences.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.self) private var inheritedEnvironment
    let panel: () -> Panel

    func body(content: Content) -> some View {
        content.background {
            IslandPopoverAnchor(isPresented: presentation.isPresented, interactive: isPresented,
                                forwardsEscapeToIsland: forwardsEscapeToIsland,
                                dismissOnAnchorClick: dismissOnAnchorClick,
                                consumesAnchorClick: consumesAnchorClick,
                                onDismiss: { isPresented = false }, onShown: {
                guard isPresented else { return }
                presentation.reveal()
            }, onPlacement: { isAbove = $0 }) { generation, didReveal in
                IslandPopoverReveal(isRevealed: presentation.isRevealed, isPresented: isPresented,
                                    isAbove: isAbove, reduceMotion: reduceMotion,
                                    generation: generation, didReveal: didReveal) {
                    panel()
                        .environment(\.islandDismissPopover, { isPresented = false })
                        // Restoring the inherited environment inside the local
                        // override would replace dismiss with its empty default.
                        .environment(\.self, inheritedEnvironment)
                }
                    .allowsHitTesting(isPresented)
                    .disabled(!isPresented)
                    .accessibilityHidden(!isPresented)
            }
        }
        .overlay {
            if isPresented && highlightsAnchor {
                RoundedRectangle(cornerRadius: preferences.skin.widgetRadius)
                    .strokeBorder(preferences.skin.edgeHover, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: isPresented) { _, open in
            dismissal?.cancel()
            if open {
                IslandAIWorkspace.shared.presentPopover(id: id, forwardsEscapeToIsland: forwardsEscapeToIsland) { isPresented = false }
                IslandActivityController.shared.refreshProtection()
                presentation.open()
            }
            else {
                guard presentation.isPresented else { return }
                let token = withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                    presentation.beginDismissal()
                }
                if reduceMotion { presentation.finishDismissal(token) }
                else {
                    dismissal = Task { @MainActor in
                        do { try await Task.sleep(for: .milliseconds(140)) } catch { return }
                        guard !isPresented else { return }
                        presentation.finishDismissal(token)
                    }
                }
            }
        }
        .onChange(of: presentation.isPresented) { _, visible in
            if !visible { IslandAIWorkspace.shared.clearPopover(id: id); IslandActivityController.shared.refreshProtection() }
        }
        .onChange(of: reduceMotion) { _, reduced in
            guard reduced else { return }
            dismissal?.cancel()
            if isPresented {
                presentation.open()
                withAnimation(nil) { presentation.reveal() }
            } else { reset() }
        }
        .onAppear {
            if isPresented {
                IslandAIWorkspace.shared.presentPopover(id: id, forwardsEscapeToIsland: forwardsEscapeToIsland) { isPresented = false }
                IslandActivityController.shared.refreshProtection()
                presentation.open()
            }
        }
        .onDisappear { reset() }
    }

    private func reset() {
        dismissal?.cancel()
        presentation.reset()
        isPresented = false
        IslandAIWorkspace.shared.clearPopover(id: id)
        IslandActivityController.shared.refreshProtection()
    }
}

/// This state and its animation completion live in the popover's NSHostingView
/// graph. The anchor's graph only requests reveal; it cannot observe completion
/// of an implicit animation running in a separately hosted root view.
private struct IslandPopoverReveal<Content: View>: View {
    let isRevealed: Bool
    let isPresented: Bool
    let isAbove: Bool
    let reduceMotion: Bool
    let generation: UInt64
    let didReveal: () -> Void
    @ViewBuilder let content: Content
    @State private var progress: CGFloat = 0
    @State private var transition = UUID()

    private struct Request: Equatable {
        let visible: Bool
        let reduceMotion: Bool
        let generation: UInt64
    }

    var body: some View {
        let request = Request(visible: isRevealed && isPresented, reduceMotion: reduceMotion, generation: generation)
        content
            .mask(alignment: isAbove ? .bottom : .top) {
                GeometryReader { geometry in
                    VStack(spacing: 0) {
                        if isAbove { Spacer(minLength: 0) }
                        Rectangle().frame(height: geometry.size.height * progress)
                        if !isAbove { Spacer(minLength: 0) }
                    }
                }
            }
            .offset(y: (1 - progress) * (isAbove ? 8 : -8))
            .onChange(of: request, initial: true) { _, next in
                let token = UUID()
                transition = token
                let animation: Animation? = next.reduceMotion ? nil : next.visible
                    ? .timingCurve(0.18, 0.78, 0.22, 1, duration: 0.24)
                    : .easeOut(duration: 0.14)
                withAnimation(animation, completionCriteria: .removed) {
                    progress = next.visible ? 1 : 0
                } completion: {
                    guard next.visible, transition == token else { return }
                    didReveal()
                }
            }
            .onDisappear { transition = UUID() }
    }
}

private struct IslandPopoverDismissKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}
extension EnvironmentValues {
    var islandDismissPopover: () -> Void {
        get { self[IslandPopoverDismissKey.self] }
        set { self[IslandPopoverDismissKey.self] = newValue }
    }
}

/// The shell is deliberately arrowless and painted; NSPopover adds a second
/// system material and its own reveal animation around the approved card.
final class IslandPopoverPanel: NSPanel {
    init(popoverTitle: String = "灵剪小组件") {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        identifier = .init("CliperXWidgetPopover"); title = popoverTitle
        isReleasedWhenClosed = false; isOpaque = false
        backgroundColor = .clear; hasShadow = true
        animationBehavior = .none; hidesOnDeactivate = false
        collectionBehavior = [.fullScreenAuxiliary, .transient]
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

struct IslandPopoverAnchor<Panel: View>: NSViewRepresentable {
    let isPresented: Bool
    let interactive: Bool
    var forwardsEscapeToIsland = true
    var dismissOnAnchorClick = true
    var consumesAnchorClick: ((CGPoint, CGSize) -> Bool)? = nil
    let onDismiss: () -> Void
    let onShown: () -> Void
    let onPlacement: (Bool) -> Void
    @ViewBuilder let panel: (UInt64, @escaping () -> Void) -> Panel

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> AnchorView { AnchorView() }
    func updateNSView(_ anchor: AnchorView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onDismiss = onDismiss
        coordinator.onShown = onShown
        coordinator.onPlacement = onPlacement
        coordinator.forwardsEscapeToIsland = forwardsEscapeToIsland
        coordinator.dismissOnAnchorClick = dismissOnAnchorClick
        coordinator.consumesAnchorClick = consumesAnchorClick
        anchor.changed = { [weak coordinator] in coordinator?.position() }
        anchor.detached = { [weak coordinator] in coordinator?.hide() }
        coordinator.update(anchor: anchor, presented: isPresented, interactive: interactive) { generation, didReveal in
            AnyView(panel(generation, didReveal))
        }
    }
    static func dismantleNSView(_ anchor: AnchorView, coordinator: Coordinator) {
        anchor.changed = {}; anchor.detached = {}; coordinator.hide()
    }

    final class AnchorView: NSView {
        var changed: () -> Void = {}
        var detached: () -> Void = {}
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { detached() } else { changed() }
        }
        override func setFrameOrigin(_ newOrigin: NSPoint) {
            let old = frame.origin; super.setFrameOrigin(newOrigin)
            if old != newOrigin { changed() }
        }
    }

    @MainActor final class Coordinator {
        var onDismiss: () -> Void = {}
        var onShown: () -> Void = {}
        var onPlacement: (Bool) -> Void = { _ in }
        var forwardsEscapeToIsland = true
        var dismissOnAnchorClick = true
        var consumesAnchorClick: ((CGPoint, CGSize) -> Bool)? = nil
        private weak var anchor: AnchorView?
        private weak var owner: NSWindow?
        private weak var previousResponder: NSResponder?
        private var window: IslandPopoverPanel?
        private var hosting: NSHostingView<AnyView>?
        private var observations: [NSObjectProtocol] = []
        private var localMonitor: Any?
        private var globalMonitor: Any?
        private var presented = false
        private var hasShown = false
        private var interactive = false
        private var queued = false
        private var above: Bool?
        private var presentationGeneration: UInt64 = 0
        private var needsReveal = false
        private var revealed = false
        private var needsAccessibilityLayout = false

        func update(anchor: AnchorView, presented: Bool, interactive: Bool,
                    content: (UInt64, @escaping () -> Void) -> AnyView) {
            if self.presented != presented || self.interactive != interactive {
                presentationGeneration &+= 1
                needsReveal = interactive
                revealed = false
            }
            self.anchor = anchor; self.presented = presented
            guard presented else { hide(); return }
            let interactionChanged = self.interactive != interactive
            self.interactive = interactive
            let generation = presentationGeneration
            let hostedContent = content(generation) { [weak self] in
                guard let self, self.presentationGeneration == generation,
                      self.presented, self.interactive else { return }
                self.revealed = true
                self.publishAccessibilityLayout()
            }
            if window == nil {
                let panel = IslandPopoverPanel()
                panel.alphaValue = 0
                let host = NSHostingView(rootView: measured(hostedContent))
                hosting = host; window = panel; panel.contentView = host
            } else { hosting?.rootView = measured(hostedContent) }
            needsAccessibilityLayout = interactive
            window?.ignoresMouseEvents = !interactive
            if hasShown && interactionChanged { animateOpacity(visible: interactive) }
            position()
        }

        private func measured(_ content: AnyView) -> AnyView {
            AnyView(content.fixedSize().background {
                GeometryReader { geometry in
                    Color.clear.preference(key: IslandPopoverSizeKey.self, value: geometry.size)
                }
            }.onPreferenceChange(IslandPopoverSizeKey.self) { [weak self] _ in self?.position() })
        }

        func position() {
            guard presented, !queued else { return }
            queued = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.queued = false
                self.layoutAndShow()
            }
        }

        private func layoutAndShow() {
            guard presented, hasShown || interactive,
                  let anchor, let source = anchor.window, let panel = window, let host = hosting else { return }
            if owner !== source {
                if let owner { owner.removeChildWindow(panel) }
                owner = source; previousResponder = source.firstResponder
                source.addChildWindow(panel, ordered: .above)
                panel.level = source.level
                installMonitors(source: source)
            }
            host.layoutSubtreeIfNeeded()
            let size = host.fittingSize
            guard size.width > 0, size.height > 0 else { return }
            let screen = source.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? source.frame
            let rect = source.convertToScreen(anchor.convert(anchor.bounds, to: nil))
            let placement = IslandPopoverLayout.place(anchor: rect, size: size, screen: screen)
            if above != placement.isAbove { above = placement.isAbove; onPlacement(placement.isAbove) }
            if panel.frame != placement.frame { panel.setFrame(placement.frame, display: true) }
            // Resolve the hosted tree at its final bounds before publishing the
            // window or its accessibility layout. The initial panel is zero-size.
            host.layoutSubtreeIfNeeded()
            if !panel.isVisible { panel.orderFront(nil) }
            if !hasShown {
                hasShown = true
                panel.makeKey()
                animateOpacity(visible: interactive)
            }
            if needsReveal, interactive {
                needsReveal = false
                onShown()
            }
            publishAccessibilityLayout()
        }

        private func publishAccessibilityLayout() {
            guard needsAccessibilityLayout, revealed, presented, interactive,
                  let panel = window, panel.isVisible, let host = hosting else { return }
            host.layoutSubtreeIfNeeded()
            needsAccessibilityLayout = false
            // A separate NSHostingView first appears with a collapsed reveal
            // mask and may initially contain only a loading view. Announce its
            // committed layout after reveal and after subsequent root updates.
            let affected = NSAccessibility.unignoredAncestor(of: host) ?? panel
            NSAccessibility.post(element: panel, notification: .layoutChanged, userInfo: [.uiElements: [affected]])
        }

        private func animateOpacity(visible: Bool) {
            guard let window else { return }
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                window.alphaValue = visible ? 1 : 0
            } else {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = visible ? 0.22 : 0.14
                    context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    window.animator().alphaValue = visible ? 1 : 0
                }
            }
        }

        private func installMonitors(source: NSWindow) {
            removeMonitors()
            for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didChangeScreenNotification] {
                observations.append(NotificationCenter.default.addObserver(forName: name, object: source, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.position() }
                })
            }
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) { [weak self, weak source] event in
                guard let self, self.interactive, let panel = self.window else { return event }
                if event.type == .keyDown {
                    if event.keyCode == 53 {
                        guard event.window === panel || event.window === source || event.window?.parent === panel else { return event }
                        self.onDismiss()
                        if let island = source as? DynamicIslandPanel {
                            if self.forwardsEscapeToIsland { island.cancelOperation(nil) }
                            else { island.consumePopoverEscape() }
                        }
                        return nil
                    }
                    return event
                }
                if event.window === panel || event.window?.parent === panel || event.window?.level == .popUpMenu { return event }
                if let anchor = self.anchor, event.window === anchor.window {
                    let point = anchor.convert(event.locationInWindow, from: nil)
                    let onAnchor = anchor.bounds.contains(point) && (self.consumesAnchorClick?(point, anchor.bounds.size) ?? true)
                    if onAnchor, !self.dismissOnAnchorClick {
                        return nil
                    }
                    self.onDismiss()
                    // Consume the toggle click so it cannot activate the parent
                    // window first, or reach the Button and reopen the popup.
                    if onAnchor, event.type == .leftMouseDown, !event.modifierFlags.contains(.control) { return nil }
                    event.window?.makeKey()
                    return event
                }
                self.onDismiss()
                return event
            }
            let expectedPanel = window
            globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self, weak expectedPanel] _ in
                // AppKit calls event-monitor handlers on the main thread. Do
                // not queue this event into a later presentation of the panel.
                MainActor.assumeIsolated {
                    guard let self, self.interactive, self.window === expectedPanel else { return }
                    self.onDismiss()
                }
            }
        }

        private func removeMonitors() {
            if let localMonitor { NSEvent.removeMonitor(localMonitor) }
            if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
            localMonitor = nil; globalMonitor = nil
            observations.forEach(NotificationCenter.default.removeObserver)
            observations = []
        }

        func hide() {
            presentationGeneration &+= 1
            needsReveal = false; revealed = false; needsAccessibilityLayout = false
            presented = false; hasShown = false; interactive = false; removeMonitors()
            if let window {
                let restore = window.isKeyWindow
                owner?.removeChildWindow(window); window.close()
                if restore, let owner, owner.isVisible {
                    owner.makeKey()
                    if let previousResponder { owner.makeFirstResponder(previousResponder) }
                }
            }
            window = nil; hosting = nil; owner = nil; previousResponder = nil; above = nil
        }
    }
}

private struct IslandPopoverSizeKey: PreferenceKey {
    static let defaultValue = CGSize.zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) { value = nextValue() }
}

struct IslandPopoverHeader: View {
    let title: String
    @Environment(\.islandDismissPopover) private var dismiss
    @ObservedObject private var preferences = IslandWidgetPreferences.shared
    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 12, weight: .medium)).lineLimit(2)
            Spacer(minLength: 4)
            Button(action: dismiss) { V3DesignIcon(name: "close", size: 16) }
                .buttonStyle(IslandControlStyle(role: .inline)).help("关闭")
                .accessibilityLabel("关闭\(title)")
        }
        .foregroundStyle(preferences.skin.primaryText)
        .padding(.horizontal, 2).padding(.bottom, 9)
        .overlay(alignment: .bottom) { Rectangle().fill(preferences.skin.edge).frame(height: 1) }
        .padding(.bottom, 6)
    }
}

struct IslandPopoverRow: View {
    let title: String
    var symbol = "terminal"
    var detail: String? = nil
    var selected = false
    let action: () -> Void
    @ObservedObject private var preferences = IslandWidgetPreferences.shared
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                V3DesignIcon(name: selected ? "check" : symbol, size: 18)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 11, weight: .medium))
                    if let detail, !detail.isEmpty {
                        Text(detail).font(.system(size: 10)).foregroundStyle(preferences.skin.mutedText)
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(preferences.skin.bodyText)
            .padding(.horizontal, 8).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .background(hovered && enabled ? preferences.skin.pressedSurface : .clear, in: RoundedRectangle(cornerRadius: 6))
        .opacity(enabled ? 1 : 0.4)
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.11), value: hovered)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct IslandPopoverSurface: ViewModifier {
    @ObservedObject private var preferences = IslandWidgetPreferences.shared
    let width: CGFloat
    let contentInset: CGFloat

    func body(content: Content) -> some View {
        let screenWidth = (AppDelegate.shared?.panel?.screen ?? NSScreen.main)?.visibleFrame.width ?? width + 32
        content.padding(contentInset)
            .frame(width: min(width, max(200, screenWidth - 32)))
            .background(preferences.skin.popoverSurface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(preferences.skin.edgeHover, lineWidth: 1))
            .foregroundStyle(preferences.skin.bodyText, preferences.skin.secondaryText, preferences.skin.mutedText)
            .environment(\.colorScheme, preferences.skin.scheme)
            .tint(preferences.skin.accent)
            .presentationBackground(.clear)
    }
}

extension View {
    func islandPopover<Panel: View>(isPresented: Binding<Bool>, forwardsEscapeToIsland: Bool = true, highlightsAnchor: Bool = true, dismissOnAnchorClick: Bool = true, consumesAnchorClick: ((CGPoint, CGSize) -> Bool)? = nil,
                                    @ViewBuilder panel: @escaping () -> Panel) -> some View {
        modifier(IslandPopover(isPresented: isPresented, forwardsEscapeToIsland: forwardsEscapeToIsland, highlightsAnchor: highlightsAnchor, dismissOnAnchorClick: dismissOnAnchorClick, consumesAnchorClick: consumesAnchorClick, panel: panel))
    }

    func islandPopoverSurface(width: CGFloat, contentInset: CGFloat = 12) -> some View {
        modifier(IslandPopoverSurface(width: width, contentInset: contentInset))
    }
}
