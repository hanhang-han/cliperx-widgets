import AppKit
import SwiftUI

/// Application content remains inside the existing task surface and shares its
/// close/collapse controls. The host, rather than a document, owns execution.
struct WorkshopApplicationPane: View {
    let instance: WidgetInstance
    let visible: Bool
    var close: (() -> Void)? = nil
    @ObservedObject private var store = WidgetWorkshopStore.shared
    @ObservedObject private var platform = WidgetWorkshopStore.shared.platform

    var body: some View {
        Group {
            if platform.applicationEnabled(for: instance) {
                WorkshopApplicationContent(session: store.applicationSession(for: instance), visible: visible, close: close)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "app.badge.checkmark").font(.system(size: 24)).foregroundStyle(.secondary)
                    Text("此应用需要你启用当前实例的能力").font(.callout)
                    Text("请在组件设置中查看声明的能力和网络域名，再启用。代码更新后需要重新确认。")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("打开组件设置") { store.configurationRequest = instance.id }
                }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

private struct WorkshopApplicationContent: View {
    @ObservedObject var session: WorkshopApplicationSession
    let visible: Bool
    var close: (() -> Void)?
    @State private var owner = UUID()
    var body: some View {
        VStack(spacing: 0) {
            if session.isWeb {
                WorkshopWebApplicationView(files: session.files, entry: session.entry, identity: session.identity,
                    isActive: visible && session.wantsRenderer(owner), channel: session.channel, reloadToken: session.reloadToken,
                    handler: { method, params in
                        guard session.isOwnerActive(owner) else { throw CancellationError() }
                        return try await session.dispatch(method, params: params)
                    }, onLifecycle: { session.lifecycle($0, owner: owner) },
                    onError: { if session.activeOwner == owner { session.rendererFailed($0) } })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let error = session.error {
                HStack(alignment: .top) {
                    Text(error).textSelection(.enabled)
                    Spacer(minLength: 0)
                    Button("重新加载") { session.reload() }
                }.font(.caption).foregroundStyle(.secondary).padding(10)
            }
        }
        .overlay(alignment: .topTrailing) {
            WorkshopApplicationControls(session: session, visible: visible, owner: owner, close: close)
                .padding(8)
        }
    }
}

struct WorkshopApplicationControls: View {
    @ObservedObject var session: WorkshopApplicationSession
    let visible: Bool
    var owner: UUID? = nil
    var close: (() -> Void)? = nil
    @State private var localOwner = UUID()
    @State private var usage: String?
    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 6) {
                if session.navigationDepth > 1 {
                    Button { session.back() } label: { Image(systemName: "chevron.left") }
                        .help("返回应用上一页").accessibilityLabel("返回应用上一页")
                }
                if session.suspended {
                    Button("恢复") { session.setSuspended(false) }
                }
                Menu {
                    if session.navigationDepth > 1 { Button("返回上一页") { session.back() } }
                    Button(session.suspended ? "恢复运行" : "暂停运行") { session.setSuspended(!session.suspended) }
                    Button("重新加载") { session.reload() }
                    Divider()
                    Button("查看运行诊断…") { Task {
                        do {
                            let value = try await session.hostUsage()
                            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                            usage = String(decoding: try encoder.encode(value), as: UTF8.self)
                        } catch { session.error = error.localizedDescription }
                    } }
                    Text("当前路径：" + session.route)
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .help("组件运行工具").accessibilityLabel("组件运行工具")
                    .popover(isPresented: Binding(get: { usage != nil }, set: { if !$0 { usage = nil } })) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("运行诊断").font(.headline)
                            ScrollView { Text(usage ?? "").font(.caption.monospaced()).textSelection(.enabled) }
                        }.padding().frame(width: 340, height: 300)
                    }
                if let close {
                    Button(action: close) { Image(systemName: "xmark") }
                        .help("关闭组件").accessibilityLabel("关闭组件")
                }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 8).frame(minHeight: 28)
            .background(.background.opacity(0.85), in: Capsule())
            if !session.isWeb, let error = session.error {
                Text(error).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }.buttonStyle(.plain)
            .background {
                if !session.isWeb {
                    WorkshopApplicationVisibilityObserver { shown in
                        guard visible else { return }
                        session.lifecycle(shown ? "shown" : "hidden", owner: owner ?? localOwner)
                    }.frame(width: 0, height: 0)
                }
            }
            .onChange(of: visible, initial: true) { _, value in session.setVisible(value, owner: owner ?? localOwner) }
            .onChange(of: ObjectIdentifier(session)) { _, _ in session.setVisible(visible, owner: owner ?? localOwner) }
            .onDisappear { session.setVisible(false, owner: owner ?? localOwner) }
    }
}

/// Reuses the same AppKit window visibility observer as the web container;
/// native application timers must also stop when the hosting window disappears.
private struct WorkshopApplicationVisibilityObserver: NSViewRepresentable {
    let changed: @MainActor (Bool) -> Void
    func makeNSView(context: Context) -> WorkshopWebApplicationView.HostView {
        let view = WorkshopWebApplicationView.HostView()
        view.visibilityChanged = { [weak view] in if let view { changed(view.isContentVisible) } }
        return view
    }
    func updateNSView(_ view: WorkshopWebApplicationView.HostView, context: Context) {
        view.visibilityChanged = { [weak view] in if let view { changed(view.isContentVisible) } }
        // Window notifications cancel synchronously. The initial SwiftUI
        // update reports on the next actor turn to avoid publishing in render.
        Task { @MainActor [weak view] in if let view { changed(view.isContentVisible) } }
    }
    static func dismantleNSView(_ view: WorkshopWebApplicationView.HostView, coordinator: ()) { view.visibilityChanged = nil }
}
