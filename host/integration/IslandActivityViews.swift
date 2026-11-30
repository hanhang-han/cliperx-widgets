import SwiftUI

/// Root anchors reuse the SDK panel, focus, Escape and dismissal animations.
struct IslandActivityPopoverHost: ViewModifier {
    @ObservedObject private var activities = IslandActivityController.shared
    @ObservedObject private var surface = WorkshopSurfacePresentation.shared

    func body(content: Content) -> some View {
        content
            .islandPopover(isPresented: $activities.showsActivities, forwardsEscapeToIsland: false, highlightsAnchor: false, consumesAnchorClick: { point, _ in point.x <= 20 }) {
                IslandActivityList()
            }
            .islandPopover(isPresented: Binding(get: { surface.instance != nil }, set: { if !$0 { surface.dismiss() } }),
                           forwardsEscapeToIsland: false, highlightsAnchor: false, dismissOnAnchorClick: false, consumesAnchorClick: { point, size in
                let hasInline = surface.instance.flatMap { activities.widget($0.id) }?.activity.actions?.isEmpty == false
                return point.x > 20 && point.x < size.width - (hasInline ? 34 : 0)
            }) {
                if let instance = surface.instance {
                    WorkshopSurfacePopover(instance: instance, isPrepared: surface.prepared).id(instance.id)
                }
            }
    }
}

struct IslandActivityList: View {
    @ObservedObject private var activities = IslandActivityController.shared
    @FocusState private var focused: String?

    var body: some View {
        VStack(spacing: 0) {
            IslandPopoverHeader(title: "全部活动")
            if activities.items.isEmpty && activities.hiddenItems.isEmpty {
                Text("当前没有进行中的活动").font(.system(size: 11)).foregroundStyle(.secondary).padding(24)
            } else {
                ScrollView {
                    VStack(spacing: 3) {
                        ForEach(activities.items) { item in
                            Button { activities.open(item.id) } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: symbol(item.kind)).font(.system(size: 15, weight: .regular)).frame(width: 25)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                                        Text(item.subtitle).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                    if activities.selectedID == item.id { Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(.secondary) }
                                    Circle().fill(item.state == .failed ? Color.orange : item.state == .waiting ? Color.yellow : Color.primary.opacity(activities.pendingIDs.contains(item.id) ? 0.85 : 0.25))
                                        .frame(width: 4, height: 4)
                                }.padding(.horizontal, 9).padding(.vertical, 9).contentShape(Rectangle())
                            }
                            .buttonStyle(IslandControlStyle(selected: activities.selectedID == item.id))
                            .focused($focused, equals: item.id)
                            .help(item.title + " · " + item.subtitle)
                            .accessibilityLabel(item.title + "，" + item.subtitle + "，打开活动")
                            .contextMenu {
                                Button(activities.selectedID == item.id ? "取消固定" : "固定在刘海") {
                                    activities.select(activities.selectedID == item.id ? nil : item.id)
                                }
                                Button("本次不展示") { activities.hide(item.id) }
                            }
                        }
                        if !activities.hiddenItems.isEmpty {
                            Text("本次已隐藏").font(.system(size: 9)).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8).padding(.horizontal, 9)
                            ForEach(activities.hiddenItems) { item in
                                Button { activities.show(item.id) } label: {
                                    HStack {
                                        Text(item.title).lineLimit(1)
                                        Spacer(minLength: 4)
                                        Text("恢复显示").foregroundStyle(.secondary)
                                    }.font(.system(size: 10)).padding(9)
                                }.buttonStyle(IslandControlStyle(role: .text))
                                    .accessibilityLabel("恢复显示" + item.title)
                            }
                        }
                    }.padding(.horizontal, 3)
                }.frame(height: min(212, CGFloat(activities.items.count + activities.hiddenItems.count) * 52 + (activities.hiddenItems.isEmpty ? 0 : 20)))
            }
            Divider().padding(.vertical, 8)
            HStack {
                Text("点击打开，右键固定在刘海").font(.system(size: 9)).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Button("恢复轮转") { activities.select(nil); activities.showsActivities = false }
                    .buttonStyle(IslandControlStyle(role: .text))
            }
        }
        .islandPopoverSurface(width: 320)
        .onAppear { focused = activities.items.first?.id }
        .onMoveCommand { direction in
            let ids = activities.items.map(\.id)
            guard !ids.isEmpty, direction == .up || direction == .down else { return }
            let index = ids.firstIndex(of: focused ?? "") ?? 0
            focused = ids[(index + (direction == .down ? 1 : ids.count - 1)) % ids.count]
        }
        .onKeyPress(.return) {
            guard let focused else { return .ignored }
            activities.open(focused); return .handled
        }
        .accessibilityIdentifier("island-activity-list")
    }

    private func symbol(_ kind: IslandActivityItem.Kind) -> String {
        switch kind {
        case .timer: "timer"
        case .agent: "terminal"
        case .ai: "sparkles"
        case .music: "music.note"
        case .download: "arrow.down.circle"
        case .charging: "battery.100percent.bolt"
        case .summary: "text.rectangle"
        }
    }
}

struct IslandWidgetActivityView: View {
    let widget: IslandWidgetActivity
    let centerWidth: CGFloat
    let isPresented: Bool
    @ObservedObject private var activities = IslandActivityController.shared
    private var activity: WorkshopIslandActivity { widget.activity }
    private var presentation: IslandWidgetActivityPresentation {
        widget.presentation(isNotice: activities.isNotice && activities.currentID == "widget:" + widget.instanceID.uuidString)
    }

    var body: some View {
        GeometryReader { geometry in
            let wing = max(0, (geometry.size.width - centerWidth) / 2)
            HStack(spacing: 0) {
                Button { activities.open("widget:" + widget.instanceID.uuidString) } label: {
                    HStack(spacing: 5) {
                        activityIcon.frame(width: 15, height: 16)
                        Text(presentation.title).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).padding(.leading, 20).padding(.trailing, 4).frame(width: wing)
                Color.clear.frame(width: centerWidth).allowsHitTesting(false)
                HStack(spacing: 4) {
                    Button { activities.open("widget:" + widget.instanceID.uuidString) } label: {
                        reading.frame(maxWidth: .infinity, alignment: .trailing).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if let action = activity.actions?.first {
                        Button { activities.perform(widget, action: action) } label: {
                            Image(systemName: action.symbol).font(.system(size: 10)).frame(width: 21, height: 27).contentShape(Rectangle())
                        }.buttonStyle(.plain).help(action.label).accessibilityLabel(action.label)
                    }
                    if presentation.showsStatusIndicator {
                        Circle().fill(.primary.opacity(activity.state == "running" ? 0.7 : 0.3)).frame(width: 4, height: 4)
                    }
                }.padding(.horizontal, 7).frame(width: wing)
            }.font(.system(size: 10.5, weight: .medium)).foregroundStyle(.primary)
        }
        .help(widget.name + " · " + presentation.title + (presentation.isSummary ? " · 点击查看" : " · 点击打开快捷控制"))
        .accessibilityIdentifier("island-widget-activity")
    }

    @ViewBuilder private var activityIcon: some View {
        let icon = presentation.icon
        if icon.hasPrefix("asset:"),
           let data = WidgetWorkshopStore.shared.package(WidgetPluginRegistry.shared.instance(id: widget.instanceID)?.kind.pluginID ?? "")?.assets?[String(icon.dropFirst(6))] {
            WorkshopResourceImage(reference: icon, instance: widget.instanceID, library: WidgetWorkshopStore.shared.images, thumbnail: true, label: "活动图标", embedded: data)
        } else { Image(systemName: presentation.icon) }
    }

    @ViewBuilder private var reading: some View {
        if presentation.usesClock, activity.state == "running", let deadline = widget.deadline, isPresented {
            TimelineView(.periodic(from: .now, by: 1)) { tick in
                Text(clock(max(0, deadline.timeIntervalSince(tick.date)))).monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .transaction { $0.animation = nil }
            }
        } else if presentation.usesClock, activity.state == "paused", let remaining = activity.clock?.remainingSeconds {
            Text(clock(remaining)).monospacedDigit()
        } else {
            Text(presentation.value).lineLimit(presentation.isInformation ? 2 : 1)
                .font(.system(size: presentation.isInformation ? 9 : 10.5, weight: .medium))
        }
    }

    private func clock(_ remaining: TimeInterval) -> String {
        let seconds = max(0, Int(ceil(remaining)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
