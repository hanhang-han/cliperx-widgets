import AppKit
import Combine
import Foundation

enum IslandTaskLayout {
    static let chromeHeight: CGFloat = 62
    static let minimumAnswerHeight: CGFloat = 120
}
@MainActor final class PasteQueueService {
    static let shared = PasteQueueService()
    var isOpen = false
    func closePanel() {}
}
@MainActor final class AgentService {
    static let shared = AgentService()
    var isOpen = false
    func hide() { isOpen = false }
}

@MainActor final class ClipboardMonitor {
    static let shared = ClipboardMonitor()
    var blockAutoCollapse = false
    var clipboardWritingActive = false
    enum State { case compact, expanded }
    var islandState = State.expanded
    func transition(to state: State) {}
    func showToast(_ text: String, duration: TimeInterval = 1) {}
    func reconcileActivityVisibility() {}
}
@MainActor final class IslandActivityController {
    static let shared = IslandActivityController()
    func refreshProtection() {}
}
@MainActor final class SettingsManager {
    static let shared = SettingsManager()
    var islandPanelHeight = 400.0
    var islandPanelWidth = 900.0
}
@MainActor final class AppDelegate {
    static var shared: AppDelegate?
    var panel: NSPanel?
    func resizeIslandWorkspace() {}
}
@MainActor enum ScreenHelper { static func targetScreen() -> NSScreen? { nil } }
@MainActor final class IslandWorkspaceState {
    enum Page { case clipboard, settings }
    static let shared = IslandWorkspaceState()
    var page = Page.clipboard
    var clipboardExpanded = false
    var writingPresented = false
    var preferredHeight: CGFloat { 280 }
    enum WorkspaceRoute { case plugin(instanceID: UUID, rendererID: String) }
    func activate(_ route: WorkspaceRoute) {}
    func clearPluginWorkspace(_ rendererID: String) {}
    func show(_ page: Page) { self.page = page }
    func layout(width: CGFloat, heightLimit: CGFloat) -> IslandLayoutSnapshot {
        IslandLayoutEngine.resolve(.init(width: width, heightLimit: heightLimit, deckHeight: 90,
                                         primaryIdealHeight: preferredHeight, primaryMinimumHeight: preferredHeight,
                                         task: .init(kind: .ai, idealHeight: 400, minimumHeight: 120),
                                         cameraGap: 216, cameraOffsetX: 0))
    }
}
enum StubKind: Equatable {
    case community(String)
    var pluginID: String {
        switch self { case .community(let id): return id }
    }
}
@MainActor final class WidgetWorkshopStore {
    static let shared = WidgetWorkshopStore()
    func manifest(_ id: String) -> WorkshopManifest? { nil }
}
struct StubWidget { let id: UUID; let kind: StubKind }
@MainActor final class IslandWidgetPreferences {
    static let shared = IslandWidgetPreferences()
    var configuration = StubConfiguration()
    func locate(_ id: UUID) {}
}
struct StubConfiguration { var widgets: [StubWidget] = [] }
@MainActor final class ClipboardLibrary {
    static let shared = ClipboardLibrary()
    var materials: [UUID: WorkshopContextMaterial] = [:]
    var saved: [String] = []
    func widgetContextMaterial(id: UUID, includeImages: Bool = false) throws -> WorkshopContextMaterial {
        guard let material = materials[id], includeImages || material.imageData == nil else { throw WorkshopError.invalid("missing source") }
        return material
    }
    func createItem(content: String) throws { saved.append(content) }
}
enum ClipboardAIPrivacy { static func isSensitive(_ text: String) -> Bool { text.contains("synthetic-secret") } }
enum WorkshopModelKeychain { static func load(_ endpoint: String) -> String { "" } }
struct WorkshopModelConfiguration {
    let provider: String
    let endpoint: String
    let model: String
    let secret: String
    func generate(action: WorkshopTextTransform, input: String, instruction: String, onUpdate: @escaping @MainActor (String) -> Void = { _ in }) async throws -> String {
        if action.needsModel { return "synthetic model output" }
        return try action.local(input)
    }
}
struct WorkshopCodexReply { let threadID: String?; let text: String }
@MainActor enum WorkshopCodexClient {
    static var prompts: [String] = []
    static func send(_ prompt: String, threadID: String? = nil, ephemeral: Bool = false) async throws -> WorkshopCodexReply {
        prompts.append(prompt)
        try await Task.sleep(nanoseconds: 80_000_000)
        return .init(threadID: threadID ?? UUID().uuidString, text: "synthetic response")
    }
}

@MainActor final class WorkshopContextAccess {
    func open() async throws -> [String: Any] { ["enabled": true] }
    func close() {}
}
enum WorkshopContextInput {
    static func make(question: String, materials: [WorkshopContextMaterial], budget: Int, useMCP: Bool) throws -> [[String: Any]] {
        [["text": question + materials.map(\.content).joined(separator: "\n"), "imageCount": materials.filter { $0.imageData != nil }.count]]
    }
}
@MainActor final class WorkshopCodexConversation {
    static var inputs: [[[String: Any]]] = []
    static var resumed: [String?] = []
    static var mcp: [Bool] = []
    func history(threadID: String, cursor: String? = nil) async throws -> WorkshopCodexHistory {
        .init(messages: [.init(id: "history-user", role: "user", text: "earlier question", images: 0),
                         .init(id: "history-answer", role: "assistant", text: "earlier answer", images: 1)], nextCursor: nil)
    }
    func answer(thread: WorkshopCodexThread?, input: [[String: Any]], mcp: [String: Any]?, onThread: @escaping (WorkshopCodexThread) -> Void, onUpdate: @escaping (String, String) -> Void, onSources: @escaping ([WorkshopContextSource]) -> Void = { _ in }) async throws -> WorkshopCodexReply {
        Self.inputs.append(input); Self.resumed.append(thread?.id); Self.mcp.append(mcp != nil)
        let thread = try thread ?? WorkshopCodexThread(["id": UUID().uuidString, "name": "Synthetic conversation"])
        onThread(thread)
        onUpdate("streamed", "正在回答")
        try await Task.sleep(nanoseconds: 80_000_000)
        return .init(threadID: thread.id, text: "synthetic answer")
    }
}

@main struct IslandAISelectionSmoke {
    @MainActor static func waitUntil(_ condition: () -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(5))
        while !condition() {
            precondition(clock.now < deadline, "Timed out waiting for the asynchronous fixture")
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }
    @MainActor static func main() async throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let library = ClipboardLibrary.shared
        let first = WorkshopContextMaterial(id: UUID(), title: "first", source: "Fixture", date: .now, content: "first\nrepeat\nrepeat")
        let second = WorkshopContextMaterial(id: UUID(), title: "second", source: "Fixture", date: .now, content: "second\nother\nother")
        library.materials = [first.id: first, second.id: second]
        let context = IslandAISession(id: UUID(), mode: .context, directory: directory)
        context.toggle(first)
        context.question = "Use the first material"
        context.send()
        context.toggle(second)
        context.question = "Next question stays in the draft"
        try await waitUntil { !context.busy }
        precondition(context.turns.count == 1 && context.turns[0].isComplete && context.turns[0].answer == "synthetic answer")
        precondition(context.selected == [second.id] && context.question == "Next question stays in the draft")
        precondition(WorkshopCodexConversation.inputs.count == 1 && !(WorkshopCodexConversation.inputs[0][0]["text"] as! String).contains(second.content))
        precondition(context.turns[0].attachments.map(\.id) == [first.id] && context.hasResults)
        context.flushDraft()
        let restored = IslandAISession(id: context.id, mode: .context, directory: directory)
        precondition(restored.selected == context.selected && restored.question == context.question && restored.conversation?.id == context.conversation?.id && !restored.useMCP)
        print("PASS frozen question attachments, island answer, next-question edits and durable conversation restoration")

        let historyThread = try WorkshopCodexThread(["id": UUID().uuidString, "name": "Selected real-style history", "modelProvider": "openai"])
        context.selectConversation(historyThread)
        try await waitUntil { !context.loadingHistory }
        precondition(context.historyMessages.count == 2 && context.turns.isEmpty)
        context.clearSelection(); context.question = "Follow up on that answer"; context.useMCP = true
        precondition(context.canSend)
        context.send()
        try await waitUntil { !context.busy }
        precondition(WorkshopCodexConversation.resumed.last! == historyThread.id && WorkshopCodexConversation.mcp.last == true)
        context.question = "One more"; context.useMCP = false; context.send()
        try await waitUntil { !context.busy }
        precondition(WorkshopCodexConversation.mcp.last == false && context.turns.count == 2)
        context.newConversation()
        precondition(context.conversation == nil && context.historyMessages.isEmpty && context.turns.isEmpty)
        let image = WorkshopContextMaterial(id: UUID(), title: "image", source: "Fixture", date: .now, content: "[图片]", imageData: Data([1]))
        library.materials[image.id] = image
        context.toggle(image); context.question = "What is in the image?"; context.send()
        try await waitUntil { !context.busy }
        precondition(WorkshopCodexConversation.inputs.last![0]["imageCount"] as? Int == 1 && context.turns.last?.attachments.first?.isImage == true)
        print("PASS historical conversation selection/resume, question-only followups, per-call MCP toggle and image attachments")

        let text = IslandAISession(id: UUID(), mode: .text, directory: directory)
        text.action = .deduplicate
        text.toggle(first); text.toggle(second)
        try await waitUntil { !text.busy }
        precondition(text.results.count == 1 && text.results[0].output == "second\nother" && text.selected == [second.id])
        precondition(library.materials[first.id]?.content == first.content)
        text.saveResult()
        precondition(library.saved == ["second\nother"])
        print("PASS immediate single-card processing, original preservation and explicit new-item save")

        context.toggle(first)
        library.materials.removeValue(forKey: first.id)
        context.send()
        precondition(context.unavailable == 1 && !context.canSend && context.feedback.contains("失效"))
        context.remove(first.id)
        precondition(context.unavailable == 0)
        print("PASS deleted sources are revalidated before sending and can be removed from selection")

        let id = UUID(), workspace = IslandAIWorkspace(draftDirectory: directory)
        workspace.toggle(id: id, mode: .context)
        let contextMode = workspace.active!
        workspace.toggle(id: id, mode: .text)
        precondition(workspace.active?.mode == .text && workspace.active !== contextMode)
        let textMode = workspace.active!
        textMode.question = "保留翻译草稿"
        workspace.toggle(id: id, mode: .text)
        precondition(workspace.active == nil && workspace.selection == nil, "Clicking the expanded widget again closes its workspace")
        workspace.toggle(id: id, mode: .text)
        precondition(workspace.active === textMode && textMode.question == "保留翻译草稿", "Reopening restores the same session and draft")
        workspace.collapse()
        precondition(workspace.selection == nil)
        workspace.toggle(id: id, mode: .text)
        precondition(workspace.active == nil && !workspace.isActive, "The active widget also closes a folded workspace")
        workspace.toggle(id: id, mode: .text)
        precondition(workspace.selection === workspace.active)
        let activity = IslandAICompactActivity(id: id, mode: .text, title: "翻译", phase: .complete, startedAt: .now)
        workspace.openCompactActivity(activity)
        precondition(workspace.active === textMode, "The compact status opens the result rather than toggling it closed")
        workspace.collapse()
        workspace.openCompactActivity(activity)
        precondition(workspace.active === textMode && !workspace.isCollapsed && workspace.selection === textMode)
        workspace.toggle(id: id, mode: .context)
        precondition(workspace.active === contextMode)
        var dismissed = false
        let popoverID = UUID()
        workspace.presentPopover(id: popoverID) { dismissed = true }
        precondition(!workspace.popoverKeepsIslandOnEscape, "Legacy popovers retain their Escape forwarding policy")
        precondition(workspace.dismissPresentedPopover() && dismissed && workspace.active === contextMode)
        precondition(!workspace.dismissPresentedPopover())
        var closedA = false, closedB = false
        let firstPopover = UUID(), secondPopover = UUID()
        workspace.presentPopover(id: firstPopover) { closedA = true }
        workspace.presentPopover(id: secondPopover, forwardsEscapeToIsland: false) { closedB = true }
        precondition(closedA && !closedB && workspace.hasPresentedPopover && workspace.popoverKeepsIslandOnEscape)
        workspace.clearPopover(id: firstPopover)
        precondition(workspace.hasPresentedPopover && workspace.popoverKeepsIslandOnEscape,
                     "An outgoing popup cannot clear its replacement or its Escape policy during crossfade")
        precondition(workspace.dismissPresentedPopover() && closedB && !workspace.hasPresentedPopover)
        precondition(!workspace.popoverKeepsIslandOnEscape)
        workspace.exit()
        let agentDraft = IslandAISession(id: UUID(), mode: .context, directory: directory)
        workspace.selectMaterials(for: agentDraft)
        var changes = 0
        let observer = workspace.objectWillChange.sink { changes += 1 }
        agentDraft.toggle(second)
        precondition(workspace.active == nil && workspace.selection === agentDraft && agentDraft.selected == [second.id] && changes > 0)
        workspace.selectMaterials(for: nil)
        precondition(agentDraft.selected == [second.id])
        observer.cancel()
        print("PASS repeat-click close, draft restoration, folded close, compact-result reopening and popover handoff isolation")

        let modelManifest = try JSONDecoder().decode(WorkshopManifest.self, from: Data("""
        {"id":"com.tests.model","name":"Model task","version":"1.0.0","apiVersion":5,"author":"Test","description":"Synthetic model task","license":"MIT","symbol":"text.bubble","sizes":["small"],"refreshSeconds":30,"permissions":{"contextPreparation":true},"settings":[],"presentation":{"card":"standard","workspace":"context"},"task":{"execution":"model","input":{"types":["text"],"minItems":0,"maxItems":12},"parameters":[{"key":"count","title":"Count","default":"5","type":"number","min":1,"max":10}],"prompt":"Generate {{parameters.count}} items","output":{"format":"markdown"}}}
        """.utf8))
        try modelManifest.validate()
        let modelTask = IslandAISession(id: UUID(), mode: .context, directory: directory)
        modelTask.configureTask(modelManifest)
        precondition(modelTask.usesModelTask && modelTask.canSend)
        let previousCodexCalls = WorkshopCodexConversation.inputs.count
        modelTask.send()
        try await waitUntil { !modelTask.busy }
        precondition(modelTask.turns.last?.answer == "synthetic model output" && modelTask.turns.last?.isComplete == true)
        precondition(WorkshopCodexConversation.inputs.count == previousCodexCalls)
        modelTask.taskParameters["count"] = "99"
        precondition(!modelTask.canSend && modelTask.taskValidationMessage != nil)
        print("PASS model task uses native provider without Codex conversation and enforces typed parameters")
    }
}
