import Foundation

/// Host-owned scheduling data. Packages can publish a state, never a priority or a lock.
struct IslandActivityItem: Identifiable, Equatable {
    enum Kind: Int { case timer, agent, ai, music, download, charging, summary }
    enum State: String { case running, paused, waiting, completed, failed, active }
    enum Attention: Int, Codable { case needsInput, failed, completed, information }
    let id: String
    let runID: String
    let kind: Kind
    let title: String
    let subtitle: String
    let state: State
    var deadline: Date? = nil
    var attention: Attention? = nil
    var attentionKey: String? = nil
    var summaryVisible = true
    var sourceInstanceID: String? = nil
    /// Host-converted monotonic validity boundary, separate from a business clock.
    var validUntil: TimeInterval? = nil

    func isValid(at now: TimeInterval) -> Bool {
        kind != .summary || (validUntil.map { $0.isFinite && $0 > now } ?? true)
    }
}

/// Pure content policy shared by the actual compact renderer and offline checks.
/// A summary never borrows a timer, a progress affordance or a running status dot.
struct IslandWidgetActivityPresentation: Equatable {
    let title: String
    let value: String
    let icon: String
    let isSummary: Bool
    let isInformation: Bool
    let usesClock: Bool
    let showsStatusIndicator: Bool

    init(template: String, state: String, title: String, value: String?, icon: String?,
         attentionReason: String? = nil, attentionTitle: String? = nil,
         attentionValue: String? = nil, attentionIcon: String? = nil, isNotice: Bool) {
        isSummary = template == "summary"
        isInformation = isSummary && isNotice && attentionReason == "information"
        self.title = isInformation ? attentionTitle ?? title
            : isNotice && attentionReason == "completed" ? title + "完成"
            : state == "paused" ? "已暂停" : title
        self.value = (isInformation ? attentionValue : nil) ?? value ?? (state == "running" && !isSummary ? "计时中" : title)
        self.icon = (isInformation ? attentionIcon : nil) ?? icon ?? (isSummary ? "info.circle" : "timer")
        usesClock = template == "timer" && (state == "running" || state == "paused")
        showsStatusIndicator = !isSummary
    }
}

struct IslandActivityMemory: Codable, Equatable {
    var selectedID: String?
    var hiddenRuns: [String: String] = [:]
    var seen: [String: [String]] = [:]
    var mutedInstances: Set<String> = []
}

/// Event-driven arbiter: one bounded queue entry per source and one host wakeup.
/// Times are monotonic seconds, so changing the system clock cannot extend a notice.
struct IslandActivityArbiter {
    struct Notice: Equatable {
        let id: String
        let runID: String
        let key: String
        let reason: IslandActivityItem.Attention
        let created: TimeInterval
        let order: UInt64
        var remaining: TimeInterval = 6
    }
    private(set) var memory: IslandActivityMemory
    private(set) var items: [IslandActivityItem] = []
    private(set) var active: Notice?
    private(set) var queue: [Notice] = []
    private(set) var unread: Set<String> = []
    private(set) var automaticID: String?
    private(set) var protected = false
    private(set) var hovered = false
    private(set) var informationVisible = true
    private(set) var restUntil: TimeInterval = 0
    private var lockedID: String?
    private var streak: TimeInterval = 0
    private var lastTime: TimeInterval?
    private var order: UInt64 = 0
    private var lastNotice: [String: (at: TimeInterval, reason: IslandActivityItem.Attention)] = [:]
    private var rotationRemaining: TimeInterval = 6
    private var lastAgentID: String?

    init(memory: IslandActivityMemory = .init()) { self.memory = memory }

    var available: [IslandActivityItem] {
        items.filter {
            memory.hiddenRuns[$0.id] != $0.runID
                && !($0.sourceInstanceID.map(memory.mutedInstances.contains) ?? false)
                && $0.isValid(at: lastTime ?? 0)
        }
    }
    /// Results remain accessible in the list, but do not keep an idle island visible.
    /// Older timer packages reported a finished segment as waiting + completed attention.
    private var ongoingCandidates: [IslandActivityItem] {
        available.filter {
            $0.kind != .summary && ($0.state == .running || $0.state == .paused || ($0.state == .waiting && $0.attention != .completed))
        }.sorted {
            if $0.kind != $1.kind { return $0.kind.rawValue < $1.kind.rawValue }
            if $0.kind == .timer, $0.deadline != $1.deadline { return ($0.deadline ?? .distantFuture) < ($1.deadline ?? .distantFuture) }
            return $0.id < $1.id
        }
    }
    private var automaticCandidates: [IslandActivityItem] {
        let ongoing = ongoingCandidates
        if !ongoing.isEmpty { return ongoing }
        return available.filter { $0.kind == .summary && $0.state == .active && $0.summaryVisible }
            .sorted { $0.id < $1.id }
    }
    private var hasForegroundActivity: Bool {
        !ongoingCandidates.isEmpty || available.contains { $0.kind != .summary && $0.id == memory.selectedID }
    }
    private var rotationGroups: [[IslandActivityItem]] {
        var groups: [[IslandActivityItem]] = []
        for item in automaticCandidates {
            if item.kind == .agent, let index = groups.firstIndex(where: { $0.first?.kind == .agent }) {
                groups[index].append(item)
            } else { groups.append([item]) }
        }
        return groups
    }
    private var canRotate: Bool {
        !protected && !hovered && active == nil && !isUserSelected && automaticCandidates.count > 1
    }
    var main: IslandActivityItem? {
        if let selected = available.first(where: { $0.id == memory.selectedID }) { return selected }
        return automaticCandidates.first(where: { $0.id == automaticID }) ?? automaticCandidates.first
    }
    var displayed: IslandActivityItem? {
        if protected || hovered, let locked = available.first(where: { $0.id == lockedID }) { return locked }
        if let active, let item = available.first(where: { $0.id == active.id }) { return item }
        return main
    }
    var isUserSelected: Bool { main?.id == memory.selectedID && main != nil }

    mutating func receive(_ incoming: [IslandActivityItem], now: TimeInterval, visibleOwner: String? = nil,
                          informationVisible: Bool? = nil) {
        advance(to: now)
        if let informationVisible { self.informationVisible = informationVisible }
        let previous = items
        items = incoming
        if let selected = memory.selectedID, previous.contains(where: { $0.id == selected }) {
            let current = items.first { $0.id == selected }
            if current == nil || current.map({
                memory.hiddenRuns[$0.id] == $0.runID || ($0.sourceInstanceID.map(memory.mutedInstances.contains) ?? false)
            }) == true { memory.selectedID = nil }
        }
        let visible = Set(available.map(\.id))
        let valid = Set(items.map(\.id))
        unread.formIntersection(visible)
        let currentItems = available
        queue.removeAll { n in !currentItems.contains(where: { $0.id == n.id && $0.runID == n.runID && $0.attentionKey == n.key }) }
        if let n = active, !available.contains(where: { $0.id == n.id && $0.runID == n.runID && $0.attentionKey == n.key }) { active = nil }
        // Information is consumed even when hidden/muted and never waits behind real
        // work. Process ordinary notices first so simultaneous failures take priority.
        let reporting = available.filter { $0.attention != .information } + items.filter { $0.attention == .information }
        for item in reporting {
            guard let reason = item.attention, let key = item.attentionKey else { continue }
            if memory.seen[item.id, default: []].contains(key) { continue }
            memory.seen[item.id, default: []].append(key)
            memory.seen[item.id] = Array(memory.seen[item.id, default: []].suffix(8))
            if visibleOwner == item.id { continue }
            if reason == .information {
                guard visible.contains(item.id), self.informationVisible, !protected, !hovered,
                      !hasForegroundActivity, active == nil, queue.isEmpty, now >= restUntil else { continue }
                if let last = lastNotice[item.id], now - last.at < 30 { continue }
            } else { unread.insert(item.id) }
            order &+= 1
            queue.removeAll { $0.id == item.id }
            queue.append(Notice(id: item.id, runID: item.runID, key: key, reason: reason, created: now, order: order))
        }
        // Bounded metadata even after many short-lived Agent conversations.
        if memory.seen.count > 256 { memory.seen = memory.seen.filter { valid.contains($0.key) } }
        if memory.hiddenRuns.count > 256 { memory.hiddenRuns = memory.hiddenRuns.filter { valid.contains($0.key) } }
        lastNotice = lastNotice.filter { valid.contains($0.key) }
        reconcile(now)
    }

    mutating func setProtection(_ value: Bool, hover: Bool, now: TimeInterval, informationVisible: Bool? = nil) {
        // The mouse can arrive before an already-due wakeup is delivered.
        // Lock what was actually on screen, not the next scheduled source.
        let target = displayed?.id
        advance(to: now)
        if (value || hover) && !protected && !hovered { lockedID = target }
        protected = value
        hovered = hover
        if let informationVisible { self.informationVisible = informationVisible }
        if !value && !hover { lockedID = nil }
        reconcile(now)
    }

    mutating func select(_ id: String?, now: TimeInterval) {
        advance(to: now)
        guard id == nil || available.contains(where: { $0.id == id }) else { return }
        memory.selectedID = id
        lockedID = id
        if let item = automaticCandidates.first(where: { $0.id == id }) {
            automaticID = item.id
            if item.kind == .agent { lastAgentID = item.id }
        }
        rotationRemaining = 6
        if let id { acknowledge(id, now: now) }
        reconcile(now)
    }

    mutating func userStarted(_ id: String, now: TimeInterval) {
        advance(to: now)
        guard !isUserSelected, let item = available.first(where: { $0.id == id }), item.state == .running else { return }
        automaticID = id
        if item.kind == .agent { lastAgentID = id }
        rotationRemaining = 6
        reconcile(now)
    }

    mutating func acknowledge(_ id: String, now: TimeInterval) {
        advance(to: now)
        unread.remove(id)
        queue.removeAll { $0.id == id }
        if active?.id == id { active = nil }
        reconcile(now)
    }

    mutating func hide(_ id: String, now: TimeInterval) {
        advance(to: now)
        guard let item = items.first(where: { $0.id == id }) else { return }
        memory.hiddenRuns[id] = item.runID
        if memory.selectedID == id { memory.selectedID = nil }
        unread.remove(id); queue.removeAll { $0.id == id }
        if active?.id == id { active = nil }
        reconcile(now)
    }

    mutating func show(_ id: String, now: TimeInterval) {
        advance(to: now)
        memory.hiddenRuns[id] = nil
        reconcile(now)
    }

    mutating func mute(instance: String, value: Bool) {
        if value { memory.mutedInstances.insert(instance) } else { memory.mutedInstances.remove(instance) }
    }

    mutating func advance(to now: TimeInterval) {
        let elapsed = max(0, now - (lastTime ?? now))
        lastTime = now
        if var notice = active, !protected, !hovered {
            let spent = min(elapsed, notice.remaining)
            notice.remaining -= spent; streak += spent
            active = notice.remaining > 0.001 ? notice : nil
            if active == nil && streak >= 12 { restUntil = now + 6; streak = 0 }
        } else if canRotate {
            rotationRemaining -= elapsed
            if rotationRemaining <= 0.001 { rotate() }
        }
        reconcile(now)
    }

    func nextWake(after now: TimeInterval) -> TimeInterval? {
        var dates: [TimeInterval] = []
        dates += available.compactMap { $0.kind == .summary ? $0.validUntil : nil }
        if let active, !protected, !hovered { dates.append(now + active.remaining) }
        if canRotate { dates.append(now + rotationRemaining) }
        if !protected && !hovered && !queue.isEmpty {
            if restUntil > now { dates.append(restUntil) }
            for n in queue {
                dates.append(n.created + 30.001)
                if let last = lastNotice[n.id], n.reason.rawValue >= last.reason.rawValue, last.at + 30 > now { dates.append(last.at + 30) }
            }
        }
        return dates.filter { $0 > now }.min()
    }

    private mutating func reconcile(_ now: TimeInterval) {
        let current = available
        queue.removeAll { n in !current.contains(where: { $0.id == n.id && $0.runID == n.runID && $0.attentionKey == n.key }) }
        if let notice = active, !current.contains(where: { $0.id == notice.id && $0.runID == notice.runID && $0.attentionKey == notice.key }) {
            active = nil
        }
        if !automaticCandidates.contains(where: { $0.id == automaticID }) {
            automaticID = automaticCandidates.first?.id
            if automaticCandidates.first?.kind == .agent { lastAgentID = automaticID }
            rotationRemaining = 6
        }
        if !informationVisible || hasForegroundActivity || queue.contains(where: { $0.reason != .information }) {
            queue.removeAll { $0.reason == .information }
            if active?.reason == .information { active = nil }
        }
        queue.removeAll { now - $0.created > 30 }
        guard active == nil, !protected, !hovered, now >= restUntil else { return }
        queue.sort { $0.reason == $1.reason ? $0.order < $1.order : $0.reason.rawValue < $1.reason.rawValue }
        guard let index = queue.firstIndex(where: { n in
            guard let last = lastNotice[n.id] else { return true }
            return now - last.at >= 30 || n.reason.rawValue < last.reason.rawValue
        }) else { streak = 0; return }
        let notice = queue.remove(at: index)
        active = notice
        lastNotice[notice.id] = (now, notice.reason)
    }

    private mutating func rotate() {
        let groups = rotationGroups
        guard !groups.isEmpty else { return }
        let index = groups.firstIndex(where: { $0.contains(where: { $0.id == automaticID }) }) ?? 0
        let group = groups[(index + 1) % groups.count]
        let next: IslandActivityItem
        if group[0].kind == .agent {
            let previous = group.firstIndex(where: { $0.id == lastAgentID })
            next = group[previous.map { ($0 + 1) % group.count } ?? 0]
            lastAgentID = next.id
        } else { next = group[0] }
        automaticID = next.id
        rotationRemaining = 6
    }
}
