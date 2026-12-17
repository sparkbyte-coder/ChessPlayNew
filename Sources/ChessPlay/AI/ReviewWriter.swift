import Foundation
import ChessCore

/// The AI's explanation of a review for one side and level: a note per key moment and a summary.
struct AIExplanation: Codable, Equatable {
    let side: Side
    let level: ReviewLevel
    var model: String
    /// Note per key moment, keyed by the move's ply (as text, for JSON).
    var notes: [String: String] = [:]
    var summary: String?
    /// All notes and the summary are written.
    var complete = false

    func note(_ ply: Int) -> String? { notes[String(ply)] }
}

/// The AI's move-by-move review for one side and level, written chapter by chapter.
struct AIWalkthrough: Codable, Equatable {
    let side: Side
    let level: ReviewLevel
    var model: String
    /// Overview per chapter (keyed by chapter index, as text for JSON).
    var overviews: [String: String] = [:]
    /// Comment per move (keyed by ply).
    var notes: [String: String] = [:]
    /// Boards the AI chose to show (keyed by ply).
    var boards: [String: MoveBoard] = [:]
    /// The opening's name, when the AI gave one (the app's own list comes first).
    var opening: String?
    /// Chapters fully written.
    var doneChapters: Set<Int> = []
    var complete = false

    func note(_ ply: Int) -> String? { notes[String(ply)] }
    func overview(_ chapter: Int) -> String? { overviews[String(chapter)] }
    func board(_ ply: Int) -> MoveBoard? { boards[String(ply)] }
}

/// Asks the local AI to explain the key moments one by one, then to sum up. Stockfish's facts
/// go in a fact card per moment (ReviewPrompts); the text streams into `explanation`.
@MainActor
final class ReviewWriter: ObservableObject {
    enum State: Equatable {
        case idle
        /// Writing the note for this ply, or the summary (nil).
        case writing(ply: Int?, thinking: Bool)
        /// Writing the move-by-move review: chapter `index` of `count`.
        case writingChapter(index: Int, count: Int, thinking: Bool)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    /// What's written so far for the selected game, side and level.
    @Published private(set) var explanation: AIExplanation?
    /// The move-by-move review written so far for the selection.
    @Published private(set) var walkthrough: AIWalkthrough?
    /// The move the move-by-move review is writing about now (the board follows it).
    @Published private(set) var writingPly: Int?
    private var selection = ""
    private var key = ""
    private var task: Task<Void, Never>?

    var isWriting: Bool {
        switch state {
        case .writing, .writingChapter: true
        default: false
        }
    }

    /// Shows the saved explanation (if any) for this game, side and level.
    func select(key: String, side: Side, level: ReviewLevel) {
        let id = "\(key)|\(side)|\(level)"
        guard id != selection else { return }
        stop()
        selection = id
        self.key = key
        explanation = ReviewStore.loadExplanation(key: key, side: side, level: level)
        walkthrough = ReviewStore.loadWalkthrough(key: key, side: side, level: level)
        state = .idle
    }

    /// Forgets the text shown (its files were deleted because the Stockfish review was redone).
    func reset() {
        stop()
        explanation = nil
        walkthrough = nil
        state = .idle
    }

    /// Self-test only: show this walkthrough.
    func showForSelfTest(_ w: AIWalkthrough) { walkthrough = w }

    func stop() {
        task?.cancel()
        task = nil
        writingPly = nil
        if isWriting { state = .idle }
    }

    /// Writes whatever is missing: notes for moments without one, then the summary.
    /// `fresh` starts over.
    func explain(review: GameReview, game: Game, side: Side, level: ReviewLevel, fresh: Bool = false) {
        stop()
        // Thinking stays off: Stockfish has found the moves, the AI only explains the facts it is
        // given, and thinking would use up the answer length and make reviews many times slower.
        let thinking = false
        let moments = review.keyMoments(for: side, level: level)
        let system = ReviewPrompts.system(level: level)
        let key = self.key
        state = .writing(ply: moments.first?.ply, thinking: false)

        task = Task {
            do {
                let (client, model) = try await Self.server()
                if fresh || explanation == nil || explanation?.model != model {
                    explanation = AIExplanation(side: side, level: level, model: model)
                }
                for m in moments where explanation?.note(m.ply) == nil {
                    let card = ReviewPrompts.card(for: m, game: game, level: level)
                    state = .writing(ply: m.ply, thinking: false)
                    let text = try await stream(client, model: model, system: system, user: card.text,
                                                maxTokens: ReviewPrompts.maxTokens(level), thinking: thinking) { [weak self] partial in
                        self?.explanation?.notes[String(m.ply)] = partial
                    }
                    explanation?.notes[String(m.ply)] = text
                    if let e = explanation { ReviewStore.saveExplanation(e, key: key) }
                }
                if explanation?.summary == nil {
                    state = .writing(ply: nil, thinking: false)
                    let prompt = ReviewPrompts.summary(review: review, game: game, side: side, level: level, moments: moments)
                    let text = try await stream(client, model: model, system: system, user: prompt,
                                                maxTokens: 400, thinking: thinking) { [weak self] partial in
                        self?.explanation?.summary = partial
                    }
                    explanation?.summary = text
                }
                explanation?.complete = true
                if let e = explanation { ReviewStore.saveExplanation(e, key: key) }
                state = .idle
            } catch is CancellationError {
                dropUnfinished(moments)
            } catch {
                dropUnfinished(moments)
                state = .failed(error.localizedDescription)
            }
        }
    }

    /// Writes the move-by-move review, chapter by chapter, skipping chapters already written.
    /// The comments stream in as the model writes them. `fresh` starts over.
    func walk(review: GameReview, game: Game, side: Side, level: ReviewLevel, fresh: Bool = false) {
        stop()
        let thinking = false   // see explain()
        let chapters = ReviewPrompts.chapters(review: review, game: game, level: level)
        let opening = OpeningNames.classify(game)
        let system = ReviewPrompts.walkSystem(level: level)
        let key = self.key
        state = .writingChapter(index: 0, count: chapters.count, thinking: false)

        task = Task {
            do {
                let (client, model) = try await Self.server()
                if fresh || walkthrough == nil || walkthrough?.model != model {
                    walkthrough = AIWalkthrough(side: side, level: level, model: model)
                }
                for ch in chapters where walkthrough?.doneChapters.contains(ch.index) != true {
                    state = .writingChapter(index: ch.index, count: chapters.count, thinking: false)
                    writingPly = ch.plies.lowerBound
                    let card = ReviewPrompts.chapterCard(ch, review: review, game: game, side: side, level: level,
                                                         opening: opening?.opening)
                    let tokens = ReviewPrompts.chapterMaxTokens(ch, review: review, level: level)
                    let text = try await stream(client, model: model, system: system, user: card.text,
                                                maxTokens: tokens, thinking: thinking,
                                                schema: ReviewPrompts.chapterSchema(ch, game: game)) { [weak self] partial in
                        self?.fillChapter(ch, from: partial, review: review, game: game, level: level)
                    }
                    fillChapter(ch, from: text, review: review, game: game, level: level)
                    // Then each error in depth, replacing its short comment.
                    for ply in ch.plies {
                        guard let m = review.moves[safe: ply], ReviewPrompts.needsDepth(m, side: side) else { continue }
                        writingPly = ply
                        let card = ReviewPrompts.errorCard(m, review: review, game: game, side: side, level: level)
                        let turning = ReviewPrompts.isTurningPoint(m)
                        let note = try await stream(client, model: model, system: system, user: card.text,
                                                    maxTokens: ReviewPrompts.errorMaxTokens(level, turning: turning), thinking: thinking,
                                                    schema: ReviewPrompts.errorSchema(board: turning)) { [weak self] partial in
                            self?.fillError(m, from: partial, game: game, level: level, final: false)
                        }
                        fillError(m, from: note, game: game, level: level, final: true)
                    }
                    walkthrough?.doneChapters.insert(ch.index)
                    if let w = walkthrough { ReviewStore.saveWalkthrough(w, key: key) }
                }
                walkthrough?.complete = true
                if let w = walkthrough { ReviewStore.saveWalkthrough(w, key: key) }
                writingPly = nil
                state = .idle
            } catch {
                // A chapter cut off by Stop or an error is removed, so the next run writes it again.
                if case .writingChapter(let index, _, _) = state, let ch = chapters[safe: index],
                   walkthrough?.doneChapters.contains(index) != true {
                    walkthrough?.overviews[String(index)] = nil
                    for ply in ch.plies { walkthrough?.notes[String(ply)] = nil }
                }
                if let w = walkthrough { ReviewStore.saveWalkthrough(w, key: key) }
                writingPly = nil
                state = error is CancellationError ? .idle : .failed(error.localizedDescription)
            }
        }
    }

    private func fillChapter(_ ch: ReviewPrompts.Chapter, from text: String, review: GameReview, game: Game, level: ReviewLevel) {
        // JSON (structured output); a server without it may still answer in the old line format.
        let overview: String, notes: [Int: String]
        if let a = ReviewPrompts.parseChapterJSON(text, chapter: ch, review: review, game: game, level: level) {
            (overview, notes) = (a.overview, a.notes)
            for (ply, b) in a.boards { walkthrough?.boards[String(ply)] = b }
            if let o = a.opening { walkthrough?.opening = o }
        } else {
            (overview, notes) = ReviewPrompts.parseChapter(text, chapter: ch, game: game)
        }
        if !overview.isEmpty { walkthrough?.overviews[String(ch.index)] = overview }
        for (ply, note) in notes { walkthrough?.notes[String(ply)] = note }
        if let last = notes.keys.max(), isWriting, last > (writingPly ?? -1) { writingPly = last }
    }

    /// An error's in-depth note replaces the short one from the part, with its board.
    private func fillError(_ m: MoveReview, from text: String, game: Game, level: ReviewLevel, final: Bool) {
        let key = String(m.ply)
        if let a = ReviewPrompts.parseErrorJSON(text, move: m, game: game, level: level) {
            if a.comment.count > 20 || (final && !a.comment.isEmpty) { walkthrough?.notes[key] = a.comment }
            if let b = a.board { walkthrough?.boards[key] = b }
            else if final, a.comment.count > 20 { walkthrough?.boards[key] = nil }
        } else {
            let p = ReviewPrompts.parseErrorNote(text)
            if p.count > 20 || (final && !p.isEmpty) { walkthrough?.notes[key] = p }
        }
    }

    /// The saved server and model. If none is saved yet (Settings never opened), finds the
    /// server on the usual ports, takes its loaded model (or the first), and saves both.
    static func server() async throws -> (LocalLLMClient, String) {
        let saved = AISettings.model
        if !saved.isEmpty { return (try LocalLLMClient(server: AISettings.serverURL), saved) }
        guard let info = await LocalLLMClient.detect(saved: AISettings.serverURL) else {
            throw LLMError.notRunning(AISettings.serverURL)
        }
        guard let model = info.models.first(where: \.isLoaded) ?? info.models.first else {
            throw LLMError.http(0, "\(info.name) has no chat model. Download one (e.g. Gemma 4 12B), then try again.")
        }
        UserDefaults.standard.set(info.url, forKey: AISettings.serverKey)
        UserDefaults.standard.set(model.id, forKey: AISettings.modelKey)
        return (try LocalLLMClient(server: info.url), model.id)
    }

    /// A note cut off by Stop or an error is removed, so the next run writes it again.
    private func dropUnfinished(_ moments: [MoveReview]) {
        if case .writing(let ply, _) = state {
            if let ply { explanation?.notes[String(ply)] = nil } else { explanation?.summary = nil }
        }
        if let e = explanation { ReviewStore.saveExplanation(e, key: key) }
        if isWriting { state = .idle }
    }

    /// Streams one answer, passing the text so far to `partial`; returns the whole text.
    private func stream(_ client: LocalLLMClient, model: String, system: String, user: String, maxTokens: Int,
                        thinking: Bool, schema: String? = nil, partial: (String) -> Void) async throws -> String {
        var text = ""
        for try await event in client.chat(model: model, system: system, user: user, maxTokens: maxTokens,
                                           thinking: thinking, schema: schema) {
            try Task.checkCancellation()
            switch event {
            case .thinking:
                if text.isEmpty { setThinking(true) }
            case .text(let t):
                if text.isEmpty { setThinking(false) }
                text += t
                partial(text.trimmingCharacters(in: .whitespacesAndNewlines))
            case .done:
                break
            }
        }
        try Task.checkCancellation()
        let out = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if out.isEmpty { throw LLMError.emptyReply }
        return out
    }

    private func setThinking(_ on: Bool) {
        switch state {
        case .writing(let ply, let t) where t != on: state = .writing(ply: ply, thinking: on)
        case .writingChapter(let i, let n, let t) where t != on: state = .writingChapter(index: i, count: n, thinking: on)
        default: break
        }
    }

    /// The whole review as Markdown, for Copy / Save.
    static func markdown(review: GameReview, game: Game, side: Side, level: ReviewLevel, explanation: AIExplanation?,
                         walkthrough: AIWalkthrough? = nil) -> String {
        let me = side == .white ? "White" : "Black"
        let white = game.tags["White"] ?? "White", black = game.tags["Black"] ?? "Black"
        var out = ["# Game review: \(white) – \(black)", ""]
        if let r = game.recordedResult ?? (game.result.isOver ? game.result.pgn : nil) { out.append("Result: \(r)  ") }
        out.append("Reviewing \(me) · \(level.title) level  ")
        let acc = [Side.white, .black].compactMap { s in review.accuracy(for: s).map { "\(s == .white ? "White" : "Black") \(Int($0.rounded()))%" } }
        out.append("Accuracy: " + acc.joined(separator: " · "))
        if let s = explanation?.summary {
            let parsed = ReviewPrompts.parseSummary(s)
            out += ["", "## Summary", "", parsed.summary]
            if !parsed.practise.isEmpty { out += ["", "**What to practise**", ""] + parsed.practise.map { "- " + $0 } }
        }
        let moments = review.keyMoments(for: side, level: level)
        if !moments.isEmpty { out += ["", "## Key moments"] }
        for m in moments {
            let pos = game.positions[m.ply]
            out += ["", "### \(ReviewPrompts.numbered([m.san + m.verdict.symbol], from: pos)) — \(m.verdict.title)"]
            if let b = m.best { out.append("Better: \(ReviewPrompts.numbered(Array(b.sans.prefix(4)), from: pos))  ") }
            if let note = explanation?.note(m.ply) {
                let p = ReviewPrompts.parseNote(note)
                out += ["", p.why]
                if !p.better.isEmpty { out += ["", "**Better:** " + p.better] }
                if !p.tip.isEmpty { out += ["", "**Next time:** " + p.tip] }
            }
        }
        if let w = walkthrough, !w.notes.isEmpty {
            out += ["", "## Move by move"]
            for ch in ReviewPrompts.chapters(review: review, game: game, level: level) {
                guard w.overview(ch.index) != nil || ch.plies.contains(where: { w.note($0) != nil }) else { continue }
                out += ["", "### \(ch.title)"]
                if let o = w.overview(ch.index) { out += ["", "*\(o)*"] }
                out.append("")
                for ply in ch.plies {
                    if let n = w.note(ply) {
                        out.append("- **\(ReviewPrompts.label(ply, game))\(review.moves[safe: ply]?.verdict.symbol ?? "")** \(n)")
                    }
                }
            }
        }
        if let model = explanation?.model ?? walkthrough?.model { out += ["", "---", "Stockfish facts; explanations by \(model) (local)."] }
        return out.joined(separator: "\n")
    }
}
