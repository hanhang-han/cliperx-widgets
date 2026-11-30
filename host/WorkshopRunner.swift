import Darwin
import Dispatch
import Foundation
import JavaScriptCore

/// Compiled as a sandboxed helper executable, outside the SwiftUI application's Sources phase.
@main enum WorkshopRunner {
    static func main() {
        // The host normally stops work after two seconds. Keep an independent
        // deadline so a stalled script cannot outlive a crashed or detached host.
        let watchdog = DispatchWorkItem { _exit(124) }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 2.5, execute: watchdog)
        defer { watchdog.cancel() }
        do {
            let input = FileHandle.standardInput.readDataToEndOfFile()
            guard input.count <= 6_291_456,
                  let request = try JSONSerialization.jsonObject(with: input) as? [String: Any],
                  let script = request["script"] as? String, script.utf8.count <= 131072,
                  let context = request["context"] as? [String: Any],
                  let engine = JSContext() else { throw WorkshopError.invalid("Invalid runner input") }
            let apiVersion = request["apiVersion"] as? Int ?? 1
            guard (1...18).contains(apiVersion), input.count <= (apiVersion >= 7 ? 6_291_456 : 524288) else { throw WorkshopError.invalid("Invalid runner size or API") }
            if let event = request["event"] as? [String: Any],
               event["operationID"] != nil || WorkshopPlatformDefinition.eventOrigins.contains(event["origin"] as? String ?? "") {
                guard apiVersion >= 17, let operationID = event["operationID"] as? String, WorkshopSurfaceNode.validID(operationID) else { throw WorkshopError.invalid("Platform events require API17 and an operation ID") }
            }
            if let event = request["event"] as? [String: Any], event["origin"] as? String == "application", apiVersion < 18 { throw WorkshopError.invalid("Application callbacks require API18") }
            var scriptError: String?
            engine.exceptionHandler = { _, exception in scriptError = String((exception?.toString() ?? "JavaScript error").prefix(500)) }
            engine.evaluateScript(WorkshopScriptProtocol.bootstrap)
            engine.setObject(context, forKeyedSubscript: "__context" as NSString)
            engine.setObject(request["action"] ?? NSNull(), forKeyedSubscript: "__action" as NSString)
            engine.setObject(request["event"] ?? NSNull(), forKeyedSubscript: "__event" as NSString)
            engine.evaluateScript(script)
            if let scriptError { throw WorkshopError.invalid(scriptError) }
            let output = engine.evaluateScript(WorkshopScriptProtocol.evaluate)?.toString() ?? ""
            if let scriptError { throw WorkshopError.invalid(scriptError) }
            guard let data = output.data(using: .utf8), data.count <= (apiVersion >= 7 ? 4_194_304 : 65536) else { throw WorkshopError.invalid("Result exceeds 64 KB") }
            let result = try JSONDecoder().decode(WorkshopResult.self, from: data)
            try result.view.validate()
            guard apiVersion >= 7 || result.view.surface == nil else { throw WorkshopError.invalid("Surface requires API 7") }
            guard apiVersion >= 16 || result.view.surface?.requiresAPI16 != true else { throw WorkshopError.invalid("Surface styling and submit events require API 16") }
            guard apiVersion >= 14 || result.view.surface?.requiresAPI14 != true else { throw WorkshopError.invalid("Image sequences require API 14") }
            guard apiVersion >= 12 || result.view.surface?.requiresAPI12 != true && result.view.readings == nil else { throw WorkshopError.invalid("File surfaces require API 12") }
            guard apiVersion >= 8 || result.view.surface?.requiresAPI8 != true else { throw WorkshopError.invalid("Extended surface requires API 8") }
            guard apiVersion >= 9 || result.view.image == nil && result.view.coverText == nil && result.view.surface?.requiresAPI9 != true else { throw WorkshopError.invalid("Images require API 9") }
            guard apiVersion >= 10 || result.view.deadline == nil && result.view.surface?.requiresAPI10 != true else { throw WorkshopError.invalid("Timers require API 10") }
            guard apiVersion >= 11 || result.view.activity == nil else { throw WorkshopError.invalid("Island activity requires API 11") }
            guard result.effects.count <= 4 else { throw WorkshopError.invalid("Too many effects") }
            FileHandle.standardOutput.write(data)
        } catch {
            let data = try? JSONSerialization.data(withJSONObject: ["error": String(error.localizedDescription.prefix(500))])
            FileHandle.standardOutput.write(data ?? Data())
            exit(1)
        }
    }
}
