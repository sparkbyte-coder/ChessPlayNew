import SwiftUI

/// Settings (⌘,): the local AI that will explain game reviews.
struct SettingsView: View {
    @StateObject private var model = AISettingsModel()

    var body: some View {
        TabView {
            AISettingsPane(model: model)
                .tabItem { Label("AI", systemImage: "sparkles") }
            PieceLookPane()
                .tabItem { Label("Pieces", systemImage: "checkerboard.rectangle") }
        }
        .frame(width: 540)
    }
}

/// State and actions behind the AI settings pane.
@MainActor
final class AISettingsModel: ObservableObject {
    enum Status: Equatable { case unknown, checking, found(LLMServerInfo), failed(String) }
    enum TestState: Equatable {
        case idle
        case running(thinking: Bool, text: String)
        case done(text: String, seconds: Double, tokensPerSecond: Double?)
        case failed(String)
    }

    @Published var server: String = AISettings.serverURL {
        didSet { UserDefaults.standard.set(server, forKey: AISettings.serverKey) }
    }
    @Published var chosenModel: String = AISettings.model {
        didSet { UserDefaults.standard.set(chosenModel, forKey: AISettings.modelKey); test = .idle }
    }
    @Published var thinking: Bool = AISettings.thinking {
        didSet { UserDefaults.standard.set(thinking, forKey: AISettings.thinkingKey) }
    }
    @Published private(set) var status: Status = .unknown
    @Published private(set) var loading = false
    @Published private(set) var loadError: String?
    @Published private(set) var test: TestState = .idle
    private var testTask: Task<Void, Never>?

    var info: LLMServerInfo? { if case .found(let i) = status { i } else { nil } }
    var selected: LLMModel? { info?.models.first { $0.id == chosenModel } }

    /// Checks the server in the box; when it's the first time (or it doesn't answer), looks on the usual ports.
    func refresh(detectIfNeeded: Bool = true) async {
        status = .checking
        if let c = try? LocalLLMClient(server: server), let i = try? await c.info() {
            found(i)
        } else if detectIfNeeded, let i = await LocalLLMClient.detect(saved: server) {
            found(i)
        } else {
            do { _ = try LocalLLMClient(server: server); status = .failed(LLMError.notRunning(server).localizedDescription) }
            catch { status = .failed(error.localizedDescription) }
        }
    }

    func detect() async {
        status = .checking
        if let i = await LocalLLMClient.detect(saved: server) { found(i) }
        else { status = .failed("No AI server found on this Mac. In LM Studio, open the Developer tab and start the server, then press Detect again.") }
    }

    private func found(_ i: LLMServerInfo) {
        server = i.url
        status = .found(i)
        // Keep the saved model if the server has it; otherwise pick a loaded one, else the first.
        if !i.models.contains(where: { $0.id == chosenModel }) {
            chosenModel = (i.models.first(where: \.isLoaded) ?? i.models.first)?.id ?? ""
        }
    }

    func loadSelected() async {
        guard let m = selected, let c = try? LocalLLMClient(server: server) else { return }
        loading = true
        loadError = nil
        do { try await c.load(model: m.id, replacing: m.instanceIDs) } catch { loadError = error.localizedDescription }
        loading = false
        await refresh(detectIfNeeded: false)
    }

    func runTest() {
        testTask?.cancel()
        guard let c = try? LocalLLMClient(server: server), !chosenModel.isEmpty else { return }
        test = .running(thinking: false, text: "")
        let stream = c.chat(model: chosenModel,
                            system: "You are a friendly chess coach.",
                            user: "In one short sentence: what is the most important idea in the opening?",
                            maxTokens: thinking ? 1500 : 120, thinking: thinking)
        testTask = Task {
            let start = Date()
            var text = "", firstText: Date?
            do {
                for try await event in stream {
                    switch event {
                    case .thinking:
                        if text.isEmpty { test = .running(thinking: true, text: "") }
                    case .text(let t):
                        if firstText == nil { firstText = Date() }
                        text += t
                        test = .running(thinking: false, text: text)
                    case .done(let tokens):
                        let secs = Date().timeIntervalSince(start)
                        let writing = firstText.map { Date().timeIntervalSince($0) } ?? 0
                        let tps = tokens.flatMap { n in writing > 0.2 ? Double(n) / writing : nil }
                        let reply = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        test = reply.isEmpty ? .failed(LLMError.emptyReply.localizedDescription)
                                             : .done(text: reply, seconds: secs, tokensPerSecond: tps)
                    }
                }
            } catch is CancellationError {
            } catch {
                test = .failed(error.localizedDescription)
            }
        }
    }
}

struct AISettingsPane: View {
    @ObservedObject var model: AISettingsModel

    var body: some View {
        Form {
            Section {
                HStack(spacing: 8) {
                    TextField("Server", text: $model.server, prompt: Text(AISettings.defaultServer))
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { Task { await model.refresh(detectIfNeeded: false) } }
                    Button("Detect") { Task { await model.detect() } }
                        .help("Look for LM Studio (1234), Ollama (11434) or llama.cpp (8080) on this Mac")
                }
                serverStatus
            } header: {
                Text("Local AI server")
            } footer: {
                Text("The AI runs on this Mac. Nothing about your games leaves it.")
                    .foregroundStyle(.secondary)
            }

            if let info = model.info {
                Section("Model") {
                    if info.models.isEmpty {
                        Text("The server has no chat models. Download one in LM Studio (e.g. Gemma 4 12B).")
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Model", selection: $model.chosenModel) {
                            ForEach(info.models) { m in
                                Text(m.detail.isEmpty ? m.name : "\(m.name)  (\(m.detail))").tag(m.id)
                            }
                        }
                        if let m = model.selected { contextRow(m, kind: info.kind) }
                    }
                    Toggle(isOn: $model.thinking) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Let the model think before answering")
                            Text("Slower. Off is usually fine: Stockfish has already found the moves; the AI explains them.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Test") {
                    HStack {
                        Button("Test connection") { model.runTest() }
                            .disabled(model.chosenModel.isEmpty || isTesting)
                        if isTesting { ProgressView().controlSize(.small) }
                        Spacer()
                    }
                    testResult
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .task { await model.refresh() }
    }

    private var isTesting: Bool { if case .running = model.test { true } else { false } }

    @ViewBuilder private var serverStatus: some View {
        switch model.status {
        case .unknown, .checking:
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Checking…").foregroundStyle(.secondary) }
        case .found(let info):
            Label("\(info.name) is running · \(info.models.count) chat model\(info.models.count == 1 ? "" : "s")",
                  systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failed(let message):
            Label(message, systemImage: "xmark.octagon.fill")
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func contextRow(_ m: LLMModel, kind: LLMServerInfo.Kind) -> some View {
        let enough = (m.loadedContext ?? 0) >= AISettings.minimumContext
        VStack(alignment: .leading, spacing: 6) {
            switch (kind, m.isLoaded, m.loadedContext) {
            case (.lmStudio, true, let ctx?) where enough:
                Label("Loaded · context \(ctx.formatted()) tokens (enough)", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            case (.lmStudio, true, let ctx?):
                Label("Loaded with only \(ctx.formatted()) tokens of context. Reviews need at least \(AISettings.minimumContext.formatted()).",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                loadButton("Reload with 16K context")
            case (.lmStudio, _, _):
                Label("Not loaded. LM Studio loads it on first use, or load it now.", systemImage: "moon.zzz")
                    .foregroundStyle(.secondary)
                loadButton("Load with 16K context")
            default:
                Label("Context size unknown for this server. Make sure the model runs with at least 8K tokens.",
                      systemImage: "info.circle")
                    .foregroundStyle(.secondary)
            }
            if let e = model.loadError {
                Text(e).font(.caption).foregroundStyle(.red)
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func loadButton(_ title: String) -> some View {
        HStack(spacing: 6) {
            Button(title) { Task { await model.loadSelected() } }
                .disabled(model.loading)
            if model.loading {
                ProgressView().controlSize(.small)
                Text("Loading… this can take a minute").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var testResult: some View {
        switch model.test {
        case .idle:
            EmptyView()
        case .running(let thinking, let text):
            Text(text.isEmpty ? (thinking ? "Thinking…" : "Waiting for the model…") : text)
                .foregroundStyle(text.isEmpty ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true)
        case .done(let text, let seconds, let tps):
            VStack(alignment: .leading, spacing: 4) {
                Text(text).fixedSize(horizontal: false, vertical: true)
                Text(String(format: "Answered in %.1f s", seconds) + (tps.map { String(format: " · %.0f tokens/s", $0) } ?? ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .failed(let message):
            Label(message, systemImage: "xmark.octagon.fill")
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Piece look: sharpness (contrast) and shadow, applied live to the board.
struct PieceLookPane: View {
    @AppStorage(GameAssets.sharpnessKey) private var sharpness: Double = GameAssets.defaultSharpness
    @AppStorage(GameAssets.shadowKey) private var shadow: Double = GameAssets.defaultShadow

    var body: some View {
        Form {
            Section("Piece look") {
                row("Sharpness", value: $sharpness, note: "0 = soft ivory and charcoal, 100 = pure white and black. Default 40.")
                row("Shadow", value: $shadow, note: "0 = no shadow, 100 = darkest. Default 43.")
                Button("Restore Defaults") { sharpness = GameAssets.defaultSharpness; shadow = GameAssets.defaultShadow }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
    }

    private func row(_ title: String, value: Binding<Double>, note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Slider(value: value, in: 0...100, step: 1)
                Text("\(Int(value.wrappedValue))")
                    .monospacedDigit()
                    .frame(width: 36, alignment: .trailing)
                    .font(.body.bold())
            }
            Text(note).font(.caption).foregroundStyle(.secondary)
        }
    }
}
