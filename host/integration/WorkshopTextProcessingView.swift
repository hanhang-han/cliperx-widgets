import SwiftUI

struct WorkshopTextWorkbench: View {
    @ObservedObject var session: IslandAISession
    var heightLimit: CGFloat = .greatestFiniteMagnitude
    @ObservedObject private var preferences = IslandWidgetPreferences.shared
    @State private var showsSettings = false
    @State private var settingsSource: String?
    @State private var followsOutput = true
    @State private var copied = false
    @State private var copyRevision = UUID()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var sourceTitle: String {
        switch session.target {
        case "lingjian": return "灵剪"
        case "codex": return "Codex"
        case "apple": return "Apple Intelligence"
        default: return "自定义源"
        }
    }
    private var original: String { session.currentResult?.original ?? session.materials.first?.content ?? "" }
    private var contentHeight: CGFloat {
        min(session.textLayoutHeight, session.historyHeightLimit,
            max(0, heightLimit - WorkshopTextLayout.controlsHeight))
    }

    var body: some View {
        Group {
            if session.currentResult == nil {
                readyView
            } else {
                VStack(spacing: 0) {
                    GeometryReader { geometry in
                        let columnWidth = max(0, geometry.size.width - 27)
                        HStack(alignment: .top, spacing: 13) {
                            originalColumn.frame(width: columnWidth * 0.45)
                            Rectangle().fill(.primary.opacity(0.09)).frame(width: 1)
                                .accessibilityHidden(true)
                            translatedColumn.frame(width: columnWidth * 0.55)
                        }
                    }
                    .frame(height: contentHeight)
                    .padding(.top, WorkshopTextLayout.topInset)
                    footer
                }
                .padding(.horizontal, IslandTaskLayout.contentInset)
                .padding(.bottom, WorkshopTextLayout.bottomInset)
            }
        }
        .onPreferenceChange(WorkshopTextHeightKey.self) { session.updateTextLayout(height: $0) }
        .foregroundStyle(.primary)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: session.currentResult == nil)
        .islandPopover(isPresented: $showsSettings) {
            WorkshopTextSettings(session: session, source: settingsSource) { showsSettings = false }
        }
        .onChange(of: session.currentResult?.cacheKey) { _, _ in copied = false }
        .onChange(of: session.busy) { _, busy in if busy { copied = false } }
        .task(id: copyRevision) {
            guard copied else { return }
            do { try await Task.sleep(for: .milliseconds(1400)) } catch { return }
            copied = false
        }
    }

    private var readyView: some View {
        HStack(spacing: 12) {
            Text(session.notice.isEmpty ? "选择上方的文字卡片，开始\(session.action.title)" : session.notice)
                .font(.system(size: 13)).foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer(minLength: 0)
            Image(systemName: "arrow.up.right")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(preferences.skin.accent)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, IslandTaskLayout.contentInset)
        .frame(height: WorkshopTextLayout.readyHeight)
        .accessibilityElement(children: .combine)
    }

    private var originalColumn: some View {
        ScrollView {
            Text(original)
                .font(.system(size: 13)).lineSpacing(6)
                .foregroundStyle(.secondary).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 7)
                .background {
                    GeometryReader { geometry in
                        Color.clear.preference(key: WorkshopTextHeightKey.self, value: geometry.size.height)
                    }
                }
        }
        .scrollIndicators(.never)
        .frame(height: contentHeight)
        .id(session.resultID)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("原文")
    }

    private var translatedColumn: some View {
        result
            .accessibilityElement(children: .contain)
            .accessibilityLabel(session.action == .translate ? "译文" : "处理结果")
    }

    private var result: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    resultContent
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Color.clear.frame(height: 1).id("text-result-end")
                        .background {
                            GeometryReader { geometry in
                                Color.clear.preference(key: WorkshopTextBottomKey.self,
                                    value: geometry.frame(in: .named("text-result-viewport")).maxY)
                            }
                        }
                }
                .padding(.bottom, 7)
                .background {
                    GeometryReader { geometry in
                        Color.clear.preference(key: WorkshopTextHeightKey.self, value: geometry.size.height)
                    }
                }
                .id("text-result-start")
            }
            .scrollIndicators(.never)
            .coordinateSpace(name: "text-result-viewport")
            .onPreferenceChange(WorkshopTextBottomKey.self) { followsOutput = $0 <= contentHeight + 54 }
            .onChange(of: session.currentResult?.cacheKey) { _, _ in
                followsOutput = true
                reader.scrollTo("text-result-start", anchor: .top)
            }
            .onChange(of: session.currentResult?.output) { _, _ in
                if session.busy && followsOutput { reader.scrollTo("text-result-end", anchor: .bottom) }
            }
        }
        .frame(height: contentHeight)
    }

    private var footer: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                Menu {
                    if session.action.needsModel {
                        Picker("翻译源", selection: Binding(get: { session.target }, set: { source in
                            if source == "compatible" { settingsSource = source; showsSettings = true }
                            else if source != session.target {
                                session.target = source
                                session.textPreferencesChanged()
                            }
                        })) {
                            Text("灵剪").tag("lingjian")
                            Text("Codex").tag("codex")
                            Text("自定义源").tag("compatible")
                            if ClipboardLocalModel.isAvailable || session.target == "apple" {
                                Text("Apple Intelligence").tag("apple").disabled(!ClipboardLocalModel.isAvailable)
                            }
                        }
                        Divider()
                    }
                    Button(session.action == .translate ? "翻译设置…" : "文本处理设置…") {
                        settingsSource = nil
                        showsSettings = true
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(session.action.needsModel ? sourceTitle : "本机")
                        Image(systemName: "chevron.down").font(.system(size: 7, weight: .medium))
                    }
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .padding(.horizontal, 8).frame(height: 28)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("文本处理来源与设置")
                Rectangle().fill(.primary.opacity(0.10))
                    .frame(width: 1, height: 14).padding(.horizontal, 4)
                    .accessibilityHidden(true)
                Button {
                    if session.busy { session.stop() }
                    else {
                        session.copyResult()
                        copied = true
                        copyRevision = UUID()
                    }
                } label: {
                    Label(session.busy ? "停止" : copied ? "已复制" : "复制",
                          systemImage: session.busy ? "stop.fill" : copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(IslandControlStyle(role: .secondary))
                .environment(\.colorScheme, preferences.skin.scheme)
                .disabled(!session.busy && session.currentResult?.isComplete != true)
                .help(session.busy ? "停止文本处理" : "复制结果")
                .accessibilityLabel(session.busy ? "停止文本处理" : "复制文本处理结果")
            }
            .padding(3)
            .background(.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.primary.opacity(0.09), lineWidth: 0.7) }
        }
        .padding(.top, 9).frame(height: WorkshopTextLayout.footerHeight, alignment: .top)
    }

    private var resultContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let result = session.currentResult {
                if !result.output.isEmpty {
                    WorkshopAnswerView(text: result.output, sources: [], fontSize: 14.5)
                        .contextMenu {
                            Button("复制结果") { session.copyResult() }
                            Button("存为新片段") { session.saveResult() }
                        }
                } else if result.isWorking {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.mini)
                        Text("正在\(session.action.title)…").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                if !result.error.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: "exclamationmark.circle").font(.system(size: 11))
                        Text(result.error).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                        Button("重试") { session.retryResult() }
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(preferences.skin.accent)
                            .buttonStyle(IslandControlStyle())
                    }
                    .foregroundStyle(.secondary)
                }
            }
            if !session.notice.isEmpty { Text(session.notice).font(.system(size: 11)).foregroundStyle(.secondary) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct WorkshopTextSettings: View {
    @ObservedObject var session: IslandAISession
    let close: () -> Void
    @State private var endpoint: String
    @State private var model: String
    @State private var secret = ""
    @State private var instruction: String
    @State private var action: WorkshopTextTransform
    @State private var language: WorkshopTranslationLanguage
    @State private var target: String
    @State private var removesSecret = false
    @State private var error = ""

    init(session: IslandAISession, source: String? = nil, close: @escaping () -> Void) {
        self.session = session
        self.close = close
        _endpoint = State(initialValue: session.endpoint)
        _model = State(initialValue: session.model)
        _instruction = State(initialValue: session.instruction)
        _action = State(initialValue: session.action)
        _language = State(initialValue: session.translationLanguage)
        _target = State(initialValue: source ?? session.target)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(session.usesModelTask ? "任务模型" : "文本处理").font(.system(size: 14, weight: .medium))
                Spacer()
                Button("完成") { save() }.buttonStyle(IslandControlStyle(role: .primary))
            }
            IslandBoundedScroll(maximumHeight: IslandTaskLayout.popoverHeightLimit - 80) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(spacing: 12) {
                        if !session.usesModelTask { Picker("默认动作", selection: $action) {
                            ForEach(WorkshopTextTransform.allCases) { action in Text(action.title).tag(action) }
                        }
                        if action == .translate {
                            Picker("目标语言", selection: $language) {
                                ForEach(WorkshopTranslationLanguage.allCases) { language in
                                    Text(language.title).tag(language)
                                }
                            }
                        }
                        }
                        Picker("默认来源", selection: $target) {
                            Text("灵剪").tag("lingjian")
                            Text("Codex").tag("codex")
                            Text("自定义源").tag("compatible")
                            if ClipboardLocalModel.isAvailable || target == "apple" {
                                Text("Apple Intelligence").tag("apple").disabled(!ClipboardLocalModel.isAvailable)
                            }
                        }
                    }
                    .padding(12).background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
                    if target == "compatible" {
                        TextField("完整 chat/completions 地址", text: $endpoint)
                        TextField("模型名称", text: $model)
                        SecureField("API Key，留空保留已存密钥", text: $secret)
                        HStack {
                            Text("密钥按接口地址保存在系统钥匙串").font(.system(size: 10)).foregroundStyle(.secondary)
                            Spacer()
                            Button(removesSecret ? "取消移除" : "移除密钥") {
                                removesSecret.toggle()
                                if removesSecret { secret = "" }
                            }.buttonStyle(IslandControlStyle())
                        }
                    }
                    if target == "codex" {
                        Text("使用本机 Codex 已登录账号调用模型服务")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    if action == .custom && !session.usesModelTask {
                        TextField("处理要求", text: $instruction, axis: .vertical).lineLimit(2...4)
                    }
                    if !error.isEmpty { Text(error).font(.system(size: 10)).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.system(size: 11.5)).textFieldStyle(.roundedBorder)
        .islandPopoverSurface(width: 360)
        .onChange(of: endpoint) { _, _ in
            secret = ""; error = ""; removesSecret = false
        }
    }

    private func save() {
        do {
            guard session.usesModelTask || instruction.count <= 500 && (action != .custom || !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) else {
                throw WorkshopError.invalid("请填写 500 字以内的处理要求。")
            }
            if target == "compatible" {
                let address = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
                let modelName = model.trimmingCharacters(in: .whitespacesAndNewlines)
                _ = try WorkshopModelConfiguration.compatibleURL(endpoint: address, model: modelName)
                if !secret.isEmpty || removesSecret { try WorkshopModelKeychain.save(secret, endpoint: address) }
                session.endpoint = address
                session.model = modelName
            }
            session.instruction = instruction
            session.target = target
            session.action = action
            session.translationLanguage = language
            session.textPreferencesChanged()
            secret = ""
            close()
        } catch { self.error = error.localizedDescription }
    }
}

private struct WorkshopTextBottomKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct WorkshopTextHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
