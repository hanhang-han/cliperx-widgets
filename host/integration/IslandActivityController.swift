import AppKit
import Combine
import SwiftUI

struct IslandWidgetActivity: Equatable {
    let instanceID: UUID
    let name: String
    let activity: WorkshopIslandActivity
    let deadline: Date?

    func presentation(isNotice: Bool) -> IslandWidgetActivityPresentation {
        .init(template: activity.template, state: activity.state, title: activity.title,
              value: activity.value, icon: activity.icon, attentionReason: activity.attention?.reason,
              attentionTitle: activity.attention?.title, attentionValue: activity.attention?.value,
              attentionIcon: activity.attention?.icon, isNotice: isNotice)
    }
}

/// One SDK presentation route at the island root, independent of card visibility.
@MainActor final class WorkshopSurfacePresentation: ObservableObject {
    static let shared = WorkshopSurfacePresentation()
    @Published private(set) var instance: WidgetInstance?
    @Published private(set) var prepared = false
    private var request = UUID()
    var token: UUID { request }

    func open(_ instance: WidgetInstance, event: String? = nil) {
        if self.instance?.id == instance.id, prepared { dismiss(); return }
        IslandAIWorkspace.shared.dismissPresentedPopover()
        let token = UUID(); request = token
        self.instance = instance; prepared = false
        IslandActivityController.shared.refreshProtection()
        Task { [weak self] in
            let accepted = await WidgetWorkshopStore.shared.prepareSurface(instance: instance, container: "popover", event: event, requestToken: token)
            guard let self, request == token, self.instance?.id == instance.id else { return }
            prepared = accepted
        }
    }

    /// Notification routes reveal an existing instance instead of toggling it shut.
    func ensureOpen(_ instance: WidgetInstance, event: String? = nil) {
        if self.instance?.id == instance.id, prepared { return }
        open(instance, event: event)
    }

    func route(_ instance: WidgetInstance, container: String) {
        request = UUID()
        self.instance = container == "popover" ? instance : nil
        prepared = container == "popover"
        IslandActivityController.shared.refreshProtection()
    }

    func dismiss() {
        request = UUID()
        instance = nil; prepared = false
        ClipboardMonitor.shared.reconcileActivityVisibility()
        IslandActivityController.shared.refreshProtection()
    }
}

@MainActor final class IslandActivityController: ObservableObject {
    static let shared = IslandActivityController()
    @Published private(set) var hiddenItems: [IslandActivityItem] = []
    @Published private(set) var items: [IslandActivityItem] = []
    @Published private(set) var transitionID = ""
    @Published private(set) var currentID: String?
    @Published private(set) var selectedID: String?
    @Published private(set) var pendingIDs: Set<String> = []
    @Published private(set) var isNotice = false
    @Published var showsActivities = false { didSet { refreshProtection(); ClipboardMonitor.shared.reconcileActivityVisibility() } }
    private var arbiter: IslandActivityArbiter
    private var persisted: IslandActivityMemory
    private var native: [IslandCompactActivity] = []
    private var widgets: [IslandWidgetActivity] = []
    private var payloads: [String: IslandCompactActivity] = [:]
    private var pendingIntent: (id: String, until: TimeInterval)?
    private var hovered = false
    private var frozenPayload: (id: String, value: IslandCompactActivity)?
    private var pointerDown = false
    private var trackingMenu = false
    private var wakeup: Task<Void, Never>?
    private var wakeDate: TimeInterval?
    private var clockObservers = Set<AnyCancellable>()
    private static let storageKey = "ClipNote.islandActivities.v1"
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private init() {
        let memory = UserDefaults.standard.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode(IslandActivityMemory.self, from: $0) } ?? .init()
        arbiter = IslandActivityArbiter(memory: memory); persisted = memory
        NotificationCenter.default.publisher(for: .NSSystemClockDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.rebuild() }
            .store(in: &clockObservers)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.rebuild() }
            .store(in: &clockObservers)
    }

    func refreshNativeMetadata() { rebuild() }
    func updateNative(_ activities: [IslandCompactActivity]) { native = activities; rebuild() }
    func updateWidgets(_ activities: [IslandWidgetActivity]) {
        widgets = activities
        if let instance = WorkshopSurfacePresentation.shared.instance,
           !WidgetPluginRegistry.shared.isAvailable(instance) { WorkshopSurfacePresentation.shared.dismiss() }
        rebuild()
    }

    func item(_ id: String?) -> IslandActivityItem? { items.first { $0.id == id } }
    func widget(_ id: UUID) -> IslandWidgetActivity? { widgets.first { $0.instanceID == id } }
    func isMuted(_ id: UUID) -> Bool { arbiter.memory.mutedInstances.contains(id.uuidString) }
    func mute(_ id: UUID, _ value: Bool) { arbiter.mute(instance: id.uuidString, value: value); if !value { arbiter.show("widget:" + id.uuidString, now: now) }; rebuild() }

    private var visibleOwner: String? {
        if let instance = WorkshopSurfacePresentation.shared.instance { return "widget:" + instance.id.uuidString }
        if let thread = AgentService.shared.presentation.quickRoute.threadID { return "agent:" + thread }
        if ClipboardMonitor.shared.isExpanded {
            if let id = WorkshopToolWorkspace.shared.activeID { return "widget:" + id.uuidString }
            if AgentService.shared.isOpen, let id = AgentService.shared.activeID { return "agent:" + id }
        }
        return nil
    }

    func refreshProtection() {
        let monitor = ClipboardMonitor.shared
        let protected = pointerDown || trackingMenu || showsActivities || monitor.isExpanded || monitor.islandState == .transient
            || monitor.isReceivingCopy || monitor.isFileDropArmed || IslandAIWorkspace.shared.hasPresentedPopover
            || WorkshopSurfacePresentation.shared.instance != nil || AgentService.shared.presentation.quickRoute.isOpen
        let informationVisible = monitor.islandState != .hidden
        guard arbiter.protected != protected || arbiter.hovered != hovered || arbiter.informationVisible != informationVisible else { return }
        arbiter.setProtection(protected, hover: hovered, now: now, informationVisible: informationVisible)
        publish()
    }

    func hover(_ value: Bool) { hovered = value; refreshProtection() }
    func pointer(_ value: Bool) {
        guard pointerDown != value else { return }
        if value, let id = currentID, let payload = ClipboardMonitor.shared.compactActivity { frozenPayload = (id, payload) }
        pointerDown = value
        if !value { frozenPayload = nil }
        refreshProtection()
        publish()
    }
    func menu(_ value: Bool) { trackingMenu = value; refreshProtection() }
    func select(_ id: String?) { arbiter.select(id, now: now); publish() }
    func show(_ id: String) { arbiter.show(id, now: now); publish() }
    func hide(_ id: String) { arbiter.hide(id, now: now); publish() }
    func userStarted(_ id: String) {
        if items.contains(where: { $0.id == id && $0.state == .running }) { arbiter.userStarted(id, now: now); publish() }
        else { pendingIntent = (id, now + 10) }
    }

    func open(_ id: String) {
        guard let payload = payloads[id] else { return }
        arbiter.acknowledge(id, now: now)
        showsActivities = false
        publish()
        switch payload {
        case .widget(let widget):
            guard let instance = WidgetPluginRegistry.shared.instance(id: widget.instanceID) else { return }
            if widget.activity.open.container == "popover" { WorkshopSurfacePresentation.shared.open(instance, event: widget.activity.open.event) }
            else { Task { _ = await WidgetWorkshopStore.shared.prepareSurface(instance: instance, container: "workspace", event: widget.activity.open.event) } }
        case .agent(let status): AgentService.shared.openIslandConversation(status.id)
        case .ai(let activity): IslandAIWorkspace.shared.openCompactActivity(activity)
        case .music: IslandMusicProvider.shared.togglePopover(from: .compact)
        case .focus(let timer):
            if let instance = WidgetPluginRegistry.shared.instance(id: timer.instanceID),
               WidgetWorkshopStore.shared.manifest(instance.kind.pluginID)?.presentation?.popover == true { WorkshopSurfacePresentation.shared.open(instance) }
            else {
                IslandWorkspaceState.shared.show(.clipboard)
                IslandWidgetPreferences.shared.locate(timer.instanceID)
                ClipboardMonitor.shared.transition(to: .expanded)
            }
        case .download(.update): AppDelegate.shared?.openIslandSettings()
        case .download(.files): IslandSystemActivities.shared.openDownloads()
        case .charging:
            if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") { NSWorkspace.shared.open(url) }
        }
    }

    func perform(_ widget: IslandWidgetActivity, action: WorkshopIslandActivity.Action) {
        Task {
            guard let instance = WidgetPluginRegistry.shared.instance(id: widget.instanceID) else { return }
            await WidgetWorkshopStore.shared.performIslandAction(instance: instance, activity: widget.activity, action: action)
        }
    }

    private func rebuild() {
        var incoming: [IslandActivityItem] = []
        var next: [String: IslandCompactActivity] = [:]
        let referenceTime = now
        let referenceDate = Date()
        func add(_ item: IslandActivityItem, _ payload: IslandCompactActivity) { incoming.append(item); next[item.id] = payload }
        for payload in native {
            switch payload {
            case .agent(let a):
                let state: IslandActivityItem.State = a.phase.isWaiting ? .waiting : a.phase == .failed ? .failed : a.phase == .complete ? .completed : .running
                let reason: IslandActivityItem.Attention? = a.phase.isWaiting ? .needsInput : a.phase == .failed ? .failed : a.phase == .complete ? .completed : nil
                add(.init(id: "agent:" + a.id, runID: a.turnID ?? a.id, kind: .agent, title: a.title.isEmpty ? a.project : a.title,
                          subtitle: a.phase.title, state: state, attention: reason, attentionKey: reason == nil ? nil : a.eventKey), payload)
            case .ai(let a):
                let state: IslandActivityItem.State = a.phase == .running ? .running : a.phase == .failed ? .failed : .completed
                add(.init(id: "ai:" + a.id.uuidString, runID: String(a.startedAt.timeIntervalSince1970), kind: .ai, title: a.title,
                          subtitle: a.phase.title, state: state, attention: state == .running ? nil : state == .failed ? .failed : .completed,
                          attentionKey: state == .running ? nil : "\(a.startedAt.timeIntervalSince1970)-\(state.rawValue)"), payload)
            case .focus(let a):
                add(.init(id: "legacy:" + a.instanceID.uuidString, runID: String(a.deadline.timeIntervalSince1970), kind: .timer,
                          title: "专注计时", subtitle: a.isComplete ? "计时结束" : "专注中", state: a.isComplete ? .completed : .running, deadline: a.deadline,
                          attention: a.isComplete ? .completed : nil, attentionKey: a.isComplete ? "\(a.deadline.timeIntervalSince1970)-complete" : nil), payload)
            case .music:
                let music = IslandMusicProvider.shared
                add(.init(id: "music", runID: music.playbackRunID, kind: .music, title: music.track.title, subtitle: music.isPlaying ? "正在播放" : "已暂停", state: music.isPlaying ? .running : .paused), payload)
            case .download(let a):
                let text: String
                if case .update(let percent) = a { text = "灵剪更新 · \(percent)%" } else { text = "文件下载中" }
                add(.init(id: "download", runID: IslandSystemActivities.shared.downloadRunID, kind: .download, title: "下载", subtitle: text, state: .running), payload)
            case .charging(let a):
                add(.init(id: "charging", runID: IslandSystemActivities.shared.chargingRunID, kind: .charging, title: a.isCharging ? "正在充电" : "已接通电源", subtitle: "\(a.percentage)%", state: .running), payload)
            case .widget: break
            }
        }
        for widget in widgets {
            let a = widget.activity
            let attention: IslandActivityItem.Attention? = a.attention?.reason == "needsInput" ? .needsInput : a.attention?.reason == "failed" ? .failed : a.attention?.reason == "completed" ? .completed : a.attention?.reason == "information" ? .information : nil
            add(.init(id: "widget:" + widget.instanceID.uuidString, runID: a.runId, kind: a.template == "summary" ? .summary : a.template == "progress" ? .download : .timer, title: widget.name,
                      subtitle: a.state == "running" ? a.title + "中" : a.state == "paused" ? "已暂停" : a.value ?? a.title,
                      state: .init(rawValue: a.state) ?? .waiting, deadline: widget.deadline,
                      attention: attention, attentionKey: a.attention.map { a.runId + ":" + $0.key },
                      summaryVisible: a.summaryVisible ?? true, sourceInstanceID: widget.instanceID.uuidString,
                      validUntil: a.validUntil.flatMap(WorkshopDate.parse).map { referenceTime + $0.timeIntervalSince(referenceDate) }), .widget(widget))
        }
        payloads = next
        arbiter.receive(incoming, now: now, visibleOwner: visibleOwner,
                        informationVisible: ClipboardMonitor.shared.islandState != .hidden)
        if let intent = pendingIntent {
            if intent.until < now { pendingIntent = nil }
            else if incoming.contains(where: { $0.id == intent.id && $0.state == .running }) {
                arbiter.userStarted(intent.id, now: now); pendingIntent = nil
            }
        }
        refreshProtection()
        publish()
    }

    private func publish() {
        if persisted != arbiter.memory {
            objectWillChange.send()
            persisted = arbiter.memory
            if let data = try? JSONEncoder().encode(persisted) { UserDefaults.standard.set(data, forKey: Self.storageKey) }
        }
        if items != arbiter.available { items = arbiter.available }
        let hidden = arbiter.items.filter {
            arbiter.memory.hiddenRuns[$0.id] == $0.runID
                && !($0.sourceInstanceID.map(arbiter.memory.mutedInstances.contains) ?? false)
                && $0.isValid(at: now)
        }
        if hiddenItems != hidden { hiddenItems = hidden }
        let currentNotice = arbiter.active.map { $0.id == arbiter.displayed?.id } ?? false
        let transition = arbiter.displayed.map { "\($0.id):\($0.runID):\($0.state.rawValue):\(currentNotice)" } ?? ""
        if (!pointerDown || arbiter.displayed == nil), transitionID != transition { transitionID = transition }
        if currentID != arbiter.displayed?.id { currentID = arbiter.displayed?.id }
        if selectedID != arbiter.memory.selectedID { selectedID = arbiter.memory.selectedID }
        if pendingIDs != arbiter.unread { pendingIDs = arbiter.unread }
        if isNotice != currentNotice { isNotice = currentNotice }
        let displayedPayload: IslandCompactActivity?
        if pointerDown, let frozenPayload, arbiter.displayed?.id == frozenPayload.id, payloads[frozenPayload.id] != nil {
            displayedPayload = frozenPayload.value
        } else { displayedPayload = arbiter.displayed.flatMap { payloads[$0.id] } }
        ClipboardMonitor.shared.setCompactActivity(displayedPayload)
        let next = arbiter.nextWake(after: now)
        if let next, let wakeDate, abs(next - wakeDate) < 0.02 { return }
        wakeup?.cancel(); wakeup = nil; wakeDate = next
        guard let next else { return }
        wakeup = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0, next - ProcessInfo.processInfo.systemUptime))) } catch { return }
            guard let self else { return }
            wakeDate = nil
            refreshProtection()
            arbiter.advance(to: now)
            publish()
        }
    }
}
