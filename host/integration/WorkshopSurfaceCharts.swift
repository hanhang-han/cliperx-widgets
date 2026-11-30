import AppKit
import SwiftUI

/// Generic rectangular data map. Geometry, labels, values and selection come from the package.
struct WorkshopSurfaceHeatmap: NSViewRepresentable {
    let node: WorkshopSurfaceNode
    let tint: Color
    let onSelect: (String) -> Void
    func makeNSView(context: Context) -> MapView { MapView() }
    func updateNSView(_ view: MapView, context: Context) {
        view.node = node; view.tint = NSColor(tint); view.onSelect = onSelect
        view.updateAccessibility(); view.needsDisplay = true
    }

    final class MapView: NSView {
        var node: WorkshopSurfaceNode?
        var tint = NSColor.systemGreen
        var onSelect: ((String) -> Void)?
        private var elements: [String: CellElement] = [:]
        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }

        private func rect(_ cell: WorkshopSurfaceCell) -> CGRect {
            let w = node?.canvasWidth ?? 1, h = node?.canvasHeight ?? 1
            return CGRect(x: cell.x / w * bounds.width, y: cell.y / h * bounds.height,
                          width: cell.width / w * bounds.width, height: cell.height / h * bounds.height).insetBy(dx: 1.5, dy: 1.5)
        }

        override func draw(_ dirtyRect: NSRect) {
            guard let node else { return }
            let cells = node.cells ?? []
            let maximum = max(1, cells.compactMap(\.value).max() ?? 1)
            let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            for cell in cells {
                let frame = rect(cell)
                guard dirtyRect.intersects(frame) else { continue }
                let amount = sqrt(max(0, cell.value ?? 0) / maximum)
                let level = (cell.value ?? 0) > 0 ? max(0.12, ceil(amount * 4) / 4) : 0
                let base = NSColor.controlBackgroundColor
                let fill = base.blended(withFraction: level * (dark ? 0.68 : 0.78), of: tint) ?? base
                fill.setFill()
                let shape = NSBezierPath(roundedRect: frame, xRadius: 4, yRadius: 4)
                shape.fill()
                NSColor.separatorColor.withAlphaComponent(0.36).setStroke()
                shape.lineWidth = 0.6
                if cell.value == nil { shape.setLineDash([2, 2], count: 2, phase: 0) }
                shape.stroke()
                if cell.selected == true {
                    tint.setStroke()
                    let ring = NSBezierPath(roundedRect: frame.insetBy(dx: -1, dy: -1), xRadius: 5, yRadius: 5)
                    ring.lineWidth = 1.7; ring.stroke()
                }
                let color = !dark && level >= 0.9 ? NSColor.white : NSColor.labelColor
                let size: CGFloat = cell.label.count > 3 ? 9 : 11
                let countHeight: CGFloat = node.showValues == true ? 10 : 0
                draw(cell.label, in: frame.offsetBy(dx: 0, dy: -countHeight / 2), font: .systemFont(ofSize: size, weight: .medium), color: color)
                if node.showValues == true {
                    let value = cell.value.map { $0 > 9_999 ? String(format: "%.1fk", $0 / 1000) : String(Int($0)) } ?? "—"
                    draw(value, in: frame.offsetBy(dx: 0, dy: 8), font: .monospacedDigitSystemFont(ofSize: 8, weight: .regular), color: color.withAlphaComponent(0.8))
                }
            }
        }

        private func draw(_ text: String, in frame: CGRect, font: NSFont, color: NSColor) {
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let size = (text as NSString).size(withAttributes: attributes)
            (text as NSString).draw(at: CGPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2), withAttributes: attributes)
        }

        override func mouseDown(with event: NSEvent) {
            guard node?.disabled != true else { return }
            let point = convert(event.locationInWindow, from: nil)
            if let cell = node?.cells?.first(where: { rect($0).contains(point) }) { onSelect?(cell.id) }
        }

        func updateAccessibility() {
            let cells = node?.cells ?? []
            let ids = Set(cells.map(\.id)); elements = elements.filter { ids.contains($0.key) }
            for cell in cells {
                let item = elements[cell.id] ?? CellElement()
                item.setAccessibilityParent(self); item.setAccessibilityRole(.button)
                item.setAccessibilityLabel(cell.detail ?? cell.label)
                item.setAccessibilityValue(cell.value.map { "\(Int($0)) 次" } ?? "支持待核对")
                item.setAccessibilityEnabled(node?.disabled != true)
                let inWindow = convert(rect(cell), to: nil)
                item.setAccessibilityFrame(window?.convertToScreen(inWindow) ?? .zero)
                item.press = { [weak self] in self?.onSelect?(cell.id) }
                elements[cell.id] = item
            }
            setAccessibilityElement(false)
            setAccessibilityChildren(cells.compactMap { elements[$0.id] })
        }

        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize); updateAccessibility(); needsDisplay = true
        }
        override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
    }

    final class CellElement: NSAccessibilityElement {
        var press: (() -> Void)?
        override func accessibilityPerformPress() -> Bool { guard isAccessibilityEnabled() else { return false }; press?(); return true }
    }
}

struct WorkshopSurfaceRanking: View {
    let node: WorkshopSurfaceNode
    let tint: Color
    let onSelect: (String) -> Void
    var body: some View {
        if (node.items ?? []).isEmpty {
            VStack(spacing: 8) {
                Text(node.placeholder ?? "暂无数据").font(.system(size: 11)).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(Array((node.items ?? []).enumerated()), id: \.element.id) { index, item in
                        Button { onSelect(item.id) } label: {
                            VStack(spacing: 4) {
                                HStack(spacing: 8) {
                                    Text(String(format: "%02d", index + 1)).font(.system(size: 9)).monospacedDigit().foregroundStyle(.tertiary).frame(width: 15)
                                    Text(item.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                                    Spacer(minLength: 3)
                                    Text(item.meta ?? "").font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
                                }
                                GeometryReader { geometry in
                                    Rectangle().fill(.primary.opacity(0.06))
                                    Rectangle().fill(tint.opacity(0.5)).frame(width: geometry.size.width * (item.progress ?? 0))
                                }.frame(height: 2).padding(.leading, 23)
                            }.padding(.horizontal, 7).padding(.vertical, 7)
                                .background(tint.opacity(item.selected == true ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 5))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(item.title + "，" + (item.meta ?? ""))
                    }
                }
            }.accessibilityLabel(node.label ?? "排行")
        }
    }
}

enum WorkshopSurfacePopoverMetrics {
    @MainActor static func size(_ manifest: WorkshopManifest?) -> CGSize {
        let screen = AppDelegate.shared?.panel?.screen ?? NSScreen.main
        return CGSize(width: max(380, min(manifest?.presentation?.popoverWidth ?? 900, (screen?.visibleFrame.width ?? 1024) - 32)),
                      height: max(260, min(manifest?.presentation?.popoverHeight ?? 620, (screen?.visibleFrame.height ?? 760) - 36)))
    }
}

struct WorkshopSurfacePopover: View {
    let instance: WidgetInstance
    var isPrepared = true
    @ObservedObject private var runtime: WorkshopInstanceRuntime
    @ObservedObject private var preferences = IslandWidgetPreferences.shared
    @ObservedObject private var presentation = WorkshopSurfacePresentation.shared
    @ObservedObject private var monitor = ClipboardMonitor.shared
    private let session: WorkshopSurfaceSession
    @Environment(\.islandDismissPopover) private var dismiss
    @Environment(\.workshopContentVisible) private var containerVisible

    init(instance: WidgetInstance, isPrepared: Bool = true) {
        self.instance = instance; self.isPrepared = isPrepared; runtime = WidgetWorkshopStore.shared.runtime(instance.id)
        session = WidgetWorkshopStore.shared.surfaceSession(for: instance)
    }

    var body: some View {
        let manifest = WidgetWorkshopStore.shared.manifest(instance.kind.pluginID)
        let size = WorkshopSurfacePopoverMetrics.size(manifest)
        let embeddedWeb = manifest?.application?.runtime == "web"
        VStack(spacing: 0) {
            // Window chrome stays usable even while the package is loading,
            // saving, or failing. It never waits for a package event.
            if !embeddedWeb { IslandPopoverHeader(title: manifest?.name ?? "组件") }
            if isPrepared, manifest?.application?.runtime == "web" {
                WorkshopApplicationPane(instance: instance, visible: containerVisible && presentation.prepared
                    && presentation.instance?.id == instance.id && monitor.islandState != .hidden, close: dismiss)
            } else if isPrepared, let root = runtime.snapshot?.surface {
                if manifest?.application != nil {
                    WorkshopApplicationControls(session: WidgetWorkshopStore.shared.applicationSession(for: instance),
                        visible: containerVisible && presentation.prepared && presentation.instance?.id == instance.id && monitor.islandState != .hidden)
                }
                WorkshopSurfaceNodeView(node: root, session: session)
                    .environment(\.workshopSurfaceTint, preferences.skin.accent)
                    .environment(\.workshopContentVisible, containerVisible && isPrepared && presentation.prepared
                        && presentation.instance?.id == instance.id && monitor.islandState != .hidden)
            }
            else if runtime.error != nil {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.circle").font(.system(size: 22)).foregroundStyle(.secondary)
                    Text("暂时无法打开，已有数据保留。").font(.system(size: 12))
                    Button("重试打开") { WorkshopSurfacePresentation.shared.dismiss(); WorkshopSurfacePresentation.shared.open(instance) }
                        .buttonStyle(IslandControlStyle(role: .secondary))
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            if let error = runtime.error {
                Text(error).font(.system(size: 11)).foregroundStyle(.secondary).padding(10)
            }
        }.frame(height: max(0, size.height - (embeddedWeb ? 0 : 24)))
            .islandPopoverSurface(width: size.width, contentInset: embeddedWeb ? 0 : 12)
            .overlay(alignment: .topTrailing) {
                if embeddedWeb && (!isPrepared || !WidgetWorkshopStore.shared.platform.applicationEnabled(for: instance)) {
                    Button(action: dismiss) { Image(systemName: "xmark") }
                        .buttonStyle(IslandControlStyle(role: .inline)).padding(8)
                        .accessibilityLabel("关闭组件")
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .onChange(of: runtime.surfaceDismissal) { _, _ in dismiss() }
            .onDisappear { session.leave() }
            .accessibilityIdentifier("widget-package-popover")
    }
}
