import Foundation

@main enum WidgetModelBridgeSmoke {
    @MainActor static func main() async throws {
        let fixtureURL = URL(fileURLWithPath: CommandLine.arguments[1])
        let fixtures = try JSONSerialization.jsonObject(with: Data(contentsOf: fixtureURL)) as! [String: Any]
        let encoder: ([String: Any]) throws -> String = { String(decoding: try JSONSerialization.data(withJSONObject: $0), as: UTF8.self) }
        let baseRequest = fixtures["request"] as! [String: Any]
        let baseResponse = fixtures["response"] as! [String: Any]
        var count = 0
        for (key, base) in [("requests", baseRequest), ("responses", baseResponse)] {
            for item in fixtures[key] as! [[String: Any]] {
                var object = base.merging(item["patch"] as! [String: Any]) { _, new in new }
                for field in item["omit"] as? [String] ?? [] { object[field] = nil }
                let valid: Bool
                do {
                    if key == "requests" { _ = try WorkshopModelRequest.decode(encoder(object)) }
                    else { _ = try WorkshopModelResponse.decode(encoder(object)) }
                    valid = true
                } catch { valid = false }
                precondition(valid == item["valid"] as! Bool, "Native \(key) mismatch: \(item["name"]!)")
                count += 1
            }
        }
        var manifestObject = fixtures["manifest"] as! [String: Any]
        let manifest = try JSONDecoder().decode(WorkshopManifest.self, from: JSONSerialization.data(withJSONObject: manifestObject))
        try manifest.validate()
        let request = try WorkshopModelRequest.decode(encoder(baseRequest))
        let requestEffect = WorkshopEffect(type: "model.request", value: try encoder(baseRequest))
        try WorkshopModelContract.validateEffects([requestEffect], manifest: manifest, userAction: true,
                                                  event: .init(id: "generate", origin: "action"))
        for origin in ["input", "file", "timer", "navigation", "model"] {
            try rejects("Model generation accepted \(origin)") {
                try WorkshopModelContract.validateEffects([requestEffect], manifest: manifest, userAction: true,
                                                          event: .init(id: "generate", origin: origin))
            }
        }
        for effect in [requestEffect, .init(type: "file.save", value: "{}"), .init(type: "clipboard.write", value: "text"), .init(type: "surface.open", value: "workspace")] {
            try rejects("Model callback accepted external effect") {
                try WorkshopModelContract.validateEffects([effect], manifest: manifest, userAction: true,
                                                          event: .init(id: "modelResult", origin: "model"))
            }
        }
        let callback = try WorkshopModelResponse(request: request, text: "合成结果").event(request.event)
        let sameNamedEditor = WorkshopSurfaceEvent(id: "edit", value: "未保存的备注", source: callback.source, origin: "input")
        precondition(callback.journalKey != sameNamedEditor.journalKey)
        var independentJournal = [sameNamedEditor.journalKey: sameNamedEditor]
        independentJournal[callback.journalKey] = callback
        precondition(independentJournal.count == 2 && independentJournal[sameNamedEditor.journalKey]?.value == "未保存的备注")
        try WorkshopModelContract.validateCallback(callback, manifest: manifest)
        var wrongSource = callback; wrongSource.source = "file"
        try rejects("Spoofed callback source") { try WorkshopModelContract.validateCallback(wrongSource, manifest: manifest) }
        manifestObject["apiVersion"] = 14
        let oldManifest = try JSONDecoder().decode(WorkshopManifest.self, from: JSONSerialization.data(withJSONObject: manifestObject))
        try rejects("API 14 accepted model permission") { try oldManifest.validate() }
        try rejects("API 14 accepted model callback") { try WorkshopModelContract.validateCallback(callback, manifest: oldManifest) }
        manifestObject["permissions"] = [:]
        let legacy = try JSONDecoder().decode(WorkshopManifest.self, from: JSONSerialization.data(withJSONObject: manifestObject))
        try legacy.validate()
        var boundary = baseRequest
        boundary["input"] = String(repeating: "心", count: 10_922) + "ab"
        _ = try WorkshopModelRequest.decode(encoder(boundary))
        boundary["input"] = (boundary["input"] as! String) + "x"
        try rejects("Input byte boundary") { _ = try WorkshopModelRequest.decode(encoder(boundary)) }
        print("PASS \(count) shared native request/response fixtures, API 14 compatibility, UTF-8 and callback effect gates")

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("model-bridge-smoke-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let instance = UUID()
        let first = WorkshopModelRequest(requestID: "request.first", sourceID: "lingjian", sourceFingerprint: "records:1",
                                         input: "仅这一天的四条合成记录，不含任何真实剪贴板资料。", instruction: "仅总结给出的合成材料。", event: "modelResult", metadata: "synthetic-day")
        let coordinator = WorkshopModelRequestCoordinator(directory: directory)
        var calls = 0
        var received: [WorkshopModelResponse] = []
        let commit: WorkshopModelRequestCoordinator.Delivery = { event in
            precondition(event.origin == "model" && event.source?.hasPrefix("model.") == true)
            received.append(try! WorkshopModelResponse.decode(event.value)); return true
        }
        let generate: WorkshopModelRequestCoordinator.Generator = {
            calls += 1
            try await Task.sleep(for: .milliseconds(15))
            return "合成记录显示心情逐渐平稳。"
        }
        try coordinator.submit(first, instance: instance, generate: generate, deliver: commit)
        precondition(calls == 0, "submit waited for generation")
        let pending = try String(contentsOf: directory.appendingPathComponent(instance.uuidString).appendingPathComponent(first.requestID + ".json"), encoding: .utf8)
        precondition(!pending.contains(first.input) && !pending.contains(first.instruction))
        try coordinator.submit(first, instance: instance, generate: generate, deliver: commit)
        try await eventually { received.count == 1 }
        precondition(calls == 1 && received[0].metadata == first.metadata)
        try coordinator.submit(first, instance: instance, generate: generate, deliver: commit)
        await coordinator.recover(instance: instance, deliver: commit)
        precondition(calls == 1 && received.count == 1)

        var old = first; old = .init(requestID: "request.old", sourceID: old.sourceID, sourceFingerprint: "records:2", input: old.input, instruction: old.instruction, event: old.event)
        let newest = WorkshopModelRequest(requestID: "request.new", sourceID: first.sourceID, sourceFingerprint: "records:3", input: first.input, instruction: first.instruction, event: first.event)
        var oldStarted = false
        try coordinator.submit(old, instance: instance, generate: {
            oldStarted = true; calls += 1
            do { try await Task.sleep(for: .milliseconds(50)) } catch {}
            return "必须丢弃的旧答案"
        }, deliver: commit)
        try await eventually { oldStarted }
        try coordinator.submit(newest, instance: instance, generate: { calls += 1; return "当前版本的新答案" }, deliver: commit)
        try await eventually { received.contains(where: { $0.requestID == newest.requestID }) && received.contains(where: { $0.requestID == old.requestID }) }
        precondition(received.first(where: { $0.requestID == old.requestID })?.error?.code == .interrupted)
        precondition(!coordinator.isCurrent(.init(request: old, text: "旧结果"), instance: instance))
        try await Task.sleep(for: .milliseconds(60))
        precondition(!received.contains(where: { $0.requestID == old.requestID && $0.status == "success" }))
        let queuedOld = try coordinator.eventForDelivery(WorkshopModelResponse(request: old, text: "已排队的旧结果").event(old.event), instance: instance)
        let oldTerminal = try WorkshopModelResponse.decode(queuedOld.value)
        precondition(oldTerminal.error?.code == .interrupted && oldTerminal.requestID == old.requestID && oldTerminal.sourceFingerprint == old.sourceFingerprint)

        let recoverable = WorkshopModelRequest(requestID: "request.recover", sourceID: first.sourceID, sourceFingerprint: "records:4", input: first.input, instruction: first.instruction, event: first.event, metadata: "recover-me")
        var attempted: WorkshopModelResponse?
        try coordinator.submit(recoverable, instance: instance, generate: { calls += 1; return "尚未提交的合成答案" }, deliver: {
            attempted = try! WorkshopModelResponse.decode($0.value); return false
        })
        try await eventually { attempted != nil }
        let beforeRecovery = calls
        let restarted = WorkshopModelRequestCoordinator(directory: directory)
        await restarted.recover(instance: instance, deliver: commit)
        precondition(received.last == attempted && calls == beforeRecovery)
        await restarted.recover(instance: instance, deliver: commit)
        precondition(received.count == 4)

        let interrupted = WorkshopModelRequest(requestID: "request.interrupted", sourceID: first.sourceID, sourceFingerprint: "records:5", input: first.input, instruction: first.instruction, event: first.event)
        var started = false
        try restarted.submit(interrupted, instance: instance, generate: {
            started = true; calls += 1
            try await Task.sleep(for: .seconds(5)); return "不应产生的重放结果"
        }, deliver: commit)
        try await eventually { started }
        restarted.cancel(instance: instance)
        let reopened = WorkshopModelRequestCoordinator(directory: directory)
        await reopened.recover(instance: instance, deliver: commit)
        precondition(received.last?.error?.code == .interrupted)
        let stoppedCalls = calls
        try reopened.submit(interrupted, instance: instance, generate: { calls += 1; return "禁止重放" }, deliver: commit)
        await reopened.recover(instance: instance, deliver: commit)
        precondition(calls == stoppedCalls)

        let tooLarge = WorkshopModelRequest(requestID: "request.large", sourceID: first.sourceID, sourceFingerprint: "records:6", input: first.input, instruction: first.instruction, event: first.event)
        try reopened.submit(tooLarge, instance: instance, generate: { String(repeating: "心", count: 21_846) }, deliver: commit)
        try await eventually { received.last?.requestID == tooLarge.requestID }
        precondition(received.last?.error?.code == .outputTooLarge && received.last?.text == nil)
        let failed = WorkshopModelRequest(requestID: "request.failure", sourceID: first.sourceID, sourceFingerprint: "records:7", input: first.input, instruction: first.instruction, event: first.event)
        try reopened.submit(failed, instance: instance, generate: { throw WorkshopError.invalid("private-provider-error-sentinel") }, deliver: commit)
        try await eventually { received.last?.requestID == failed.requestID }
        precondition(received.last?.error?.code == .failed && !received.last!.error!.message.contains("sentinel"))
        let otherInstance = UUID()
        try reopened.submit(first, instance: otherInstance, generate: { "另一实例的合成结果" }, deliver: commit)
        try await eventually { received.last?.requestID == first.requestID }
        let blocked = directory.appendingPathComponent("blocked-receipts")
        try Data("ordinary file".utf8).write(to: blocked)
        let unavailableReceipts = WorkshopModelRequestCoordinator(directory: blocked)
        var incorrectlyStarted = false
        try rejects("An unwritable receipt started a model") {
            try unavailableReceipts.submit(first, instance: instance, generate: { incorrectlyStarted = true; return "must not run" }, deliver: commit)
        }
        precondition(!incorrectlyStarted)
        let safeFailure = try WorkshopModelResponse(request: first, failure: .failed).event(first.event)
        let retainedFailure = try unavailableReceipts.eventForDelivery(safeFailure, instance: instance)
        let decodedFailure = try WorkshopModelResponse.decode(retainedFailure.value)
        precondition(decodedFailure.error?.code == .failed)
        let recoveredJournal = WorkshopModelRequestCoordinator(directory: directory)
        let newestModelEvent = try WorkshopModelResponse(request: failed, text: "最新的已保存回调").event(failed.event)
        let restoredModelEvent = try recoveredJournal.eventForDelivery(newestModelEvent, instance: instance)
        let decodedRestored = try WorkshopModelResponse.decode(restoredModelEvent.value)
        precondition(decodedRestored.status == "success", "Fresh journal replay failed to load receipt ordering")
        print("PASS asynchronous submit, durable ID dedup, latest-request ownership, no input persistence, callback recovery, interrupted restart, safe errors, bounded output and instance isolation")
    }

    static func rejects(_ message: String, _ operation: () throws -> Void) throws {
        var rejected = false
        do { try operation() } catch { rejected = true }
        precondition(rejected, message)
    }
    @MainActor static func eventually(_ condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(2))
        }
        preconditionFailure("Timed out waiting for synthetic model callback")
    }
}
