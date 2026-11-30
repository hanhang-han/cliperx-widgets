import Foundation
@main enum WidgetContractParitySmoke {
    static func main() throws {
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))) as! [String: Any]
        for fixture in root["manifests"] as! [[String: Any]] {
            let valid: Bool
            do {
                let manifest = try JSONDecoder().decode(WorkshopManifest.self, from: JSONSerialization.data(withJSONObject: fixture["manifest"]!))
                try manifest.validate(); valid = true
            } catch { valid = false }
            precondition(valid == fixture["valid"] as! Bool, "Manifest mismatch: \(fixture["name"]!)")
        }
        for fixture in root["metadata"] as! [[String: Any]] {
            let valid: Bool
            do {
                let metadata = try JSONDecoder().decode(WorkshopCatalogMetadata.self, from: JSONSerialization.data(withJSONObject: fixture["value"]!))
                try metadata.validate(); valid = true
            } catch { valid = false }
            precondition(valid == fixture["valid"] as! Bool, "Metadata mismatch: \(fixture["name"]!)")
        }
        for fixture in root["surfaces"] as? [[String: Any]] ?? [] {
            let valid: Bool
            do {
                let node = try JSONDecoder().decode(WorkshopSurfaceNode.self, from: JSONSerialization.data(withJSONObject: fixture["surface"]!))
                try node.validate()
                guard (fixture["apiVersion"] as! Int) >= 16 || !node.requiresAPI16 else { throw WorkshopError.invalid("Surface requires API 16") }
                if let expected = fixture["requiresAPI16"] as? Bool { precondition(node.requiresAPI16 == expected, "API16 detection mismatch: \(fixture["name"]!)") }
                if let expected = fixture["importsImages"] as? Bool { precondition(node.importsImages == expected, "Image permission detection mismatch: \(fixture["name"]!)") }
                valid = true
            } catch { valid = false }
            precondition(valid == fixture["valid"] as! Bool, "Surface mismatch: \(fixture["name"]!)")
        }
        for fixture in root["platformRecords"] as? [[String: Any]] ?? [] {
            var valid = false
            do {
                let schema = try WorkshopPlatformRecordSchema.decode(JSONSerialization.data(withJSONObject: fixture["schema"]!))
                try schema.validateRecord(JSONSerialization.data(withJSONObject: fixture["record"]!)); valid = true
            } catch {}
            precondition(valid == fixture["valid"] as! Bool, "Record mismatch: \(fixture["name"]!)")
        }
        for fixture in root["platformInvocations"] as? [[String: Any]] ?? [] {
            var valid = false
            do {
                let manifest = try JSONDecoder().decode(WorkshopManifest.self, from: JSONSerialization.data(withJSONObject: fixture["manifest"]!))
                let event = try JSONDecoder().decode(WorkshopSurfaceEvent.self, from: JSONSerialization.data(withJSONObject: fixture["event"]!))
                let effects = try JSONDecoder().decode([WorkshopEffect].self, from: JSONSerialization.data(withJSONObject: fixture["effects"]!))
                try WorkshopModelContract.validateEffects(effects, manifest: manifest, userAction: fixture["userAction"] as! Bool, event: event, authorizedPlatformOperation: fixture["authorized"] as! Bool); valid = true
            } catch {}
            precondition(valid == fixture["swiftValid"] as! Bool, "Platform invocation mismatch: \(fixture["name"]!)")
        }
        for fixture in root["applicationPackages"] as? [[String: Any]] ?? [] {
            var valid = false
            do { _ = try WorkshopPackage.decode(JSONSerialization.data(withJSONObject: fixture["package"]!)); valid = true } catch {}
            precondition(valid == fixture["valid"] as! Bool, "Application package mismatch: \(fixture["name"]!)")
        }
        for fixture in root["applicationRequests"] as? [[String: Any]] ?? [] {
            var valid = false
            do {
                let manifest = try JSONDecoder().decode(WorkshopManifest.self, from: JSONSerialization.data(withJSONObject: fixture["manifest"]!))
                let request = try WorkshopApplicationBridgeRequest.decode(JSONSerialization.data(withJSONObject: fixture["request"]!))
                try request.validate(manifest: manifest); valid = true
            } catch {}
            precondition(valid == fixture["valid"] as! Bool, "Application request mismatch: \(fixture["name"]!)")
        }
        for fixture in root["applicationInvocations"] as? [[String: Any]] ?? [] {
            var valid = false
            do {
                let manifest = try JSONDecoder().decode(WorkshopManifest.self, from: JSONSerialization.data(withJSONObject: fixture["manifest"]!))
                let event: WorkshopSurfaceEvent? = fixture["event"] is NSNull ? nil : try JSONDecoder().decode(WorkshopSurfaceEvent.self, from: JSONSerialization.data(withJSONObject: fixture["event"]!))
                let effects = try JSONDecoder().decode([WorkshopEffect].self, from: JSONSerialization.data(withJSONObject: fixture["effects"]!))
                try WorkshopModelContract.validateEffects(effects, manifest: manifest, userAction: fixture["userAction"] as! Bool, event: event); valid = true
            } catch {}
            precondition(valid == fixture["valid"] as! Bool, "Application invocation mismatch: \(fixture["name"]!)")
        }
        if let fixture = (root["manifests"] as? [[String: Any]])?.first(where: { $0["name"] as? String == "api18-native" }) {
            let manifest = try JSONDecoder().decode(WorkshopManifest.self, from: JSONSerialization.data(withJSONObject: fixture["manifest"]!))
            let raw: [String: Any] = ["id": "slash-case", "method": "state.set", "params": ["value": ["text": String(repeating: "/", count: 600_000)]]]
            let request = try WorkshopApplicationBridgeRequest.decode(JSONSerialization.data(withJSONObject: raw, options: [.withoutEscapingSlashes]))
            try request.validate(manifest: manifest)
        }
        let background = WorkshopSurfaceBackground(kind: "solid", color: "#F3EAD9")
        try WorkshopSurfaceNode(id: "foundation", kind: "column", background: background, fontDesign: "serif").validate()
        let sequence = WorkshopImageSequence(columns: 4, rows: 14, frames: [0, 1, 2, 3], frameMilliseconds: 180, loop: true)
        let animated = WorkshopSurfaceNode(id: "scene", kind: "image", image: "asset:scene", imageSequence: sequence, pixelated: true)
        try animated.validate()
        precondition(animated.requiresAPI14)
        precondition(WorkshopSurfaceNode(id: "root", kind: "column", children: [animated]).requiresAPI14)
        for invalid in [WorkshopImageSequence(columns: 0, rows: 14, frames: [0], frameMilliseconds: 180),
                        WorkshopImageSequence(columns: 4, rows: 14, frames: [56], frameMilliseconds: 180),
                        WorkshopImageSequence(columns: 4, rows: 14, frames: [], frameMilliseconds: 180),
                        WorkshopImageSequence(columns: 4, rows: 14, frames: [0], frameMilliseconds: 99)] {
            do { try invalid.validate(); preconditionFailure("Invalid sequence accepted") } catch {}
        }
        do { try WorkshopSurfaceNode(id: "bad", kind: "text", pixelated: true).validate(); preconditionFailure("Invalid image field accepted") } catch {}
        let editor = WorkshopSurfaceNode(id: "body", kind: "editor", label: "正文", value: String(repeating: "文", count: 25_000), event: "edit", maxLength: 100_000)
        try WorkshopSurfaceNode(id: "root", kind: "column", children: [editor]).validate()
        func rejected(_ block: () throws -> Void) -> Bool { do { try block(); return false } catch { return true } }
        precondition(rejected { try WorkshopSurfaceNode(id: "root", kind: "column", children: [editor, editor]).validate() })
        precondition(rejected { try WorkshopSurfaceNode(id: "root", kind: "split", children: []).validate() })
        precondition(rejected { try WorkshopSurfaceNode(id: "root", kind: "webview").validate() })
        precondition(rejected { try WorkshopSurfaceNode(id: "root", kind: "button", label: "操作").validate() })
        precondition(rejected { try WorkshopSurfaceNode(id: "body", kind: "editor", label: "正文", value: "long", event: "edit", maxLength: 2).validate() })
        let row = WorkshopSurfaceItem(id: "note", title: "记录")
        precondition(rejected { try WorkshopSurfaceNode(id: "root", kind: "list", label: "记录", event: "select", items: [row, row]).validate() })
        let typography = WorkshopSurfaceNode(id: "heading", kind: "text", text: "记录", style: "heading", maxWidth: 300, alignment: "center", grow: false, fontSize: 18, weight: "semibold")
        let symbol = WorkshopSurfaceNode(id: "symbol", kind: "icon", symbol: "note.text", style: "badge", width: 64, height: 64, fontSize: 28)
        let menu = WorkshopSurfaceNode(id: "menu", kind: "menu", label: "管理", children: [WorkshopSurfaceNode(id: "export", kind: "button", label: "导出", event: "export")])
        try WorkshopSurfaceNode(id: "composition", kind: "column", children: [typography, symbol, menu]).validate()
        precondition(rejected { try WorkshopSurfaceNode(id: "invalid", kind: "icon").validate() })
        precondition(rejected { try WorkshopSurfaceNode(id: "invalid", kind: "text", maxWidth: .infinity).validate() })
        precondition(rejected { try WorkshopSurfaceNode(id: "invalid", kind: "text", alignment: "absolute").validate() })
        precondition(rejected { try WorkshopSurfaceNode(id: "invalid", kind: "text", fontSize: 80).validate() })
        precondition(rejected { try WorkshopSurfaceNode(id: "invalid", kind: "menu", label: "菜单", children: [editor]).validate() })
        func file(_ object: [String: Any], writing: Bool) throws {
            let value = String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
            _ = try WorkshopFileRequest.decode(value, writing: writing)
        }
        try file(["name": "backup.json", "content": "{\"notes\":[]}"], writing: true)
        try file(["event": "importBackup", "types": ["json"]], writing: false)
        precondition(rejected { try file(["name": "../escape.json", "content": "x"], writing: true) })
        precondition(rejected { try file(["name": ".hidden", "content": "x"], writing: true) })
        precondition(rejected { try file(["event": "importBackup", "types": ["app"]], writing: false) })
        precondition(rejected { try file(["name": "large.txt", "content": String(repeating: "x", count: 1_048_577)], writing: true) })
        print("PASS shared manifest, metadata, API16 surfaces, API17 platform and API18 applications match native validation")
    }
}
