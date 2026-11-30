import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// A bounded pair of labeled readings; labels and values come from the package.
struct WorkshopReadingsCard: View {
    let readings: [WorkshopDetailRow]
    let symbol: String
    var style: [String: String] = [:]
    private var appearance: WorkshopCardAppearanceStyle { WorkshopCardAppearanceStyle(style) }
    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 9) {
                if geometry.size.width > 200 { Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(.secondary) }
                ForEach(Array(readings.enumerated()), id: \.offset) { index, reading in
                    if index > 0 { Rectangle().fill(.primary.opacity(0.1)).frame(width: 0.5, height: 25) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(reading.label).font(.system(size: 9 * appearance.scale, design: appearance.design)).foregroundStyle(.secondary).lineLimit(1)
                        Text(reading.value).font(.system(size: 13 * appearance.scale, weight: appearance.weight, design: appearance.design)).monospacedDigit().foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.65)
                            .contentTransition(appearance.numericTransition)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(.horizontal, 10).frame(height: geometry.size.height)
        }
        .foregroundStyle(Color.primary)
    }
}

/// Shared by text, photo and metric cards so the editor and installed card use
/// the same background and semantic colour scheme without replacing content.
struct WorkshopCardAppearanceStyle {
    let values: [String: String]
    init(_ values: [String: String]) { self.values = values }
    var design: Font.Design { WorkshopAppearanceColors.fontDesign(values["font"]) }
    var weight: Font.Weight {
        switch values["weight"] { case "regular": .regular; case "semibold": .semibold; case "bold": .bold; default: .medium }
    }
    var scale: CGFloat { values["textSize"] == "large" ? 1.18 : values["textSize"] == "small" ? 0.88 : 1 }
    var numericTransition: ContentTransition { values["animation"] == "numeric" ? .numericText() : .identity }
}

enum WorkshopAppearanceColors {
    static func nsColor(_ value: String) -> NSColor {
        let hex = UInt64(value.dropFirst(), radix: 16) ?? 0x34445a
        return NSColor(srgbRed: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
                       blue: Double(hex & 255) / 255, alpha: 1)
    }
    static func fontDesign(_ value: String?) -> Font.Design {
        switch value { case "rounded": .rounded; case "serif": .serif; case "monospaced": .monospaced; default: .default }
    }
    static func scheme(kind: String?, color: String?, secondaryColor: String?, opacity: Double,
                       foreground: String?, inherited: ColorScheme) -> ColorScheme {
        if foreground == "light" { return .dark }
        if foreground == "dark" { return .light }
        guard opacity >= 0.5 else { return inherited }
        if kind == "image" { return .dark }
        guard kind == "solid" || kind == "gradient" else { return inherited }
        let first = nsColor(color ?? "#34445a")
        let second = kind == "gradient" ? nsColor(secondaryColor ?? "#677d92") : first
        let brightness = (first.redComponent + second.redComponent) * 0.1063
            + (first.greenComponent + second.greenComponent) * 0.3576
            + (first.blueComponent + second.blueComponent) * 0.0361
        return brightness > 0.55 ? .light : .dark
    }
}

struct WorkshopCardAppearance<Content: View>: View {
    let style: [String: String]
    let assets: [String: String]
    let animationValue: String
    let content: Content
    @Environment(\.colorScheme) private var inheritedScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.workshopContentVisible) private var contentVisible

    init(style: [String: String], assets: [String: String] = [:], animationValue: String = "",
         @ViewBuilder content: () -> Content) {
        self.style = style; self.assets = assets; self.animationValue = animationValue; self.content = content()
    }
    private var opacity: Double { Double(style["backgroundOpacity"] ?? "1") ?? 1 }
    private var scheme: ColorScheme {
        WorkshopAppearanceColors.scheme(kind: style["background"], color: style["color"], secondaryColor: style["secondaryColor"],
                                        opacity: opacity, foreground: style["foreground"], inherited: inheritedScheme)
    }
    private func color(_ key: String, fallback: String) -> Color { Color(nsColor: WorkshopAppearanceColors.nsColor(style[key] ?? fallback)) }
    private var image: String? {
        guard let value = style["backgroundImage"] else { return nil }
        return value.hasPrefix("asset:") ? assets[String(value.dropFirst(6))] : value
    }
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Group {
                    switch style["background"] {
                    case "solid": color("color", fallback: "#34445a")
                    case "gradient": LinearGradient(colors: [color("color", fallback: "#34445a"), color("secondaryColor", fallback: "#677d92")], startPoint: .topLeading, endPoint: .bottomTrailing)
                    case "image":
                        if let image {
                            WorkshopEmbeddedImage(source: image).scaledToFill().frame(width: geometry.size.width, height: geometry.size.height).clipped()
                            (scheme == .dark ? Color.black : Color.white).opacity(0.35)
                        }
                    default: Color.clear
                    }
                }.opacity(opacity).allowsHitTesting(false).accessibilityHidden(true)
                content
                    .phaseAnimator(reduceMotion || !contentVisible || style["animation"] != "pulse" ? [false] : [false, true], trigger: animationValue) { content, phase in
                        content.scaleEffect(phase ? 0.96 : 1)
                    } animation: { _ in .easeInOut(duration: 0.2) }
            }
            .environment(\.colorScheme, scheme).foregroundStyle(.primary)
            .animation(reduceMotion || !contentVisible || style["animation"] != "numeric" ? nil : .easeOut(duration: 0.2), value: animationValue)
        }
        .clipShape(RoundedRectangle(cornerRadius: IslandWidgetPreferences.shared.skin.widgetRadius))
    }
}

extension View {
    @ViewBuilder func workshopCardAppearance(style: [String: String], assets: [String: String], value: String) -> some View {
        if style.isEmpty { self }
        else { WorkshopCardAppearance(style: style, assets: assets, animationValue: value) { self } }
    }
}

private enum WorkshopImage {
    static func thumbnail(_ data: Data, maximum: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maximum,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary)
    }
    @MainActor static func importImage(icon: Bool) async throws -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = icon ? "选择组件图标" : "选择组件背景"
        guard let parent = NSApp.keyWindow else { return nil }
        let response = await withCheckedContinuation { continuation in
            panel.beginSheetModal(for: parent) { response in continuation.resume(returning: response) }
        }
        guard response == .OK, let url = panel.url else { return nil }
        guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 20971520 else {
            throw WorkshopError.invalid("原图请控制在 20 MB 以内。")
        }
        let data = try Data(contentsOf: url)
        guard let image = thumbnail(data, maximum: icon ? 256 : 1024) else { throw WorkshopError.invalid("无法读取这张图片。") }
        let bitmap = NSBitmapImageRep(cgImage: image)
        let type: NSBitmapImageRep.FileType = icon ? .png : .jpeg
        guard let encoded = bitmap.representation(using: type, properties: [.compressionFactor: 0.8]) else {
            throw WorkshopError.invalid("图片转换失败。")
        }
        let result = "data:image/" + (icon ? "png" : "jpeg") + ";base64," + encoded.base64EncodedString()
        _ = try WorkshopAppearance.imageData(result)
        return result
    }
}

private struct WorkshopEmbeddedImage: View {
    let source: String
    var maximum = 1024
    @State private var image: CGImage?
    var body: some View {
        Group {
            if let image { Image(decorative: image, scale: 1).resizable() }
            else { Color.clear }
        }
        .task(id: source) {
            image = (try? WorkshopAppearance.imageData(source)).flatMap { WorkshopImage.thumbnail($0, maximum: maximum) }
        }
    }
}

struct WorkshopAppearanceCard: View {
    let title: String
    let value: String
    let subtitle: String?
    var countdownTo: String? = nil
    let symbol: String
    let style: [String: String]
    var assets: [String: String] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var appearance: WorkshopCardAppearanceStyle { WorkshopCardAppearanceStyle(style) }
    private var design: Font.Design { appearance.design }
    private var weight: Font.Weight { appearance.weight }
    private var scale: CGFloat { appearance.scale }
    private func resource(_ key: String) -> String? {
        guard let source = style[key] else { return nil }
        return source.hasPrefix("asset:") ? assets[String(source.dropFirst(6))] : source
    }
    @ViewBuilder private var icon: some View {
        if style["iconSource"] != "symbol", let source = resource("iconImage") {
            WorkshopEmbeddedImage(source: source, maximum: 256).scaledToFit()
        } else {
            Image(systemName: style["icon"] ?? symbol).resizable().scaledToFit().padding(5)
        }
    }
    private func reading(size: CGFloat) -> some View {
        Group {
            if let target = countdownTo.flatMap(WorkshopDate.parse), target > Date.now {
                Text(timerInterval: Date.now...target, countsDown: true)
            } else { Text(value) }
        }.font(.system(size: size * scale, weight: weight, design: design)).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.55).layoutPriority(2)
            .contentTransition(style["animation"] == "numeric" && !reduceMotion ? .numericText() : .identity)
            .animation(reduceMotion || style["animation"] != "numeric" ? nil : .easeOut(duration: 0.2), value: value)
    }
    @ViewBuilder private func content(wide: Bool) -> some View {
        if style["layout"] == "centered" {
            VStack(spacing: 1) {
                HStack(spacing: 4) { icon.frame(width: 11, height: 11); Text(title).font(.system(size: 9, design: design)).lineLimit(1) }
                    .foregroundStyle(.secondary)
                reading(size: 18)
            }.frame(maxWidth: .infinity)
        } else if style["layout"] == "value" {
            HStack(spacing: 5) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        if !wide { icon.frame(width: 11, height: 11) }
                        Text(title).font(.system(size: 9, design: design)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    reading(size: 18)
                    if wide, let subtitle, !subtitle.isEmpty {
                        Text(subtitle).font(.system(size: 10, design: design)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                if wide { Spacer(minLength: 0); icon.frame(width: 27, height: 27) }
            }
        } else {
            HStack(spacing: 7) {
                icon.frame(width: 27, height: 27).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 9, design: design)).foregroundStyle(.secondary).lineLimit(1)
                    HStack(spacing: 4) {
                        reading(size: 11)
                        if wide, let subtitle { Text(subtitle).font(.system(size: 10, design: design)).foregroundStyle(.secondary).lineLimit(1) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    var body: some View {
        WorkshopCardAppearance(style: style, assets: assets, animationValue: value) {
            GeometryReader { geometry in
                content(wide: geometry.size.width >= 180).padding(.horizontal, 8).padding(.vertical, 5)
            }
        }
    }
}

struct WorkshopAppearanceEditor: View {
    let instance: WidgetInstance
    let manifest: WorkshopManifest
    let snapshot: WorkshopSnapshot?
    let done: () -> Void
    @State private var overrides: [String: String]
    @State private var error: String?
    @State private var previewWide = true
    init(instance: WidgetInstance, manifest: WorkshopManifest, snapshot: WorkshopSnapshot?, done: @escaping () -> Void) {
        self.instance = instance; self.manifest = manifest; self.snapshot = snapshot; self.done = done
        _overrides = State(initialValue: instance.appearance ?? [:])
    }
    private var resolved: [String: String] { (manifest.appearance ?? [:]).merging(overrides) { _, new in new } }
    private var dedicatedLayout: Bool { snapshot?.readings != nil || snapshot?.image != nil || snapshot?.coverText != nil }
    @ViewBuilder private var preview: some View {
        let assets = WidgetWorkshopStore.shared.package(manifest.id)?.assets ?? [:]
        if let snapshot, let readings = snapshot.readings {
            WorkshopReadingsCard(readings: readings, symbol: snapshot.symbol ?? manifest.symbol, style: resolved)
                .workshopCardAppearance(style: resolved, assets: assets, value: snapshot.value)
        } else if let snapshot, snapshot.image != nil || snapshot.coverText != nil {
            WorkshopImageCard(reference: snapshot.image, instance: instance.id, library: WidgetWorkshopStore.shared.images,
                              title: snapshot.title, value: snapshot.value, subtitle: snapshot.subtitle,
                              embedded: snapshot.image.flatMap { $0.hasPrefix("asset:") ? assets[String($0.dropFirst(6))] : nil },
                              coverText: snapshot.coverText, style: resolved)
                .workshopCardAppearance(style: resolved, assets: assets, value: snapshot.value)
        } else {
            WorkshopAppearanceCard(title: snapshot?.title ?? manifest.name, value: snapshot?.value ?? "预览", subtitle: snapshot?.subtitle,
                                   countdownTo: snapshot?.countdownTo, symbol: snapshot?.symbol ?? manifest.symbol, style: resolved, assets: assets)
        }
    }
    private var validation: String? { do { try WorkshopAppearance.validate(resolved); return nil } catch { return error.localizedDescription } }
    private func binding(_ key: String, fallback: String) -> Binding<String> {
        Binding(get: { resolved[key] ?? fallback }, set: { overrides[key] = $0; error = nil })
    }
    private func picker(_ title: String, key: String, options: [(String, String)], fallback: String) -> some View {
        Picker(title, selection: binding(key, fallback: fallback)) {
            ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
        }.font(.system(size: 11)).accessibilityLabel(title)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("组件外观").font(.system(size: 13, weight: .semibold)); Spacer(); Button("关闭", action: done).buttonStyle(.borderless) }
            preview
                .frame(width: previewWide ? 240 : 112, height: 54).frame(maxWidth: .infinity)
            Toggle("双格预览", isOn: $previewWide).toggleStyle(.switch).controlSize(.mini).font(.system(size: 11))
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    if !dedicatedLayout {
                        picker("布局", key: "layout", options: [("standard", "图标在左"), ("centered", "居中排列"), ("value", "突出数值")], fallback: "standard")
                        Picker("系统图标", selection: Binding(get: { resolved["icon"] ?? manifest.symbol }, set: { overrides["icon"] = $0; overrides["iconSource"] = "symbol" })) {
                            let symbols = [("calendar", "日历"), ("heart", "爱心"), ("star", "星星"), ("photo", "照片"), ("text.alignleft", "文字"), ("sparkles", "灵感"), ("flag", "目标"), ("clock", "时钟")]
                            if !symbols.contains(where: { $0.0 == (resolved["icon"] ?? manifest.symbol) }) { Text("作者图标").tag(resolved["icon"] ?? manifest.symbol) }
                            ForEach(symbols, id: \.0) { Label($0.1, systemImage: $0.0).tag($0.0) }
                        }.font(.system(size: 11))
                        HStack {
                            Button("选择图片图标…") { chooseImage(icon: true) }
                            if resolved["iconImage"] != nil { Button("使用系统图标") { overrides["iconSource"] = "symbol" } }
                        }.font(.system(size: 11)).buttonStyle(.borderless)
                    }
                    picker("背景", key: "background", options: [("theme", "跟随灵剪"), ("solid", "纯色"), ("gradient", "渐变"), ("image", "图片")], fallback: "theme")
                    if ["solid", "gradient"].contains(resolved["background"] ?? "") {
                        colorPicker("背景颜色", key: "color", fallback: "#34445a")
                        if resolved["background"] == "gradient" { colorPicker("渐变结束颜色", key: "secondaryColor", fallback: "#677d92") }
                    }
                    if resolved["background"] == "image" { Button("选择背景图片…") { chooseImage(icon: false) }.buttonStyle(.borderless) }
                    if resolved["background"] != nil && resolved["background"] != "theme" {
                        HStack {
                            Text("背景不透明度")
                            Slider(value: Binding(get: { Double(resolved["backgroundOpacity"] ?? "1") ?? 1 }, set: { overrides["backgroundOpacity"] = String(format: "%.2f", $0) }), in: 0...1)
                        }.font(.system(size: 11))
                    }
                    picker("文字颜色", key: "foreground", options: [("automatic", "自动"), ("light", "浅色文字"), ("dark", "深色文字")], fallback: "automatic")
                    picker("字体", key: "font", options: [("system", "系统"), ("rounded", "圆角"), ("serif", "衬线"), ("monospaced", "等宽")], fallback: "system")
                    picker("文字大小", key: "textSize", options: [("small", "小"), ("medium", "标准"), ("large", "大")], fallback: "medium")
                    picker("字重", key: "weight", options: [("regular", "常规"), ("medium", "中等"), ("semibold", "半粗"), ("bold", "粗体")], fallback: "medium")
                    picker("动效", key: "animation", options: [("none", "无"), ("numeric", "数字变化"), ("pulse", "变化时轻弹")], fallback: "none")
                    if let message = error ?? validation { Text(message).font(.system(size: 11)).foregroundStyle(.secondary) }
                }.font(.system(size: 12))
            }.scrollIndicators(.hidden).frame(maxHeight: .infinity)
            HStack {
                Button("恢复作者默认") { overrides = [:]; error = nil }
                Spacer()
                Button("保存外观") {
                    IslandWidgetPreferences.shared.configureAppearance(instance.id, appearance: overrides)
                    done()
                }.buttonStyle(IslandControlStyle(role: .primary)).disabled(validation != nil)
            }.font(.system(size: 11)).buttonStyle(.borderless)
        }
    }
    private func chooseImage(icon: Bool) {
        Task { @MainActor in
            do {
                if let value = try await WorkshopImage.importImage(icon: icon) {
                    overrides[icon ? "iconImage" : "backgroundImage"] = value
                    if icon { overrides["iconSource"] = "image" }
                    if !icon { overrides["background"] = "image" }
                    error = nil
                }
            } catch { self.error = error.localizedDescription }
        }
    }
    private func colorPicker(_ title: String, key: String, fallback: String) -> some View {
        ColorPicker(title, selection: Binding(get: {
            let number = UInt64((resolved[key] ?? fallback).dropFirst(), radix: 16) ?? 0
            return Color(.sRGB, red: Double((number >> 16) & 255) / 255, green: Double((number >> 8) & 255) / 255, blue: Double(number & 255) / 255)
        }, set: { value in
            if let color = NSColor(value).usingColorSpace(.sRGB) {
                overrides[key] = String(format: "#%02X%02X%02X", Int(color.redComponent * 255), Int(color.greenComponent * 255), Int(color.blueComponent * 255))
            }
        }), supportsOpacity: false).font(.system(size: 11))
    }
}

/// A document-style editor keeps image-picker sheets from dismissing a transient island popover.
@MainActor final class WorkshopAppearanceWindow: NSWindowController, NSWindowDelegate {
    private static var editors: [UUID: WorkshopAppearanceWindow] = [:]
    private var instanceID: UUID?
    static func show(instance: WidgetInstance, manifest: WorkshopManifest, snapshot: WorkshopSnapshot?) {
        if let existing = editors[instance.id] { existing.showWindow(nil); existing.window?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); return }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 590),
                              styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        let controller = WorkshopAppearanceWindow(window: window)
        controller.instanceID = instance.id
        window.title = manifest.name + " · 外观"
        window.isReleasedWhenClosed = false
        window.delegate = controller
        let editor = WorkshopAppearanceEditor(instance: instance, manifest: manifest, snapshot: snapshot) { [weak controller] in controller?.close() }
            .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color.clear).environment(\.colorScheme, IslandWidgetPreferences.shared.skin.scheme)
        let surface = NSView()
        surface.wantsLayer = true
        surface.layer?.backgroundColor = NSColor(IslandWidgetPreferences.shared.skin.workspace).cgColor
        let hosting = NSHostingView(rootView: editor)
        hosting.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(hosting)
        NSLayoutConstraint.activate([hosting.leadingAnchor.constraint(equalTo: surface.leadingAnchor), hosting.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
                                     hosting.topAnchor.constraint(equalTo: surface.topAnchor), hosting.bottomAnchor.constraint(equalTo: surface.bottomAnchor)])
        window.contentView = surface
        editors[instance.id] = controller
        window.center()
        controller.showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    func windowWillClose(_ notification: Notification) {
        if let instanceID { Self.editors[instanceID] = nil }
    }
}
