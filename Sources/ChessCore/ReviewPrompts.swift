import Foundation

// Prompts for the AI explanation of a game review.
//
// Stockfish decides what happened; the AI only explains it. Small local models are weak at
// chess, so the app works out every fact (in plain words, not just notation): what each move
// does, what material changes hands, which pieces are left unprotected. The model is asked
// to explain those facts, never to calculate. See docs/ai-analysis-design.md.

/// The facts about one key moment, as sent to the model.
public struct MomentCard: Sendable, Equatable {
    public let text: String
    /// Every move (SAN) the card mentions; the ⚠ check flags moves in the answer not in here.
    public let moves: Set<String>
}

public enum ReviewPrompts {

    // MARK: System prompt

    public static func system(level: ReviewLevel) -> String {
        """
        You are a friendly chess coach explaining a player's game to them.
        The facts you are given come from the chess engine Stockfish and are correct.
        Rules:
        - Only mention moves that appear in the facts. Never invent moves or variations.
        - Don't calculate or analyse beyond the facts; explain them.
        - Speak to the player as "you" (they played the side being reviewed).
        - Be honest and kind: don't praise play the facts show was poor.
        - When you mention a move, write it as in the facts (e.g. Qf6) and say what it does.
        - Plain text only: no headings, no bold, no emojis.
        \(style(level))
        """
    }

    static func style(_ level: ReviewLevel) -> String {
        switch level {
        case .beginner:
            return """
            - The player is a beginner. Use simple everyday words and no chess jargon \
            (no "tempo", "initiative", "zwischenzug"). No numbers or evaluations.
            - Mention at most the move played, the better move and the opponent's answer. \
            Say what they attack or capture, using the facts. Be encouraging.
            """
        case .intermediate:
            return """
            - The player is a club player. Name the idea or tactic (fork, pin, loose piece, \
            weak king, development). Short lines from the facts are fine. No evaluation numbers.
            """
        case .advanced:
            return """
            - The player is strong. Be concrete: the plan, the weak squares, why the better \
            line works and what the played move allows. Evaluations may be mentioned.
            """
        case .superGM:
            return """
            - The player is a master. Be dense and technical: the critical line, move-order \
            points, what each side wanted. Evaluations may be mentioned.
            """
        }
    }

    /// Answer length limit per level (tokens).
    public static func maxTokens(_ level: ReviewLevel) -> Int {
        switch level {
        case .beginner: return 250
        case .intermediate: return 350
        case .advanced: return 500
        case .superGM: return 500
        }
    }

    // MARK: Fact card for one moment

    public static func card(for m: MoveReview, game: Game, level: ReviewLevel) -> MomentCard {
        let before = game.positions[m.ply]
        let after = game.positions[m.ply + 1]
        let me = name(m.side), them = name(m.side.opposite)
        let detailed = level == .advanced || level == .superGM
        var moves: Set<String> = [m.san]
        var lines: [String] = []

        lines.append("You are reviewing \(me)'s play. Level: \(level.title).")
        lines.append("Phase: \(phase(before, ply: m.ply)). Material before the move: \(materialText(before)).")
        if level != .beginner {
            lines.append("Pieces before the move: \(pieceList(before)).")
        }

        let playedMove = game.moves[m.ply]
        lines.append("")
        lines.append("\(me) played \(numbered([m.san], from: before)): \(describe(playedMove, in: before)).")
        if level != .beginner, let a = attacks(playedMove, in: before) { lines.append("After \(m.san), \(a).") }
        var verdict = "Stockfish's verdict: \(m.verdict.title.lowercased())"
        if level == .beginner {
            verdict += ". Before it, \(me) \(standing(m.winBefore)); after it, \(me) \(standing(m.winAfter))."
        } else {
            verdict += " (evaluation \(m.scoreBefore.text) → \(m.scoreAfter.text), White's view)."
        }
        lines.append(verdict)
        if m.flags.contains(.missedMate) { lines.append("\(me) had a forced checkmate here and missed it.") }

        // What the move left hanging, and what was hanging before that it didn't take.
        let loose = hangingPieces(of: m.side, in: after)
        if !loose.isEmpty { lines.append("After this move, these \(me) pieces are attacked and not protected: \(loose).") }
        let missed = hangingPieces(of: m.side.opposite, in: before)
        if !missed.isEmpty { lines.append("Before this move, these \(them) pieces were attacked and not protected: \(missed).") }

        // The better move.
        let plies = level == .beginner ? 1 : detailed ? 6 : 3
        if let best = m.best, let first = best.sans.first {
            let show = Array(best.sans.prefix(plies))
            moves.formUnion(show)
            let bestMove = before.move(uci: best.uci[0])!
            lines.append("")
            lines.append("Better was \(numbered([first], from: before)): \(describe(bestMove, in: before)).")
            if let a = attacks(bestMove, in: before) { lines.append("After \(first), \(a).") }
            if show.count > 1 { lines.append("Stockfish's line: \(numbered(show, from: before)).") }
            if detailed { lines.append("Evaluation after the better move: \(best.score.text).") }
            if level == .beginner { lines.append("With it, \(me) \(standing(best.score.win(for: m.side)).replacingOccurrences(of: "was", with: "would still be")).") }
        }

        // What the played move allows.
        if let reply = m.reply, let first = reply.sans.first, let replyMove = after.move(uci: reply.uci[0]) {
            let show = Array(reply.sans.prefix(level == .beginner ? 2 : detailed ? 6 : 4))
            moves.formUnion(show)
            lines.append("")
            lines.append("After \(m.san), \(them)'s best answer is \(numbered([first], from: after)): \(describe(replyMove, in: after)).")
            if let a = attacks(replyMove, in: after) { lines.append("After \(first), \(a).") }
            if show.count > 1 {
                lines.append("Stockfish's line: \(numbered(show, from: after)) — \(describeLine(reply.uci, from: after, plies: show.count)).")
            }
            if let mate = reply.score.mate, (mate > 0) == (m.side == .black) {
                lines.append("\(them) now has a forced checkmate in \(abs(mate)).")
            } else if let cost = materialCost(played: game.moves[m.ply].uci, reply: reply.uci,
                                              best: m.best?.uci ?? [], from: before, for: m.side) {
                lines.append(cost)
            }
        }

        let verdictWord = m.verdict.title.lowercased()
        let better = m.best?.sans.first ?? "the better move"
        let (whyLen, betterLen): (String, String) = switch level {
        case .beginner: ("2 or 3 short, simple sentences that also explain the basic idea", "1 or 2 short sentences")
        case .intermediate: ("2 or 3 sentences", "1 or 2 sentences")
        case .advanced: ("2 sentences", "1 or 2 sentences")
        case .superGM: ("1 or 2 dense sentences", "1 sentence")
        }
        lines.append("")
        lines.append("Answer in exactly this format, each part on one line, nothing else:")
        let article = verdictWord.first.map { "aeiou".contains($0) } == true ? "an" : "a"
        lines.append("WHY: <\(whyLen): why \(m.san) was \(article) \(verdictWord), using the facts>")
        lines.append("BETTER: <\(betterLen): what \(better) does>")
        if level == .beginner || level == .intermediate {
            lines.append("TIP: <one short question to ask yourself before moving, e.g. \"Is my piece protected?\">")
        }
        return MomentCard(text: lines.joined(separator: "\n"), moves: moves)
    }

    // MARK: Move by move

    /// A stretch of the game explained in one request.
    public struct Chapter: Sendable, Equatable {
        public let index: Int
        public let title: String
        /// Plies (move indexes) in this chapter.
        public let plies: Range<Int>
    }

    /// System prompt for the move-by-move review.
    public static func walkSystem(level: ReviewLevel) -> String {
        """
        You are a friendly chess coach going through a player's game with them, move by move.
        The facts you are given come from the chess engine Stockfish and are correct.
        Rules:
        - Only mention moves that appear in the facts. Never invent moves or variations.
        - Don't calculate beyond the facts; explain them.
        - Speak to the player as "you"; their opponent is "your opponent".
        - Be honest and kind: don't praise moves the facts show were poor.
        - Plain text only: no headings, no bold, no emojis. Keep exactly to the answer format.
        \(walkStyle(level))
        """
    }

    static func walkStyle(_ level: ReviewLevel) -> String {
        switch level {
        case .beginner:
            return """
            - The player is a beginner who is still learning how chess works. Explain like a patient \
            teacher: simple everyday words, no jargon (if you must use a chess word like "develop" or \
            "fork", explain it in a few words). No numbers or evaluations.
            - Explain the purpose of every move, including the opponent's: what it attacks, what it \
            protects, and the basic idea (bring pieces out, control the center, keep the king safe).
            """
        case .intermediate:
            return """
            - The player is a club player who knows the rules and basic tactics but not deeper ideas. \
            Explain the plan behind each move, name the tactic or idea (pin, fork, loose piece, \
            development, weak king), and point out what each side was threatening. No evaluation numbers.
            """
        case .advanced:
            return """
            - The player is strong. Be concrete and brief: plans, key squares, why errors were errors. \
            Evaluations may be mentioned.
            """
        case .superGM:
            return """
            - The player is a master and needs no explanation of ordinary moves. Be terse; comment \
            only where it matters. Evaluations may be mentioned.
            """
        }
    }

    /// Answer length limit for a chapter (tokens): more room for errors, which get a line.
    public static func chapterMaxTokens(_ chapter: Chapter, review: GameReview, level: ReviewLevel) -> Int {
        let (perMove, perError): (Int, Int) = switch level {
        case .beginner: (100, 40)
        case .intermediate: (90, 40)
        case .advanced: (70, 30)
        case .superGM: (40, 30)
        }
        let errors = chapter.plies.filter { review.moves[safe: $0]?.verdict.isError == true }.count
        // JSON keys and boards take ~45 tokens per move.
        return 180 + (perMove + 45) * chapter.plies.count + perError * errors
    }

    /// Moves per chapter: fewer for beginners, who get more words per move.
    static func chapterPlies(_ level: ReviewLevel) -> Int {
        switch level {
        case .beginner: return 6
        case .intermediate: return 8
        case .advanced: return 10
        case .superGM: return 14
        }
    }

    /// The opening (book moves, if there are a few) and then even chunks of the game.
    public static func chapters(review: GameReview, game: Game, level: ReviewLevel) -> [Chapter] {
        let total = game.moves.count
        guard total > 0 else { return [] }
        let size = chapterPlies(level)
        var starts: [Int] = [0]
        let book = review.moves.prefix { $0.flags.contains(.book) }.count
        var next = book >= 4 ? min(book, total) : 0
        if next > 0 { starts.append(next) }
        if next == 0 { next = size }
        else { next += size }
        while next < total { starts.append(next); next += size }
        // Don't leave a tiny last chapter: fold it into the one before.
        if starts.count > 1, total - starts.last! < size / 3 { starts.removeLast() }
        starts = Array(Set(starts.filter { $0 < total })).sorted()

        return starts.enumerated().map { i, start in
            let end = i + 1 < starts.count ? starts[i + 1] : total
            let first = moveNumber(start, game), last = moveNumber(end - 1, game)
            let range = first == last ? "move \(first)" : "moves \(first)–\(last)"
            let title: String
            if i == 0, book >= 4, end <= book { title = "Opening theory, \(range)" }
            else if end == total { title = "\(range.prefix(1).uppercased() + range.dropFirst()) and the end" }
            else { title = "\(phase(game.positions[start], ply: start).capitalized), \(range)" }
            return Chapter(index: i, title: title, plies: start..<end)
        }
    }

    static func moveNumber(_ ply: Int, _ game: Game) -> Int { game.positions[ply].fullmoveNumber }

    /// "7.Qb3" or "6...Nf6": the label a move gets in prompts and answers.
    public static func label(_ ply: Int, _ game: Game) -> String {
        numbered([game.sans[ply]], from: game.positions[ply])
    }

    /// "7.Qb3" / "6...Nf6" for another move from the same position.
    static func label(_ ply: Int, _ san: String, _ game: Game) -> String {
        numbered([san], from: game.positions[ply])
    }

    /// How many plies of Stockfish's lines the AI gets.
    public static func walkLinePlies(_ level: ReviewLevel) -> Int {
        switch level {
        case .beginner: return 4
        case .intermediate: return 5
        case .advanced, .superGM: return 7
        }
    }

    /// "15.Bxf6 gxf6 16.Nd5 (in words: White bishop takes knight on f6; …). At the end of it, White
    /// has won a knight." What a line does, for the AI to explain.
    static func lineFacts(_ line: EngineLine, from pos: Position, plies: Int, for side: Side) -> String {
        let n = min(plies, line.sans.count)
        var s = "\(numbered(Array(line.sans.prefix(n)), from: pos)) (in words: \(describeLine(line.uci, from: pos, plies: n)))."
        if let mate = line.score.mate {
            s += " It leads to checkmate in \(abs(mate)) for \((mate > 0) ? "White" : "Black")."
        } else {
            let gain = settledMaterial(Array(line.uci.prefix(n)), from: pos, for: side)
                - (material(pos, side) - material(pos, side.opposite))
            if gain != 0 {
                let w = gain.magnitude == 1 ? "a pawn" : gain.magnitude == 2 ? "two pawns" : gain.magnitude == 3 ? "a piece (knight or bishop)"
                    : gain.magnitude == 5 ? "a rook" : gain.magnitude == 9 ? "a queen" : "\(gain.magnitude) points of material"
                s += " At the end of it, \(name(side)) has \(gain > 0 ? "won" : "lost") \(w)."
            } else if line.sans.prefix(n).contains(where: { $0.contains("x") }) {
                s += " The captures are a trade: material stays even."
            } else {
                s += " No material changes hands."
            }
        }
        return s
    }

    /// One error, in depth, for the move-by-move review: what went wrong, the plan behind the
    /// better move and one line to play on the board. Your errors are explained as yours; the
    /// opponent's as your chance to punish them.
    /// A move that swings the evaluation a lot (losing 10 % or more of the winning chance): the
    /// review's turning points. They get the most attention and always a board.
    public static func isTurningPoint(_ m: MoveReview) -> Bool { m.drop >= 10 }

    public static func errorCard(_ m: MoveReview, review: GameReview, game: Game, side: Side, level: ReviewLevel) -> MomentCard {
        let pos = game.positions[m.ply], after = game.positions[m.ply + 1]
        let move = game.moves[m.ply]
        let me = name(side), them = name(side.opposite)
        let mine = m.side == side
        let simple = level == .beginner
        let lineLen = walkLinePlies(level)
        var moves: Set<String> = [m.san]
        var lines: [String] = []
        lines.append("You are coaching \(me) (\"you\"); \(them) is \"your opponent\". Level: \(level.title).")
        lines.append("Phase: \(phase(pos, ply: m.ply)). Material before the move: \(materialText(pos)).")
        if !simple { lines.append("Pieces before the move: \(pieceList(pos)).") }
        lines.append("")
        lines.append("\(mine ? "You" : "Your opponent") played \(label(m.ply, game)): \(describe(move, in: pos)).")
        if let a = attacks(move, in: pos) { lines.append("After it, \(a).") }
        let idea = ideas(move, in: pos, ply: m.ply, game: game)
        if !idea.isEmpty { lines.append("What the move does: \(idea.joined(separator: "; ")).") }
        lines.append("Stockfish: \(m.verdict.title.lowercased())."
                     + (simple ? " \(name(m.side)) goes from \(standing(m.winBefore).dropFirst(4)) to \(standing(m.winAfter).dropFirst(4))."
                               : " Evaluation \(m.scoreBefore.text) → \(m.scoreAfter.text) (White's view)."))
        if m.flags.contains(.missedMate) { lines.append("There was a forced checkmate and it was missed.") }
        let loose = hangingPieces(of: m.side, in: after)
        if !loose.isEmpty { lines.append("After the move, these \(name(m.side)) pieces are attacked and not protected: \(loose).") }
        let missed = hangingPieces(of: m.side.opposite, in: pos)
        if !missed.isEmpty { lines.append("Before the move, these \(name(m.side.opposite)) pieces were attacked and not protected: \(missed).") }

        if let b = m.best, let first = b.sans.first, let bm = pos.move(uci: b.uci[0]) {
            moves.formUnion(b.sans.prefix(lineLen))
            lines.append("")
            lines.append("[BETTER MOVE] \(label(m.ply, first, game)): \(describe(bm, in: pos)).")
            if let a = attacks(bm, in: pos) { lines.append("After it, \(a).") }
            let bi = ideas(bm, in: pos, ply: m.ply, game: game)
            if !bi.isEmpty { lines.append("What it does: \(bi.joined(separator: "; ")).") }
            lines.append("[LINE AFTER THE BETTER MOVE] \(lineFacts(b, from: pos, plies: lineLen, for: m.side))")
            lines.append(simple ? "With it, \(name(m.side)) \(standing(b.score.win(for: m.side)).replacingOccurrences(of: "was", with: "would be"))."
                                : "Evaluation after the better line: \(b.score.text).")
        }
        if let r = m.reply, let first = r.sans.first, let rm = after.move(uci: r.uci[0]) {
            moves.formUnion(r.sans.prefix(lineLen))
            lines.append("")
            lines.append("[WHAT \(m.san) ALLOWS] \(name(m.side.opposite))'s best answer is \(label(m.ply + 1, first, game)): \(describe(rm, in: after)).")
            if let a = attacks(rm, in: after) { lines.append("After it, \(a).") }
            lines.append("[LINE AFTER \(m.san)] \(lineFacts(r, from: after, plies: lineLen, for: m.side.opposite))")
            if let cost = materialCost(played: move.uci, reply: r.uci, best: m.best?.uci ?? [], from: pos, for: m.side) { lines.append(cost) }
        }

        // Did the other side take the chance? The idea they missed, if not.
        let turning = isTurningPoint(m)
        if let next = review.moves[safe: m.ply + 1], let npos = game.positions[safe: m.ply + 1] {
            let who = next.side == side ? "you" : "your opponent"
            let nmove = game.moves[next.ply]
            lines.append("")
            if let best = m.reply?.sans.first, next.san == best {
                lines.append("[WHAT HAPPENED NEXT] \(who.prefix(1).uppercased() + who.dropFirst()) found the best answer, \(label(next.ply, game)): \(describe(nmove, in: npos)).")
            } else {
                let kept = next.drop >= 10 ? "missed the chance: most of it was lost"
                    : next.drop >= 5 ? "only partly used the chance" : "kept the advantage another way"
                lines.append("[WHAT HAPPENED NEXT] \(who.prefix(1).uppercased() + who.dropFirst()) played \(label(next.ply, game)) (\(describe(nmove, in: npos))) instead of \(m.reply?.sans.first.map { label(next.ply, $0, game) } ?? "the best answer"), and \(kept)."
                             + (simple ? "" : " Evaluation after it: \(next.scoreAfter.text)."))
                moves.insert(next.san)
            }
        } else {
            lines.append("")
            lines.append("[WHAT HAPPENED NEXT] The game ended here: \(game.result.description).")
        }

        let length = turning
            ? (simple ? "5 or 6 short, simple sentences, explaining any chess word you use"
               : level == .intermediate ? "5 sentences" : level == .advanced ? "4 concrete sentences" : "3 dense sentences")
            : (simple ? "4 or 5 short, simple sentences, explaining any chess word you use"
               : level == .intermediate ? "4 sentences" : level == .advanced ? "3 concrete sentences" : "2 dense sentences")
        lines.append("")
        if turning {
            lines.append("This move is a TURNING POINT of the game: the evaluation swings a lot. Give it the most care.")
            if mine {
                lines.append("Write one paragraph of \(length) for the player: (1) concretely why the evaluation changed: what \(m.san) allowed (use [WHAT \(m.san) ALLOWS]); (2) the idea you missed: the better move and the plan behind it, with the line from [LINE AFTER THE BETTER MOVE] copied exactly with move numbers; (3) from [WHAT HAPPENED NEXT], whether your opponent took the chance, and if not, what they missed.")
            } else {
                lines.append("Write one paragraph of \(length) for the player: (1) what your opponent's \(m.san) got wrong and the idea they missed (the better move); (2) how you could punish it, with the line from [LINE AFTER \(m.san)] copied exactly with move numbers, and what it achieves; (3) from [WHAT HAPPENED NEXT], whether you found it, and if not, say clearly what you missed.")
            }
        } else if mine {
            lines.append("Write one paragraph of \(length) for the player: concretely what went wrong with \(m.san) (use [WHAT \(m.san) ALLOWS]); the better move and the plan or idea behind it; then give the line from [LINE AFTER THE BETTER MOVE] to try on the board, copied exactly with move numbers, and say what it achieves.")
        } else {
            lines.append("Write one paragraph of \(length) for the player: what your opponent's \(m.san) got wrong, and how you could punish it: give the line from [LINE AFTER \(m.san)] to try on the board, copied exactly with move numbers, and say what it achieves. Mention the move your opponent should have played.")
        }
        lines.append("Be concrete: pieces, squares, threats. No vague phrases like \"not the best strategy\". Copy each line only from its own [label]. Only say material is won when the facts say so.")
        lines.append("")
        lines.append("Boards: you can show a small board with a comment. \"better\" shows the position before the move with [LINE AFTER THE BETTER MOVE]; \"reply\" shows the position after the move with [WHAT … ALLOWS] or [LIKELY NEXT MOVES]; \"position\" shows the position after the move; \"none\" shows nothing. Arrows (up to 3) and highlighted squares (up to 4) are drawn on the board's first position: use them for the key move, a threat or an attacked piece.")
        lines.append("Show the board that best explains the comment (usually \"\(mine ? "better" : "reply")\"), with an arrow for the key move or threat\(turning ? "; a turning point always gets a board" : "").")
        lines.append("Answer with JSON only: {\"comment\": \"<paragraph>\", \"board\": {\"show\": \"\(turning ? "better|reply|position" : "better|reply|position|none")\", \"arrows\": [{\"from\": \"e2\", \"to\": \"e4\"}], \"highlight\": [\"f7\"]}}")
        return MomentCard(text: lines.joined(separator: "\n"), moves: moves)
    }

    /// The errors that get an in-depth note: all of yours, and your opponent's mistakes or worse.
    public static func needsDepth(_ m: MoveReview, side: Side) -> Bool {
        m.verdict.isError && (m.side == side || m.verdict != .inaccuracy)
    }

    public static func errorMaxTokens(_ level: ReviewLevel, turning: Bool = false) -> Int {
        (turning ? 110 : 0) + {
        switch level {
        case .beginner: return 290
        case .intermediate: return 270
        case .advanced: return 240
        case .superGM: return 190
        }
        }()
    }

    // MARK: JSON answers

    static let squareNames: [String] = (0..<64).map { Square.name($0) }

    static var boardSchema: OrderedJSON { boardSchema(required: false) }

    static func boardSchema(required: Bool) -> OrderedJSON {
        let square: OrderedJSON = .object([("type", .string("string")), ("enum", OrderedJSON.strings(squareNames))])
        return .object([
            ("type", .string("object")),
            ("properties", .object([
                ("show", .object([("type", .string("string")),
                                  ("enum", OrderedJSON.strings((required ? [] : ["none"]) + MoveBoard.Show.allCases.map(\.rawValue)))])),
                ("arrows", .object([("type", .string("array")), ("maxItems", .int(3)), ("items", .object([
                    ("type", .string("object")),
                    ("properties", .object([("from", square), ("to", square)])),
                    ("required", OrderedJSON.strings(["from", "to"])), ("additionalProperties", .bool(false)),
                ]))])),
                ("highlight", .object([("type", .string("array")), ("maxItems", .int(4)), ("items", square)])),
            ])),
            ("required", OrderedJSON.strings(["show", "arrows", "highlight"])),
            ("additionalProperties", .bool(false)),
        ])
    }

    /// JSON schema for a part's answer: the server makes the model keep to it, in this order.
    public static func chapterSchema(_ chapter: Chapter, game: Game) -> String {
        let labels = chapter.plies.filter { $0 < game.moves.count }.map { label($0, game) }
        let text: OrderedJSON = .object([("type", .string("string"))])
        var props: [(String, OrderedJSON)] = []
        if chapter.index == 0 { props.append(("opening", text)) }
        props.append(("overview", text))
        props.append(("moves", .object([
            ("type", .string("array")), ("minItems", .int(labels.count)), ("maxItems", .int(labels.count)),
            ("items", .object([
                ("type", .string("object")),
                ("properties", .object([
                    ("move", .object([("type", .string("string")), ("enum", OrderedJSON.strings(labels))])),
                    ("comment", text),
                    ("board", boardSchema),
                ])),
                ("required", OrderedJSON.strings(["move", "comment", "board"])), ("additionalProperties", .bool(false)),
            ])),
        ])))
        return OrderedJSON.object([("type", .string("object")), ("properties", .object(props)),
                                   ("required", OrderedJSON.strings(props.map(\.0))), ("additionalProperties", .bool(false))]).text
    }

    /// `board`: a turning point must show one.
    public static func errorSchema(board required: Bool) -> String {
        OrderedJSON.object([
            ("type", .string("object")),
            ("properties", .object([("comment", .object([("type", .string("string"))])), ("board", boardSchema(required: required))])),
            ("required", OrderedJSON.strings(["comment", "board"])), ("additionalProperties", .bool(false)),
        ]).text
    }

    public struct ChapterAnswer: Equatable {
        public var opening: String?
        public var overview: String
        public var notes: [Int: String]
        public var boards: [Int: MoveBoard]
    }

    /// Reads a part's JSON answer (possibly unfinished). Nil if the answer isn't JSON.
    public static func parseChapterJSON(_ text: String, chapter: Chapter, review: GameReview, game: Game,
                                        level: ReviewLevel) -> ChapterAnswer? {
        guard let d = PartialJSON.parse(text) as? [String: Any] else { return nil }
        var out = ChapterAnswer(opening: nil, overview: "", notes: [:], boards: [:])
        if let o = d["opening"] as? String, !o.trimmingCharacters(in: .whitespaces).isEmpty { out.opening = cleaned(o) }
        out.overview = cleaned(d["overview"] as? String ?? "")
        let plies = chapter.plies.filter { $0 < game.moves.count }
        let byLabel = Dictionary(plies.map { (normalizedLabel(label($0, game)), $0) }, uniquingKeysWith: { a, _ in a })
        for (i, item) in (d["moves"] as? [[String: Any]] ?? []).enumerated() {
            guard let ply = (item["move"] as? String).flatMap({ byLabel[normalizedLabel($0)] }) ?? plies[safe: i] else { continue }
            if let c = item["comment"] as? String, !c.isEmpty { out.notes[ply] = cleaned(c) }
            if let m = review.moves[safe: ply],
               let b = MoveBoard.validated(item["board"], for: m, game: game, plies: walkLinePlies(level)) {
                out.boards[ply] = b
            }
        }
        return out
    }

    /// Reads an error's JSON answer (possibly unfinished): the comment and the board.
    public static func parseErrorJSON(_ text: String, move m: MoveReview, game: Game, level: ReviewLevel) -> (comment: String, board: MoveBoard?)? {
        guard let d = PartialJSON.parse(text) as? [String: Any] else { return nil }
        let c = cleaned(d["comment"] as? String ?? "")
        return (c, MoveBoard.validated(d["board"], for: m, game: game, plies: walkLinePlies(level)))
    }

    static func normalizedLabel(_ s: String) -> String {
        s.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "…", with: "...")
    }

    /// The paragraph from an error answer ("NOTE: …"), possibly unfinished.
    public static func parseErrorNote(_ text: String) -> String {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = t.range(of: "NOTE:", options: .caseInsensitive) { t = String(t[r.upperBound...]) }
        return cleaned(t.replacingOccurrences(of: "\n", with: " "))
    }

    /// The facts for every move of a chapter, and the answer format (one line per move).
    public static func chapterCard(_ chapter: Chapter, review: GameReview, game: Game, side: Side,
                                   level: ReviewLevel, opening: Openings.Opening? = nil) -> MomentCard {
        let me = name(side), them = name(side.opposite)
        let start = game.positions[chapter.plies.lowerBound]
        let simple = level == .beginner
        var moves: Set<String> = []
        var lines: [String] = []

        lines.append("You are reviewing \(me)'s play: \(me) is \"you\", \(them) is \"your opponent\". Level: \(level.title).")
        lines.append("This part of the game: \(chapter.title.lowercased()) (\(phase(start, ply: chapter.plies.lowerBound))).")
        let before = chapter.plies.lowerBound
        if before > 0, let m = review.moves[safe: before - 1] {
            lines.append(simple ? "Before it, \(me) \(standing(m.scoreAfter.win(for: side)))."
                                : "Evaluation before it: \(m.scoreAfter.text) (White's view).")
        }
        if chapter.index == 0 {
            lines.append(opening.map { "The opening is the \($0.name) (ECO \($0.eco)). Use this name." }
                         ?? "The opening isn't in the opening list: name it only if you are sure, otherwise leave \"opening\" empty.")
        }
        lines.append("Material: \(materialText(start)).")
        if !simple && before > 0 { lines.append("Pieces at the start of this part: \(pieceList(start)).") }

        lines.append("")
        lines.append("The moves, with Stockfish's facts:")
        var lastStanding = before > 0 ? review.moves[safe: before - 1].map { standing($0.scoreAfter.win(for: side)) } : nil
        let lineLen = walkLinePlies(level)
        for ply in chapter.plies {
            guard let m = review.moves[safe: ply] else { continue }
            let pos = game.positions[ply]
            let move = game.moves[ply]
            moves.insert(m.san)
            var s = "\(label(ply, game)) (\(name(m.side)), \(m.side == side ? "you" : "your opponent")): \(describe(move, in: pos))."
            if let a = attacks(move, in: pos) { s += " Then \(a)." }
            let idea = ideas(move, in: pos, ply: ply, game: game)
            if !idea.isEmpty { s += " Idea: \(idea.joined(separator: "; "))." }
            let loose = hangingPieces(of: m.side, in: game.positions[ply + 1])
            if !loose.isEmpty { s += " It leaves unprotected and attacked: \(loose)." }
            let after = game.positions[ply + 1]
            let mine = m.side == side
            if m.flags.contains(.book) {
                s += " A known opening move."
            } else if let why = m.forcedReason {
                s += m.scoreBefore.hasMate(for: m.side.opposite)
                    ? " Forced: \(why), and nothing can stop it; this move only delays the checkmate. Don't call it a good or best move."
                    : " Forced: it was \(why), so there was no choice. Don't praise it."
            } else if !m.verdict.isError {
                s += m.verdict == .best ? " Stockfish: the best move."
                    : m.verdict == .brilliant ? " Stockfish: a brilliant sacrifice."
                    : m.verdict == .great ? " Stockfish: a great move."
                    : " Stockfish: \(m.verdict.title.lowercased()), a good move."
                if m.flags.contains(.onlyMove) { s += " It was the only good move." }
                if m.verdict == .excellent || m.verdict == .good, let b = m.best, let first = b.sans.first, first != m.san {
                    moves.insert(first)
                    s += " Stockfish slightly preferred \(first)."
                }
            } else {
                s += " Stockfish: \(m.verdict.title.lowercased())."
                if isTurningPoint(m) { s += " TURNING POINT: the evaluation swings a lot here." }
                s += simple ? " It changes \(name(m.side))'s position from \(standing(m.winBefore).dropFirst(4)) to \(standing(m.winAfter).dropFirst(4))."
                            : " Evaluation \(m.scoreBefore.text) → \(m.scoreAfter.text)."
                if let b = m.best, let first = b.sans.first, let bm = pos.move(uci: b.uci[0]) {
                    moves.formUnion(b.sans.prefix(lineLen))
                    s += "\n   [BETTER MOVE] \(label(ply, first, game)): \(describe(bm, in: pos))."
                    if let a = attacks(bm, in: pos) { s += " Then \(a)." }
                    let idea = ideas(bm, in: pos, ply: ply, game: game)
                    if !idea.isEmpty { s += " Idea: \(idea.joined(separator: "; "))." }
                    s += "\n   [LINE AFTER THE BETTER MOVE] \(lineFacts(b, from: pos, plies: lineLen, for: m.side))"
                }
                if let r = m.reply, !r.sans.isEmpty {
                    moves.formUnion(r.sans.prefix(lineLen))
                    s += "\n   [WHAT \(m.san) ALLOWS] \(name(m.side.opposite))'s best answer: \(lineFacts(r, from: after, plies: lineLen, for: m.side.opposite))"
                    if let cost = materialCost(played: move.uci, reply: r.uci, best: m.best?.uci ?? [], from: pos, for: m.side) {
                        s += " " + cost
                    }
                }
                if !mine, m.reply?.sans.isEmpty == false {
                    s += "\n   This was your chance: [WHAT \(m.san) ALLOWS] is how you could punish it."
                }
            }
            // How play goes on: the plan behind the move (not for book moves or errors, which have it above).
            if !m.flags.contains(.book), !m.flags.contains(.forced), !m.verdict.isError, level != .superGM,
               let r = m.reply, r.sans.count >= 2, !after.legalMoves().isEmpty {
                let n = min(lineLen, 4)
                moves.formUnion(r.sans.prefix(n))
                s += "\n   [LIKELY NEXT MOVES, to explain the plan; don't copy] \(lineFacts(r, from: after, plies: n, for: m.side.opposite))"
            }
            if m.flags.contains(.missedMate) { s += " There was a forced checkmate and it was missed." }
            if idea.contains(where: { $0.hasPrefix("puts the") }), !m.verdict.isError, !m.flags.contains(.book) {
                s += " Since Stockfish rates it well, the offer is deliberate and works."
            }
            if let mate = m.scoreAfter.mate, (mate > 0) == (m.side == .white), !game.positions[ply + 1].legalMoves().isEmpty {
                s += " \(name(m.side)) now has a forced checkmate in \(abs(mate))."
            }
            // Say when the position changes for the reviewed side, so the model doesn't guess.
            let now = standing(m.scoreAfter.win(for: side))
            if now != lastStanding {
                s += " After this move, \(me) (you) \(now)."
                lastStanding = now
            }
            if !simple { s += " (\(m.scoreBefore.text) → \(m.scoreAfter.text))" }
            lines.append(s)
        }

        let end = chapter.plies.upperBound
        lines.append("")
        if end == game.moves.count, game.result.isOver {
            lines.append("The game ended here: \(game.result.description).")
        } else if let m = review.moves[safe: end - 1] {
            lines.append(simple ? "After this part, \(me) \(standing(m.scoreAfter.win(for: side)))."
                                : "Evaluation after this part: \(m.scoreAfter.text) (White's view).")
        }

        let perMove: String = switch level {
        case .beginner: "2 or 3 short, simple sentences: what the move does and the basic idea behind it (developing, the center, king safety, a threat), using the likely next moves to say what it prepares (in words, without listing the moves)."
        case .intermediate: "2 or 3 sentences: the plan behind the move and the threat or tactic involved, using the likely next moves to say what it prepares (in words)."
        case .advanced: "1 or 2 concrete sentences on the plan and the key squares, using Stockfish's lines."
        case .superGM: "a few dense words; for routine moves write only \"—\"."
        }
        lines.append("")
        lines.append("Write a comment for every move above.")
        lines.append("- For an ordinary move: \(perMove)")
        lines.append("- For an inaccuracy, mistake, miss or blunder: one short sentence on what went wrong (a detailed note with a board is written separately, so show no board for it).")
        lines.append("- The TURNING POINTs matter most: the overview must say where the game swung and why.")
        lines.append("- Be concrete: name the pieces, squares and moves from the facts. Never write vague phrases like \"not the best strategy\" or \"not quite accurate\"; say what the better plan does.")
        lines.append("- Lines must be copied exactly from the facts, each from its own [label]: never join moves from different lines. Don't add moves that aren't there.")
        lines.append("- Only say material is won or lost when the facts say so.")
        lines.append("- \(simple ? "Overview: 2 simple sentences" : "Overview: 1 or 2 sentences") on what happened in this part of the game\(opening != nil || chapter.index == 0 ? ", naming the opening and its main idea" : "").")
        lines.append("")
        lines.append("Boards: you can show a small board with a comment. \"better\" shows the position before the move with [LINE AFTER THE BETTER MOVE]; \"reply\" shows the position after the move with [WHAT … ALLOWS] or [LIKELY NEXT MOVES]; \"position\" shows the position after the move; \"none\" shows nothing. Arrows (up to 3) and highlighted squares (up to 4) are drawn on the board's first position: use them for the key move, a threat or an attacked piece.")
        lines.append("Show a board for at most 2 moves in this part, only where seeing it helps most (an error, a tactic, a key plan); \"none\" for the rest.")
        let first = chapter.plies.first.map { label($0, game) } ?? "1.e4"
        var shape = "{"
        if chapter.index == 0 { shape += "\"opening\": \"<name>\", " }
        shape += "\"overview\": \"<text>\", \"moves\": [{\"move\": \"\(first)\", \"comment\": \"<text>\", \"board\": {\"show\": \"none\", \"arrows\": [], \"highlight\": []}}, …one entry per move, in order]}"
        lines.append("Answer with JSON only: \(shape)")
        return MomentCard(text: lines.joined(separator: "\n"), moves: moves)
    }

    /// Basic chess ideas the app can see in a move, in plain words (for the move-by-move review).
    static func ideas(_ m: Move, in pos: Position, ply: Int, game: Game) -> [String] {
        guard let piece = pos[m.from] else { return [] }
        var out: [String] = []
        let opening = ply < 24
        let backRank = piece.side == .white ? 0 : 7
        let after = pos.applying(m)
        if pos.isInCheck {
            out.append(piece.kind == .king ? "gets out of check by moving the king"
                       : pos.isCapture(m) ? "gets out of check by taking the checking piece"
                       : "gets out of check by putting a piece in the way (blocking)")
        }
        if pos.isCastling(m) { out.append("castles: the king goes to safety and the rook joins the game") }
        let mates = after.isInCheck && after.legalMoves().isEmpty
        // Captures: a trade if the taken piece was protected and worth about the same.
        if !mates, let victim = pos[m.to], piece.kind != .king, victim.kind != .pawn || piece.kind != .pawn,
           isProtected(m.to, side: victim.side, in: pos), abs(value(piece.kind) - value(victim.kind)) <= 1 {
            out.append("takes a protected \(pieceName(victim.kind)), so it's a trade if the other side takes back")
        }
        // Offering a piece: it can be taken, by a cheaper piece or because nothing protects it.
        if piece.kind != .king, !mates, let mover = after[m.to] {
            let attackers = attackerKinds(m.to, by: piece.side.opposite, in: after)
            let cheapest = attackers.map(value).min()
            if let cheapest, cheapest < value(mover.kind) || !isProtected(m.to, side: piece.side, in: after) {
                out.append("puts the \(pieceName(mover.kind)) where it can be taken (an offer or a sacrifice, if it's on purpose)")
            }
        }
        if let prev = game.moves[safe: ply - 1], prev.to == m.to, pos.isCapture(m), ply > 0,
           game.positions[ply - 1].isCapture(prev) {
            out.append("takes back (recaptures)")
        }
        switch piece.kind {
        case .knight, .bishop:
            if Square.rank(m.from) == backRank, opening { out.append("develops a piece") }
            else if opening, !pos.isCapture(m) { out.append("moves a piece that has already moved, in the opening") }
        case .pawn:
            let center = ["d4", "e4", "d5", "e5", "c4", "c5", "f4", "f5"].map { Square.parse($0[...])! }
            if opening, center.contains(m.to) { out.append("takes space in the center") }
            if m.promotion != nil { out.append("promotes a pawn") }
        case .queen:
            if ply < 14, !pos.isCapture(m), Square.rank(m.from) == backRank { out.append("brings the queen out early") }
        case .king:
            if !pos.isCastling(m), opening,
               (piece.side == .white ? pos.castling.intersection([.whiteKing, .whiteQueen]) : pos.castling.intersection([.blackKing, .blackQueen])) != [] {
                out.append("the king moves and can no longer castle")
            }
        case .rook:
            break
        }
        if after.isInCheck { out.append(after.legalMoves().isEmpty ? "checkmate" : "gives check") }
        return out
    }

    /// The overview and the comment per ply, read from a (possibly unfinished) answer.
    /// Lines look like "7.Qb3: …" or "6...Nf6: …"; a line without a label continues the one before.
    public static func parseChapter(_ text: String, chapter: Chapter, game: Game) -> (overview: String, notes: [Int: String]) {
        var byKey: [String: Int] = [:]
        for ply in chapter.plies where ply < game.moves.count {
            let pos = game.positions[ply]
            byKey["\(pos.fullmoveNumber)\(pos.sideToMove == .white ? "w" : "b")"] = ply
        }
        // "7.Qb3: …" or "7.Qb3 - …" (a dash only with spaces round it, since O-O-O has dashes).
        let re = try! NSRegularExpression(pattern: #"^(\d+)\s*(\.\.\.|…|\.)\s*([^\s:]+)(?:\s*:|\s+[–—-])\s*(.*)$"#)
        var overview = ""
        var notes: [Int: String] = [:]
        var current: Int?          // ply of the line being continued; -1 = overview
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "*•-# ")).replacingOccurrences(of: "**", with: "")
            if line.isEmpty { continue }
            if line.uppercased().hasPrefix("OVERVIEW:") {
                overview = cleaned(String(line.dropFirst("OVERVIEW:".count)))
                current = -1
                continue
            }
            let ns = line as NSString
            if let m = re.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
               let n = Int(ns.substring(with: m.range(at: 1))) {
                let black = ns.substring(with: m.range(at: 2)) != "."
                if let ply = byKey["\(n)\(black ? "b" : "w")"] {
                    notes[ply] = cleaned(ns.substring(with: m.range(at: 4)))
                    current = ply
                } else {
                    current = nil   // a move outside this chapter: ignore it and what follows
                }
                continue
            }
            if current == -1 { overview = cleaned(overview + " " + line) }
            else if let c = current { notes[c] = cleaned((notes[c] ?? "") + " " + line) }
        }
        return (overview, notes)
    }

    // MARK: Summary

    public static func summary(review: GameReview, game: Game, side: Side, level: ReviewLevel,
                               moments: [MoveReview]) -> String {
        let me = name(side)
        var lines: [String] = ["You are reviewing \(me)'s play. Level: \(level.title)."]
        if game.result.isOver {
            lines.append("How the game ended: \(game.result.description).")
        } else if let r = game.recordedResult {
            lines.append("Result: \(r == "1-0" ? "White won" : r == "0-1" ? "Black won" : "draw").")
        }
        let r = game.result.isOver ? game.result.pgn : game.recordedResult
        if let r, r != "1/2-1/2" {
            lines.append((r == "1-0") == (side == .white) ? "\(me) won the game." : "\(me) lost the game.")
        }
        lines.append("Moves played: \(game.moves.count / 2 + game.moves.count % 2).")
        if let a = review.accuracy(for: side), let o = review.accuracy(for: side.opposite) {
            lines.append("Accuracy: \(me) \(Int(a.rounded()))%, \(name(side.opposite)) \(Int(o.rounded()))%.")
        }
        lines.append("\(me)'s errors: \(review.count(.blunder, for: side)) blunders, \(review.count(.mistake, for: side)) mistakes, \(review.count(.inaccuracy, for: side)) inaccuracies.")
        if let lastBook = review.moves.last(where: { $0.flags.contains(.book) }) {
            lines.append("The opening followed known theory until \(numbered([lastBook.san], from: game.positions[lastBook.ply])).")
        }
        if moments.isEmpty {
            lines.append("There were no serious errors by \(me).")
        } else {
            lines.append("Key moments:")
            for m in moments {
                var s = "- \(numbered([m.san], from: game.positions[m.ply])) was a \(m.verdict.title.lowercased())"
                if let b = m.best?.sans.first { s += "; better was \(b)" }
                if let r = m.reply?.sans.first { s += "; it allowed \(r)" }
                s += "; \(me)'s chance of winning went from \(Int(m.winBefore.rounded()))% to \(Int(m.winAfter.rounded()))%"
                lines.append(s + ".")
            }
            if let worst = moments.max(by: { $0.drop < $1.drop }) {
                lines.append("The biggest turning point was \(numbered([worst.san], from: game.positions[worst.ply])).")
            }
        }
        lines.append("")
        lines.append("""
        Answer in exactly this format, nothing else:
        SUMMARY: <2 or 3 honest sentences: how the game went for \(me) (won or lost, and how), then where it went wrong, using the key moments\(level == .beginner ? "; no numbers or percentages" : "")>
        PRACTISE: <a short instruction that starts with a verb, e.g. "Check which of your pieces are unprotected before every move.">
        PRACTISE: <another>
        PRACTISE: <another>
        The practice points must fit a \(level.title.lowercased()) player and come from the key moments.
        """)
        return lines.joined(separator: "\n")
    }

    // MARK: Reading the answers

    /// A note split into its parts. Missing labels leave the whole text in `why`.
    public struct Note: Equatable, Sendable {
        public var why = "", better = "", tip = ""
    }

    public static func parseNote(_ text: String) -> Note {
        let parts = labelled(text, labels: ["WHY", "BETTER", "TIP"])
        guard !parts.isEmpty else { return Note(why: cleaned(text)) }
        return Note(why: parts.first { $0.0 == "WHY" }?.1 ?? "",
                    better: parts.first { $0.0 == "BETTER" }?.1 ?? "",
                    tip: parts.first { $0.0 == "TIP" }?.1 ?? "")
    }

    /// The summary text and the practice points.
    public static func parseSummary(_ text: String) -> (summary: String, practise: [String]) {
        let parts = labelled(text, labels: ["SUMMARY", "PRACTISE", "PRACTICE"])
        guard !parts.isEmpty else { return (cleaned(text), []) }
        return (parts.filter { $0.0 == "SUMMARY" }.map(\.1).joined(separator: " "),
                parts.filter { $0.0 != "SUMMARY" }.map(\.1).filter { !$0.isEmpty })
    }

    /// ("LABEL", text) for each "LABEL:" found at a line start, in order. Text with no
    /// label before it is ignored; a label's text runs until the next label.
    static func labelled(_ text: String, labels: [String]) -> [(String, String)] {
        var out: [(String, String)] = []
        for raw in text.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            line = line.trimmingCharacters(in: CharacterSet(charactersIn: "*•-# ")).trimmingCharacters(in: .whitespaces)
            if let label = labels.first(where: { line.uppercased().hasPrefix($0 + ":") || line.uppercased().hasPrefix($0 + "*:") }) {
                let rest = line.drop(while: { $0 != ":" }).dropFirst()
                out.append((label, cleaned(String(rest))))
            } else if !line.isEmpty, !out.isEmpty {
                out[out.count - 1].1 = cleaned(out[out.count - 1].1 + " " + line)
            }
        }
        return out
    }

    static func cleaned(_ s: String) -> String {
        s.replacingOccurrences(of: "**", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "<>\"").union(.whitespaces))
    }

    // MARK: ⚠ check

    /// Moves written in `text` that aren't among `allowed`. Plain pawn moves like "e4" are
    /// skipped (they look the same as squares); captures, piece moves and castling are checked.
    public static func unknownMoves(in text: String, allowed: Set<String>) -> [String] {
        let known = Set(allowed.map(normalized))
        let pattern = #"(?<![A-Za-z0-9])(O-O-O|O-O|0-0-0|0-0|[KQRBN][a-h]?[1-8]?x?[a-h][1-8](=[QRBN])?|[a-h]x[a-h][1-8](=[QRBN])?|[a-h][18]=[QRBN])[+#]?(?![A-Za-z0-9])"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        var out: [String] = []
        for match in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let r = Range(match.range, in: text) else { continue }
            let token = String(text[r])
            if !known.contains(normalized(token)), !out.contains(token) { out.append(token) }
        }
        return out
    }

    static func normalized(_ san: String) -> String {
        san.replacingOccurrences(of: "0", with: "O").trimmingCharacters(in: CharacterSet(charactersIn: "+#!?"))
    }

    // MARK: Plain-words helpers

    static func name(_ side: Side) -> String { side == .white ? "White" : "Black" }

    static func pieceName(_ k: PieceKind) -> String {
        switch k {
        case .pawn: return "pawn"
        case .knight: return "knight"
        case .bishop: return "bishop"
        case .rook: return "rook"
        case .queen: return "queen"
        case .king: return "king"
        }
    }

    static func value(_ k: PieceKind) -> Int {
        switch k {
        case .pawn: return 1
        case .knight, .bishop: return 3
        case .rook: return 5
        case .queen: return 9
        case .king: return 0
        }
    }

    /// "14...Nxe5" or "15.Qa4+ c6 16.Qxe4" for a line starting at `position`.
    public static func numbered(_ sans: [String], from position: Position) -> String {
        var out: [String] = []
        var n = position.fullmoveNumber
        var white = position.sideToMove == .white
        for (i, s) in sans.enumerated() {
            if white { out.append("\(n).\(s)") }
            else if i == 0 { out.append("\(n)...\(s)") }
            else { out.append(s) }
            if !white { n += 1 }
            white.toggle()
        }
        return out.joined(separator: " ")
    }

    /// "the queen takes the knight on e4, giving check".
    static func describe(_ m: Move, in pos: Position) -> String {
        guard let piece = pos[m.from] else { return "a move" }
        let after = pos.applying(m)
        var s: String
        if pos.isCastling(m) {
            s = "castles " + (Square.file(m.to) > Square.file(m.from) ? "kingside" : "queenside")
        } else if pos.isEnPassant(m) {
            s = "the pawn takes the pawn en passant on \(Square.name(m.to))"
        } else if let victim = pos[m.to] {
            s = "the \(pieceName(piece.kind)) on \(Square.name(m.from)) takes the \(pieceName(victim.kind)) on \(Square.name(m.to))"
        } else {
            s = "the \(pieceName(piece.kind)) moves from \(Square.name(m.from)) to \(Square.name(m.to))"
        }
        if let p = m.promotion { s += " and becomes a \(pieceName(p))" }
        if after.isInCheck { s += after.legalMoves().isEmpty ? ", checkmate" : ", giving check" }
        return s
    }

    /// Short plain-words version of each ply in a line: "queen takes knight on e4 (check); …".
    static func describeLine(_ uci: [String], from position: Position, plies: Int) -> String {
        var pos = position
        var parts: [String] = []
        for u in uci.prefix(plies) {
            guard let m = pos.move(uci: u), let piece = pos[m.from] else { break }
            var s = "\(name(piece.side)) "
            if pos.isCastling(m) { s += "castles" }
            else if let v = pos[m.to] { s += "\(pieceName(piece.kind)) takes \(pieceName(v.kind)) on \(Square.name(m.to))" }
            else if pos.isEnPassant(m) { s += "pawn takes pawn en passant" }
            else { s += "\(pieceName(piece.kind)) to \(Square.name(m.to))" }
            pos = pos.applying(m)
            if pos.isInCheck { s += pos.legalMoves().isEmpty ? " (checkmate)" : " (check)" }
            parts.append(s)
        }
        return parts.joined(separator: "; ")
    }

    static func material(_ pos: Position, _ side: Side) -> Int {
        pos.board.compactMap { $0 }.filter { $0.side == side }.reduce(0) { $0 + value($1.kind) }
    }

    static func materialText(_ pos: Position) -> String {
        let d = material(pos, .white) - material(pos, .black)
        if d == 0 { return "equal" }
        return "\(d > 0 ? "White" : "Black") is ahead by \(abs(d)) point\(abs(d) == 1 ? "" : "s") (pawn 1, knight/bishop 3, rook 5, queen 9)"
    }

    /// "White: Kg1, Qb3, Rd1, …; Black: Ke8, …".
    static func pieceList(_ pos: Position) -> String {
        [Side.white, .black].map { side in
            let pieces = (0..<64).compactMap { sq -> (PieceKind, String)? in
                guard let p = pos[sq], p.side == side else { return nil }
                return (p.kind, (p.kind == .pawn ? "" : String(p.kind.letter)) + Square.name(sq))
            }
            .sorted { $0.0.rawValue > $1.0.rawValue }
            return "\(name(side)): " + pieces.map(\.1).joined(separator: ", ")
        }.joined(separator: "; ")
    }

    static func phase(_ pos: Position, ply: Int) -> String {
        let pieces = pos.board.compactMap { $0 }.filter { $0.kind != .pawn && $0.kind != .king }
        let points = pieces.reduce(0) { $0 + value($1.kind) }
        if points <= 26 { return "endgame" }
        return ply < 20 ? "opening" : "middlegame"
    }

    /// What the piece that makes `m` attacks afterwards, e.g. "the queen on b3 attacks the pawn on b7
    /// (not protected) and the pawn on f7 (protected)". Nil if it attacks nothing.
    static func attacks(_ m: Move, in pos: Position) -> String? {
        guard let piece = pos[m.from] else { return nil }
        let after = pos.applying(m)
        let sq = pos.isCastling(m) ? nil : m.to as Int?
        guard let from = sq else { return nil }
        // Only this piece of its side: the side's other pieces become enemy blockers.
        var only = after
        for s in 0..<64 where s != from {
            if let p = only[s], p.side == piece.side { only.board[s] = Piece(.pawn, piece.side.opposite) }
        }
        var targets: [String] = []
        for s in 0..<64 {
            guard let t = after[s], t.side != piece.side, only.isAttacked(s, by: piece.side) else { continue }
            if t.kind == .king { continue }   // check is already said
            let guarded = isProtected(s, side: t.side, in: after)
            targets.append("the \(pieceName(t.kind)) on \(Square.name(s)) (\(guarded ? "protected" : "not protected"))")
        }
        guard !targets.isEmpty else { return nil }
        let list = targets.count == 1 ? targets[0] : targets.dropLast().joined(separator: ", ") + " and " + targets.last!
        return "the \(pieceName(after[from]?.kind ?? piece.kind)) on \(Square.name(from)) attacks \(list)"
    }

    /// The kinds of `side`'s pieces that attack `sq`.
    static func attackerKinds(_ sq: Int, by side: Side, in pos: Position) -> [PieceKind] {
        var out: [PieceKind] = []
        for s in 0..<64 {
            guard let p = pos[s], p.side == side else { continue }
            var only = pos
            for t in 0..<64 where t != s {
                if let q = only[t], q.side == side { only.board[t] = Piece(.pawn, side.opposite) }
            }
            if only.isAttacked(sq, by: side) { out.append(p.kind) }
        }
        return out
    }

    /// Pieces of `side` (not the king) attacked by the other side and not protected.
    static func hangingPieces(of side: Side, in pos: Position) -> String {
        var found: [String] = []
        for sq in 0..<64 {
            guard let p = pos[sq], p.side == side, p.kind != .king else { continue }
            if pos.isAttacked(sq, by: side.opposite), !isProtected(sq, side: side, in: pos) {
                found.append("\(pieceName(p.kind)) on \(Square.name(sq))")
            }
        }
        return found.joined(separator: ", ")
    }

    /// Whether `side` defends `sq`: put an enemy piece there and see if `side` attacks it.
    static func isProtected(_ sq: Int, side: Side, in pos: Position) -> Bool {
        var p = pos
        p.board[sq] = Piece(.pawn, side.opposite)
        return p.isAttacked(sq, by: side)
    }

    /// `side`'s material lead (points) at the last quiet point of a line: after a move that
    /// captured nothing, or where the line goes on with a non-capture. So a half-finished
    /// exchange (a capture whose recapture is past the end of the line) never counts.
    static func settledMaterial(_ uci: [String], from position: Position, for side: Side) -> Int {
        var pos = position
        var settled = material(pos, side) - material(pos, side.opposite)
        let line = Array(uci.prefix(10))
        for (i, u) in line.enumerated() {
            guard let m = pos.move(uci: u) else { break }
            let captured = pos.isCapture(m)
            pos = pos.applying(m)
            let next = i + 1 < line.count ? pos.move(uci: line[i + 1]) : nil
            if next.map({ !pos.isCapture($0) }) ?? !captured {
                settled = material(pos, side) - material(pos, side.opposite)
            }
        }
        return settled
    }

    /// What the played move costs in material compared with the best line, both followed
    /// as Stockfish expects. Nil if they come out the same.
    static func materialCost(played: String, reply: [String], best: [String], from position: Position, for side: Side) -> String? {
        let mine = settledMaterial([played] + reply, from: position, for: side)
        let better = settledMaterial(best, from: position, for: side)
        let n = better - mine
        guard n != 0 else { return nil }
        let worth = n.magnitude == 1 ? "a pawn" : n.magnitude == 2 ? "two pawns" : n.magnitude == 3 ? "a knight or bishop"
            : n.magnitude == 5 ? "a rook" : n.magnitude == 9 ? "a queen" : "\(n.magnitude) points"
        return n > 0
            ? "Compared with the better move, if play goes on as Stockfish expects, \(name(side)) ends up with less material: worth \(worth)."
            : "Even so, if play goes on as Stockfish expects, \(name(side)) ends up with more material (worth \(worth)) than after the better move; the problem is the position, not material."
    }

    /// A winning chance in words, for beginners: "was about equal", "was clearly worse"…
    static func standing(_ win: Double) -> String {
        switch win {
        case 90...: return "was winning"
        case 65..<90: return "was clearly better"
        case 55..<65: return "was a bit better"
        case 45..<55: return "was about equal"
        case 35..<45: return "was a bit worse"
        case 10..<35: return "was clearly worse"
        default: return "was losing"
        }
    }
}

extension Array {
    /// The element at `i`, or nil when out of range.
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
