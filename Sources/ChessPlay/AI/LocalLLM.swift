import Foundation

/// The local AI settings, kept in UserDefaults. No secrets: the server runs on this Mac.
enum AISettings {
    static let serverKey = "ai.serverURL"
    static let modelKey = "ai.model"

    static let defaultServer = "http://localhost:1234"
    /// Ports tried by Detect: LM Studio, Ollama, llama.cpp.
    static let knownServers = ["http://localhost:1234", "http://localhost:11434", "http://localhost:8080"]
    /// The review prompts are small, so 8K tokens of context is enough; 16K is what Load asks for.
    static let minimumContext = 8_192
    static let loadContext = 16_384

    static var serverURL: String { UserDefaults.standard.string(forKey: serverKey) ?? defaultServer }
    static var model: String { UserDefaults.standard.string(forKey: modelKey) ?? "" }
}

/// A chat model the server offers.
struct LLMModel: Identifiable, Hashable {
    let id: String
    let name: String
    /// e.g. "12B · 4bit"
    let detail: String
    /// Context the loaded model runs with (LM Studio only); nil when not loaded or unknown.
    let loadedContext: Int?
    let isLoaded: Bool
    let maxContext: Int?
    /// LM Studio's ids for the loaded copies, so Reload can unload them first.
    var instanceIDs: [String] = []
}

/// What Detect / Refresh found.
struct LLMServerInfo: Equatable {
    enum Kind: Equatable { case lmStudio, other }
    let url: String
    let kind: Kind
    let models: [LLMModel]

    var name: String {
        switch kind {
        case .lmStudio: "LM Studio"
        case .other: url.contains(":11434") ? "Ollama" : "Local server"
        }
    }
}

enum LLMError: LocalizedError {
    case badURL(String)
    case notRunning(String)
    case http(Int, String)
    case emptyReply

    var errorDescription: String? {
        switch self {
        case .badURL(let s): "“\(s)” is not a valid server address."
        case .notRunning(let s): "No AI server at \(s). Start your local AI app and try again."
        case .http(let code, let msg): msg.isEmpty ? "The server answered with error \(code)." : "The server says: \(msg)"
        case .emptyReply: "The model sent an empty answer."
        }
    }
}

/// Pieces of a streamed answer.
enum ChatEvent {
    /// The model is thinking (its thoughts are not shown).
    case thinking
    case text(String)
    /// The answer is complete. `tokens` comes from the server's usage report when it sends one.
    case done(tokens: Int?)
}

/// Talks to a local OpenAI-compatible server (LM Studio, Ollama, llama.cpp).
struct LocalLLMClient {
    let base: URL

    init(server: String) throws {
        var s = server.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        if s.hasSuffix("/v1") { s.removeLast(3) }
        if !s.contains("://") { s = "http://" + s }
        guard let url = URL(string: s), url.host != nil else { throw LLMError.badURL(server) }
        base = url
    }

    var address: String { base.absoluteString }

    /// The saved server first, then the usual ports. Returns the first that answers.
    static func detect(saved: String) async -> LLMServerInfo? {
        var tried: [String] = []
        for s in [saved] + AISettings.knownServers where !tried.contains(s) {
            tried.append(s)
            if let c = try? LocalLLMClient(server: s), let info = try? await c.info(timeout: 2) { return info }
        }
        return nil
    }

    /// The server's chat models. Uses LM Studio's own API when it's there (it tells which models
    /// are chat models and which are loaded, with their context); otherwise `/v1/models`.
    func info(timeout: TimeInterval = 5) async throws -> LLMServerInfo {
        if let models = try? await lmStudioModels(timeout: timeout) {
            return LLMServerInfo(url: address, kind: .lmStudio, models: models)
        }
        let json = try await getJSON("/v1/models", timeout: timeout)
        let ids = (json["data"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
            .filter { !$0.localizedCaseInsensitiveContains("embed") }
        return LLMServerInfo(url: address, kind: .other, models: ids.map {
            LLMModel(id: $0, name: $0, detail: "", loadedContext: nil, isLoaded: false, maxContext: nil)
        })
    }

    private func lmStudioModels(timeout: TimeInterval) async throws -> [LLMModel] {
        let json = try await getJSON("/api/v1/models", timeout: timeout)
        guard let list = json["models"] as? [[String: Any]] else { throw LLMError.emptyReply }
        return list.compactMap { m in
            guard (m["type"] as? String) == "llm", let key = m["key"] as? String else { return nil }
            let instances = m["loaded_instances"] as? [[String: Any]] ?? []
            let ctx = instances.compactMap { ($0["config"] as? [String: Any])?["context_length"] as? Int }.max()
            let quant = (m["quantization"] as? [String: Any])?["name"] as? String
            let detail = [m["params_string"] as? String, quant].compactMap { $0 }.joined(separator: " · ")
            return LLMModel(id: key, name: m["display_name"] as? String ?? key, detail: detail,
                            loadedContext: ctx, isLoaded: !instances.isEmpty, maxContext: m["max_context_length"] as? Int,
                            instanceIDs: instances.compactMap { $0["id"] as? String })
        }
    }

    /// Asks LM Studio to load `model` with a 16K context, unloading any copy already loaded
    /// (otherwise it would keep both). Takes a while for big models.
    func load(model: String, replacing instances: [String] = []) async throws {
        for id in instances {
            var req = URLRequest(url: base.appending(path: "/api/v1/models/unload"), timeoutInterval: 60)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: ["instance_id": id])
            let (data, resp) = try await send(req)
            try check(resp, data)
        }
        var req = URLRequest(url: base.appending(path: "/api/v1/models/load"), timeoutInterval: 300)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["model": model, "context_length": AISettings.loadContext])
        let (data, resp) = try await send(req)
        try check(resp, data)
    }

    /// Streams the answer to one prompt. Thinking text is never passed on, only `.thinking`.
    /// With `schema`, the server is asked to keep the answer to that JSON schema (structured
    /// output); a server that doesn't support it gets the request again without it.
    func chat(model: String, system: String?, user: String, maxTokens: Int = 600,
              thinking: Bool, schema: String? = nil) -> AsyncThrowingStream<ChatEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await stream(model: model, system: system, user: user, maxTokens: maxTokens,
                                     thinking: thinking, allowReasoningOption: true, schema: schema, into: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func stream(model: String, system: String?, user: String, maxTokens: Int, thinking: Bool,
                        allowReasoningOption: Bool, schema: String?,
                        into out: AsyncThrowingStream<ChatEvent, Error>.Continuation) async throws {
        var messages: [[String: String]] = []
        if let system { messages.append(["role": "system", "content": system]) }
        messages.append(["role": "user", "content": user])
        var body: [String: Any] = ["model": model, "stream": true, "max_tokens": maxTokens, "messages": messages,
                                   "stream_options": ["include_usage": true]]
        // Thinking models (Gemma 4, Qwen 3…) think first by default; "none" skips that, which
        // is much faster and fine for explaining facts we already give them.
        if !thinking && allowReasoningOption { body["reasoning_effort"] = "none" }

        var req = URLRequest(url: base.appending(path: "/v1/chat/completions"), timeoutInterval: 180)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var data = try JSONSerialization.data(withJSONObject: body)
        // The schema goes in as written, keeping its key order (JSONSerialization wouldn't).
        if let schema, data.last == UInt8(ascii: "}") {
            data.removeLast()
            data.append(Data(#","response_format":{"type":"json_schema","json_schema":{"name":"answer","strict":true,"schema":"#.utf8))
            data.append(Data(schema.utf8))
            data.append(Data("}}}".utf8))
        }
        req.httpBody = data

        let bytes: URLSession.AsyncBytes, resp: URLResponse
        do { (bytes, resp) = try await URLSession.shared.bytes(for: req) }
        catch let e as URLError where e.code != .cancelled { throw LLMError.notRunning(address) }
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            var data = Data()
            for try await b in bytes { data.append(b) }
            // A server that doesn't know the option: try once more without it.
            if allowReasoningOption, body["reasoning_effort"] != nil, http.statusCode == 400 {
                return try await stream(model: model, system: system, user: user, maxTokens: maxTokens,
                                        thinking: thinking, allowReasoningOption: false, schema: schema, into: out)
            }
            if schema != nil, http.statusCode == 400 {
                return try await stream(model: model, system: system, user: user, maxTokens: maxTokens,
                                        thinking: thinking, allowReasoningOption: allowReasoningOption, schema: nil, into: out)
            }
            throw LLMError.http(http.statusCode, Self.errorMessage(data))
        }

        var inThinkTag = false
        var tokens: Int?
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let json = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any] else { continue }
            if let usage = json["usage"] as? [String: Any], let n = usage["completion_tokens"] as? Int {
                // Count only the answer, not the hidden thinking.
                let thought = (usage["completion_tokens_details"] as? [String: Any])?["reasoning_tokens"] as? Int ?? 0
                tokens = n - thought
            }
            guard let delta = (json["choices"] as? [[String: Any]])?.first?["delta"] as? [String: Any] else { continue }
            if let r = delta["reasoning_content"] as? String ?? delta["reasoning"] as? String, !r.isEmpty {
                out.yield(.thinking)
            }
            guard var text = delta["content"] as? String, !text.isEmpty else { continue }
            // Some servers put the thinking inside <think>…</think> in the answer itself.
            var visible = ""
            while !text.isEmpty {
                if inThinkTag {
                    if let end = text.range(of: "</think>") { inThinkTag = false; text = String(text[end.upperBound...]) }
                    else { text = "" }
                } else if let start = text.range(of: "<think>") {
                    visible += text[..<start.lowerBound]; inThinkTag = true; text = String(text[start.upperBound...])
                } else {
                    visible += text; text = ""
                }
            }
            if inThinkTag { out.yield(.thinking) }
            if !visible.isEmpty { out.yield(.text(visible)) }
        }
        out.yield(.done(tokens: tokens))
    }

    // MARK: HTTP helpers

    private func getJSON(_ path: String, timeout: TimeInterval) async throws -> [String: Any] {
        let (data, resp) = try await send(URLRequest(url: base.appending(path: path), timeoutInterval: timeout))
        try check(resp, data)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw LLMError.emptyReply }
        return json
    }

    private func send(_ req: URLRequest) async throws -> (Data, URLResponse) {
        do { return try await URLSession.shared.data(for: req) }
        catch let e as URLError where e.code != .cancelled { throw LLMError.notRunning(address) }
    }

    private func check(_ resp: URLResponse, _ data: Data) throws {
        guard let http = resp as? HTTPURLResponse, http.statusCode != 200 else { return }
        throw LLMError.http(http.statusCode, Self.errorMessage(data))
    }

    /// The `error` text from an OpenAI-style or LM Studio error body.
    private static func errorMessage(_ data: Data) -> String {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return String(data: data, encoding: .utf8)?.prefix(200).description ?? ""
        }
        if let e = json["error"] as? [String: Any], let m = e["message"] as? String { return m }
        if let m = json["error"] as? String { return m }
        return ""
    }
}
