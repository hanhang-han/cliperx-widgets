import AppKit
import Foundation
import UserNotifications

/// Sleeps until a declared deadline. Hidden widgets retain their timer without polling JS.
@MainActor final class WorkshopDeadlineScheduler {
    private struct Job { let deadline: WorkshopDeadline; let task: Task<Void, Never> }
    private var jobs: [UUID: Job] = [:]
    private var firing: [UUID: WorkshopDeadline] = [:]

    func cancel(_ instance: UUID) { jobs.removeValue(forKey: instance)?.task.cancel() }

    func reconcile(_ instance: UUID, deadline: WorkshopDeadline?, deliver: @escaping @MainActor (WorkshopDeadline) async -> Bool) {
        guard jobs[instance]?.deadline != deadline else { return }
        cancel(instance)
        guard let deadline, firing[instance] != deadline, let date = WorkshopDate.parse(deadline.at) else { return }
        let task = Task { @MainActor [weak self] in
            // Recheck distant dates periodically without a hot loop or overflowing nanoseconds.
            while date > .now {
                do { try await Task.sleep(for: .seconds(min(86_400, max(0, date.timeIntervalSinceNow)))) }
                catch { return }
            }
            guard let self, self.jobs[instance]?.deadline == deadline, !Task.isCancelled else { return }
            self.jobs[instance] = nil
            self.firing[instance] = deadline
            defer { if self.firing[instance] == deadline { self.firing[instance] = nil } }
            for attempt in 0..<3 {
                if await deliver(deadline) { return }
                if attempt < 2 { do { try await Task.sleep(for: .seconds(Double(attempt + 1) * 2)) } catch { return } }
            }
        }
        jobs[instance] = Job(deadline: deadline, task: task)
    }
}

@MainActor final class WorkshopNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = WorkshopNotifications()
    private let center = UNUserNotificationCenter.current()
    var onApplicationOpen: ((UUID) -> Void)?
    override init() {
        super.init()
        if center.delegate == nil { center.delegate = self }
    }
    func context() async -> [String: Any] {
        let settings = await center.notificationSettings()
        let status: String
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: status = "authorized"
        case .denied: status = "denied"
        default: status = "notDetermined"
        }
        return ["authorization": status]
    }
    func authorize() async {
        let status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
        else if status == .denied, let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") { NSWorkspace.shared.open(url) }
    }
    func post(_ request: WorkshopNotificationRequest, instance: UUID) async {
        guard (await context())["authorization"] as? String == "authorized" else { return }
        let content = UNMutableNotificationContent()
        content.title = request.title
        content.body = request.body
        content.sound = .default
        // Stable identity and commit-before-effect prevent repeated refreshes from duplicating a reminder.
        let notification = UNNotificationRequest(identifier: "widget.\(instance.uuidString).\(request.id)", content: content, trigger: nil)
        try? await center.add(notification)
    }
    func postApplication(_ request: WorkshopNotificationRequest, instance: UUID, token: UUID,
                         isCurrent: @escaping @MainActor () -> Bool) async throws {
        guard (await context())["authorization"] as? String == "authorized" else { throw WorkshopPlatformError.unavailable("系统通知未获允许。") }
        try Task.checkCancellation(); guard isCurrent() else { throw CancellationError() }
        let content = UNMutableNotificationContent()
        content.title = request.title; content.body = request.body; content.sound = .default
        content.userInfo = ["cliperx.application.notice": token.uuidString.lowercased()]
        try await center.add(UNNotificationRequest(identifier: "application.\(instance.uuidString).\(token.uuidString)", content: content, trigger: nil))
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let raw = response.notification.request.content.userInfo["cliperx.application.notice"] as? String,
              let token = UUID(uuidString: raw) else { return }
        await MainActor.run { self.onApplicationOpen?(token) }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
