import AppKit
import CoreAudio
import Darwin
import EventKit
import Foundation
import IOKit

/// API 13 host capability snapshots. Widgets never touch these APIs directly.
@MainActor
final class WorkshopCapabilityService {
    static let shared = WorkshopCapabilityService()

    private var metricsCache = WorkshopCapabilityFieldCache()
    private var smcCache: (date: Date, reading: WorkshopSMC.Reading)?
    private var processCache: (date: Date, values: [String: Any])?
    private var calendarCache = WorkshopCapabilityFieldCache()
    private var remindersCache: (date: Date, values: [String: Any])?
    private let eventStore = EKEventStore()

    /// Invoked only by the host's explicit authorization control. It never
    /// gathers calendar contents, clipboard data or other capability snapshots.
    func requestAuthorization(permissions: WorkshopPermissions) async {
        if !permissions.calendar.isEmpty {
            _ = await requestCalendarAccess(allowPrompt: true)
            calendarCache.clear()
        }
        if !permissions.reminders.isEmpty {
            _ = await requestRemindersAccess(allowPrompt: true)
            remindersCache = nil
        }
    }

    func context(permissions: WorkshopPermissions, allowAuthorizationPrompt: Bool = false) async -> [String: Any] {
        var result: [String: Any] = [:]
        var available: [String] = []

        if !permissions.metrics.isEmpty {
            let snapshot = metrics(fields: permissions.metrics)
            result["metrics"] = snapshot.values
            available.append(contentsOf: snapshot.available.map { "metrics.\($0)" })
        }
        if permissions.processSummary {
            result["processSummary"] = processSummary()
            available.append("processSummary")
        }
        if permissions.networkInfo {
            result["networkInfo"] = networkInfo()
            available.append("networkInfo")
        }
        if permissions.deviceInfo {
            result["deviceInfo"] = deviceInfo()
            available.append("deviceInfo")
        }
        if permissions.frontmostApp, let app = NSWorkspace.shared.frontmostApplication {
            result["frontmostApp"] = ["name": app.localizedName ?? "", "bundleID": app.bundleIdentifier ?? ""]
            available.append("frontmostApp")
        }
        if !permissions.clipboardRead.isEmpty {
            result["clipboard"] = ClipboardLibrary.shared.widgetSummary(
                includeLastItem: permissions.clipboardRead.contains("lastItem"))
            available.append(contentsOf: permissions.clipboardRead.map { "clipboard.\($0)" })
        }
        if !permissions.calendar.isEmpty {
            let calendar = await calendarContext(fields: permissions.calendar, allowAuthorizationPrompt: allowAuthorizationPrompt)
            result["calendar"] = calendar
            if calendar["authorized"] as? Bool == true {
                available.append(contentsOf: permissions.calendar.map { "calendar.\($0)" })
            }
        }
        if !permissions.reminders.isEmpty {
            let reminders = await remindersContext(allowAuthorizationPrompt: allowAuthorizationPrompt)
            result["reminders"] = reminders
            if reminders["authorized"] as? Bool == true { available.append("reminders.due") }
        }
        result["capabilities"] = Array(Set(available)).sorted()
        return result
    }

    // MARK: - Metrics

    private func metrics(fields: [String]) -> (values: [String: Any], available: [String]) {
        if let cached = metricsCache.values(fields: fields, lifetime: 2) {
            return (cached, cached["available"] as? [String] ?? [])
        }
        let requested = Set(fields)
        let stats = IslandMetricsProvider.shared.stats
        var values: [String: Any] = [:]
        var available: [String] = []
        var unavailable: [String] = []

        if requested.contains("cpu") { values["cpuPercent"] = stats.cpuUsage; available.append("cpu") }
        if requested.contains("memory") {
            values["memoryUsedBytes"] = stats.memoryBreakdown.usedBytes
            values["memoryTotalBytes"] = stats.memoryBreakdown.totalBytes
            available.append("memory")
        }
        if requested.contains("network") {
            values["downloadMBps"] = stats.networkDownload
            values["uploadMBps"] = stats.networkUpload
            available.append("network")
        }
        if requested.contains("disk") {
            values["diskReadMBps"] = stats.diskRead
            values["diskWriteMBps"] = stats.diskWrite
            available.append("disk")
        }
        if requested.contains("battery") {
            values["batteryPercent"] = stats.battery.percentage
            values["batteryCharging"] = stats.battery.isCharging
            available.append("battery")
        }
        if requested.contains("thermal") {
            values["thermalPressure"] = thermalPressure()
            available.append("thermal")
        }
        if requested.contains("load") {
            var load = [Double](repeating: 0, count: 3)
            if getloadavg(&load, 3) == 3 {
                values["loadAverage1"] = load[0]
                values["loadAverage5"] = load[1]
                values["loadAverage15"] = load[2]
                available.append("load")
            } else { unavailable.append("load") }
        }
        if requested.contains("batteryHealth") {
            let details = batteryDetails()
            if let health = details.health { values["batteryHealthPercent"] = health }
            if let cycles = details.cycles { values["batteryCycleCount"] = cycles }
            if details.health != nil || details.cycles != nil { available.append("batteryHealth") } else { unavailable.append("batteryHealth") }
        }
        if requested.contains("gpu") {
            if let usage = gpuUsage() { values["gpuUsagePercent"] = usage; available.append("gpu") } else { unavailable.append("gpu") }
        }
        let smcFields = ["temperature", "gpuTemperature", "fan", "power"].filter(requested.contains)
        if !smcFields.isEmpty {
            let reading: WorkshopSMC.Reading
            if let cached = smcCache, Date.now.timeIntervalSince(cached.date) < 5 {
                reading = cached.reading
            } else {
                reading = WorkshopSMC.read()
                smcCache = (.now, reading)
            }
            for field in smcFields {
                switch field {
                case "temperature":
                    if let value = reading.temperatureC { values["temperatureC"] = value; available.append(field) } else { unavailable.append(field) }
                case "gpuTemperature":
                    if let value = reading.gpuTemperatureC { values["gpuTemperatureC"] = value; available.append(field) } else { unavailable.append(field) }
                case "fan":
                    if let value = reading.fanRPM {
                        values["fanRPM"] = value
                        if let max = reading.fanMaxRPM { values["fanMaxRPM"] = max }
                        available.append(field)
                    } else { unavailable.append(field) }
                case "power":
                    if let value = reading.powerW { values["powerW"] = value; available.append(field) } else { unavailable.append(field) }
                default: break
                }
            }
        }
        values["available"] = available
        values["unavailable"] = unavailable
        metricsCache.store(values, fields: fields)
        return (values, available)
    }

    private func thermalPressure() -> String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "nominal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        @unknown default: return "unknown"
        }
    }

    private func batteryDetails() -> (health: Double?, cycles: Int?) {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return (nil, nil) }
        defer { IOObjectRelease(service) }
        func number(_ key: String) -> Int? {
            guard let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? NSNumber else { return nil }
            return value.intValue
        }
        let design = number("DesignCapacity")
        let maximum = number("AppleRawMaxCapacity") ?? number("MaxCapacity")
        let cycles = number("CycleCount")
        let health = design.flatMap { design in maximum.map { Double($0) / Double(design) * 100 } }
        return (health, cycles)
    }

    private func gpuUsage() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var best: Double?
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            defer { IOObjectRelease(entry) }
            if let statistics = IORegistryEntryCreateCFProperty(entry, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] {
                let values = ["Device Utilization %", "GPU Activity(%)", "Renderer Utilization %"]
                    .compactMap { statistics[$0] as? NSNumber }.map(\.doubleValue)
                if let value = values.max() { best = max(best ?? 0, value) }
            }
            entry = IOIteratorNext(iterator)
        }
        return best
    }

    // MARK: - Process summary

    private func processSummary() -> [String: Any] {
        if let cached = processCache, Date.now.timeIntervalSince(cached.date) < 2 { return cached.values }
        var rows: [[String: Any]] = []
        if let output = run("/bin/ps", ["-axo", "pid=,pcpu=,rss=,comm="], limit: 262144) {
            for line in output.split(separator: "\n") {
                let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
                guard parts.count >= 4, let pid = Int(parts[0]), let cpu = Double(parts[1]), let rss = Int(parts[2]) else { continue }
                let path = String(parts[3])
                rows.append(["pid": pid, "name": URL(fileURLWithPath: path).lastPathComponent,
                             "cpuPercent": cpu, "memoryBytes": UInt64(max(0, rss)) * 1024])
            }
        }
        let cpuTop = Array(rows.sorted { ($0["cpuPercent"] as? Double ?? 0) > ($1["cpuPercent"] as? Double ?? 0) }.prefix(6))
        let memoryTop = Array(rows.sorted { ($0["memoryBytes"] as? UInt64 ?? 0) > ($1["memoryBytes"] as? UInt64 ?? 0) }.prefix(6))
        let values: [String: Any] = ["cpu": cpuTop, "memory": memoryTop]
        processCache = (.now, values)
        return values
    }

    // MARK: - Network / devices / frontmost

    private func networkInfo() -> [String: Any] {
        var localIP = ""
        var vpnActive = false
        var interfaces: [[String: Any]] = []
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return ["localIP": "", "vpnActive": false, "interfaces": []] }
        defer { freeifaddrs(pointer) }
        var current: UnsafeMutablePointer<ifaddrs>? = first
        while let item = current {
            let interface = item.pointee
            let name = String(cString: interface.ifa_name)
            if let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    if !ip.isEmpty, ip != "127.0.0.1" {
                        if localIP.isEmpty { localIP = ip }
                        if interfaces.count < 8 { interfaces.append(["name": name, "address": ip]) }
                    }
                }
            }
            if name.hasPrefix("utun") || name.hasPrefix("ipsec") || name.hasPrefix("ppp") { vpnActive = true }
            current = interface.ifa_next
        }
        return ["localIP": localIP, "vpnActive": vpnActive, "interfaces": interfaces]
    }

    private func deviceInfo() -> [String: Any] {
        let screens = NSScreen.screens.map { screen -> [String: Any] in
            ["name": screen.localizedName, "width": screen.frame.width, "height": screen.frame.height,
             "scale": screen.backingScaleFactor]
        }
        return ["screens": screens, "audioOutputs": audioOutputs()]
    }

    private func audioOutputs() -> [[String: Any]] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var devices = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &devices) == noErr else { return [] }
        var defaultAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                        mScope: kAudioObjectPropertyScopeGlobal,
                                                        mElement: kAudioObjectPropertyElementMain)
        var defaultID = AudioDeviceID(0)
        var defaultSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        _ = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &defaultAddress, 0, nil, &defaultSize, &defaultID)
        var outputs: [[String: Any]] = []
        for device in devices {
            var streamsAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration,
                                                           mScope: kAudioDevicePropertyScopeOutput,
                                                           mElement: kAudioObjectPropertyElementMain)
            var streamsSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(device, &streamsAddress, 0, nil, &streamsSize) == noErr, streamsSize > 0 else { continue }
            var nameAddress = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                                         mScope: kAudioObjectPropertyScopeGlobal,
                                                         mElement: kAudioObjectPropertyElementMain)
            var name: CFString = "" as CFString
            var nameSize = UInt32(MemoryLayout<CFString>.size)
            _ = AudioObjectGetPropertyData(device, &nameAddress, 0, nil, &nameSize, &name)
            outputs.append(["name": name as String, "default": device == defaultID])
        }
        return Array(outputs.prefix(8))
    }

    // MARK: - Calendar / reminders

    private func calendarContext(fields: [String], allowAuthorizationPrompt: Bool) async -> [String: Any] {
        let authorized = await requestCalendarAccess(allowPrompt: allowAuthorizationPrompt)
        guard authorized else { calendarCache.clear(); return ["authorized": false, "error": "日历访问未授权"] }
        if let cached = calendarCache.values(fields: fields, lifetime: 20) { return cached }
        let now = Date()
        let start = Calendar.current.startOfDay(for: now)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? now
        let events = eventStore.events(matching: eventStore.predicateForEvents(withStart: start, end: end, calendars: nil))
            .sorted { $0.startDate < $1.startDate }
        func map(_ event: EKEvent) -> [String: Any] {
            ["title": String((event.title ?? "未命名").prefix(120)),
             "start": ISO8601DateFormatter().string(from: event.startDate),
             "end": ISO8601DateFormatter().string(from: event.endDate),
             "calendar": event.calendar?.title ?? "",
             "allDay": event.isAllDay]
        }
        var result: [String: Any] = ["authorized": true]
        if fields.contains("todayEvents") { result["todayEvents"] = events.prefix(20).map(map) }
        if fields.contains("nextEvent"), let next = events.first(where: { $0.endDate > now }) { result["nextEvent"] = map(next) }
        calendarCache.store(result, fields: fields)
        return result
    }

    private func remindersContext(allowAuthorizationPrompt: Bool) async -> [String: Any] {
        let authorized = await requestRemindersAccess(allowPrompt: allowAuthorizationPrompt)
        guard authorized else { remindersCache = nil; return ["authorized": false, "due": [], "error": "提醒事项访问未授权"] }
        if let cached = remindersCache, Date.now.timeIntervalSince(cached.date) < 30 { return cached.values }
        let end = Calendar.current.date(byAdding: .day, value: 7, to: Date())
        let predicate = eventStore.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: nil)
        let reminders: [EKReminder] = await withCheckedContinuation { continuation in
            eventStore.fetchReminders(matching: predicate) { continuation.resume(returning: $0 ?? []) }
        }
        let due = reminders.sorted { ($0.dueDateComponents?.date ?? .distantFuture) < ($1.dueDateComponents?.date ?? .distantFuture) }
            .prefix(20).map { reminder -> [String: Any] in
                ["title": String((reminder.title ?? "未命名").prefix(120)),
                 "due": reminder.dueDateComponents?.date.map { ISO8601DateFormatter().string(from: $0) } ?? "",
                 "list": reminder.calendar?.title ?? ""]
            }
        let result: [String: Any] = ["authorized": true, "due": Array(due), "count": reminders.count]
        remindersCache = (.now, result)
        return result
    }

    private func requestCalendarAccess(allowPrompt: Bool) async -> Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14.0, *) {
            if status == .fullAccess { return true }
            guard allowPrompt, status == .notDetermined else { return false }
            return (try? await eventStore.requestFullAccessToEvents()) ?? false
        }
        if status == .authorized { return true }
        guard allowPrompt, status == .notDetermined else { return false }
        return await withCheckedContinuation { continuation in
            eventStore.requestAccess(to: .event) { granted, _ in continuation.resume(returning: granted) }
        }
    }

    private func requestRemindersAccess(allowPrompt: Bool) async -> Bool {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        if #available(macOS 14.0, *) {
            if status == .fullAccess { return true }
            guard allowPrompt, status == .notDetermined else { return false }
            return (try? await eventStore.requestFullAccessToReminders()) ?? false
        }
        if status == .authorized { return true }
        guard allowPrompt, status == .notDetermined else { return false }
        return await withCheckedContinuation { continuation in
            eventStore.requestAccess(to: .reminder) { granted, _ in continuation.resume(returning: granted) }
        }
    }

    // MARK: - Helpers

    private func run(_ executable: String, _ arguments: [String], limit: Int) -> String? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 4, execute: watchdog)
        var data = Data()
        while let chunk = try? pipe.fileHandleForReading.read(upToCount: 65536), !chunk.isEmpty {
            data.append(chunk)
            if data.count > limit { process.terminate(); break }
        }
        process.waitUntilExit()
        watchdog.cancel()
        guard data.count <= limit else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
