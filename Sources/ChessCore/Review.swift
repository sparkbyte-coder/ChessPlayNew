import Foundation

// Game review: turns Stockfish's evaluation of every position into verdicts per move
// (?! ? ??), accuracy per side and the key moments to explain. Pure and unit-tested;
// the app runs the engine and hands the results in here.
// Formulas and thresholds follow Lichess (see docs/ai-analysis-design.md).

/// An evaluation, always from White's point of view.
public struct EngineScore: Codable, Sendable, Equatable {
    /// Centipawns (nil for mate or a finished game).
    public let cp: Int?
    /// Moves to mate: positive = White mates, negative = Black mates.
    public let mate: Int?
    /// White's winning chance, 0…100.
    public let whiteWin: Double

    public init(cp: Int) {
        self.cp = cp; mate = nil; whiteWin = Self.winPercent(cp: cp)
    }
    public init(mate: Int) {
        cp = nil; self.mate = mate; whiteWin = mate > 0 ? 100 : 0
    }
    /// A finished position: `winner` nil means a draw.
    public init(finishedWith winner: Side?) {
        cp = nil; mate = nil
        whiteWin = winner == .white ? 100 : winner == .black ? 0 : 50
    }

    /// Winning chance for `side`, 0…100.
    public func win(for side: Side) -> Double { side == .white ? whiteWin : 100 - whiteWin }

    /// True if `side` has a forced mate.
    public func hasMate(for side: Side) -> Bool {
        guard let mate else { return false }
        return side == .white ? mate > 0 : mate < 0
    }

    /// Lichess's curve, 50 + 50 · (2 / (1 + e^(−k · cp)) − 1), but steeper (k = 0.0055 instead
    /// of 0.00368): calibrated so accuracy and move classes come close to chess.com's Game Review.
    public static let winCurve = 0.0055
    public static func winPercent(cp: Int) -> Double {
        let c = Double(max(-1000, min(1000, cp)))
        return 50 + 50 * (2 / (1 + exp(-winCurve * c)) - 1)
    }

    /// Short text like "+1.25", "−0.40", "M3", "−M2".
    public var text: String {
        if let mate { return (mate > 0 ? "M" : "−M") + "\(abs(mate))" }
        guard let cp else { return whiteWin == 100 ? "1-0" : whiteWin == 0 ? "0-1" : "½-½" }
        return (cp > 0 ? "+" : cp < 0 ? "−" : "") + String(format: "%.2f", Double(abs(cp)) / 100)
    }
}

/// One of Stockfish's lines from a position.
public struct EngineLine: Codable, Sendable, Equatable {
    public let score: EngineScore
    public let uci: [String]
    public let sans: [String]

    public init(score: EngineScore, uci: [String], from position: Position) {
        self.score = score
        self.uci = uci
        self.sans = Self.sanLine(uci, from: position)
    }

    /// UCI moves to SAN, stopping at the first one that isn't legal.
    public static func sanLine(_ uci: [String], from position: Position) -> [String] {
        var pos = position
        var out: [String] = []
        for u in uci {
            guard let m = pos.move(uci: u) else { break }
            out.append(pos.san(m))
            pos = pos.applying(m)
        }
        return out
    }
}

/// Stockfish's view of one position of the game.
public struct PositionEval: Codable, Sendable, Equatable {
    /// The best line's score, or the result if the game is over here.
    public let score: EngineScore
    /// Best lines, best first (empty when the game is over here).
    public let lines: [EngineLine]

    public init(score: EngineScore, lines: [EngineLine]) {
        self.score = score; self.lines = lines
    }
}

/// How good a move was, best first, in the style of chess.com's Game Review.
public enum MoveVerdict: String, Codable, Sendable, Comparable, CaseIterable {
    case brilliant, great, best, excellent, good, book, inaccuracy, mistake, miss, blunder

    private var rank: Int { Self.allCases.firstIndex(of: self)! }
    public static func < (a: Self, b: Self) -> Bool { a.rank < b.rank }

    /// Inaccuracy or worse.
    public var isError: Bool { self >= .inaccuracy }

    /// Annotation symbol: "!!", "!", "?!", "?", "??", or "" for the quiet classes.
    public var symbol: String {
        switch self {
        case .brilliant: return "!!"
        case .great: return "!"
        case .inaccuracy: return "?!"
        case .mistake, .miss: return "?"
        case .blunder: return "??"
        default: return ""
        }
    }

    public var title: String {
        switch self {
        case .brilliant: return "Brilliant"
        case .great: return "Great"
        case .best: return "Best"
        case .excellent: return "Excellent"
        case .good: return "Good"
        case .book: return "Book"
        case .inaccuracy: return "Inaccuracy"
        case .mistake: return "Mistake"
        case .miss: return "Miss"
        case .blunder: return "Blunder"
        }
    }

    /// Thresholds on the drop in winning chance (percentage points) for a move that isn't
    /// Stockfish's first choice: 2 / 5 / 10 / 20, as chess.com's expected-points bands.
    public static func forDrop(_ drop: Double) -> MoveVerdict {
        drop >= 20 ? .blunder : drop >= 10 ? .mistake : drop >= 5 ? .inaccuracy : drop >= 2 ? .good : .excellent
    }
}

public enum MoveFlag: String, Codable, Sendable {
    /// In the opening book.
    case book
    /// The best move, and every other move was much worse.
    case onlyMove
    /// A forced mate was there and this move let it go.
    case missedMate
    /// Gives up material (net, after Stockfish's best reply line) for a good position.
    case sacrifice
    /// No real choice: the only legal move, or the opponent already has a forced mate. Not
    /// labelled, counted in the move table, or counted in accuracy.
    case forced
}

public struct MoveReview: Codable, Sendable, Equatable {
    /// Worth a label and a board badge: Brilliant, Great, Best and the errors, unless forced.
    public var isNotable: Bool {
        !flags.contains(.forced) && ![.excellent, .good, .book].contains(verdict)
    }
    /// Why the move was forced, in words ("the only legal move", "Black has mate in 3"), or nil.
    public var forcedReason: String? {
        guard flags.contains(.forced) else { return nil }
        if let m = scoreBefore.mate, scoreBefore.hasMate(for: side.opposite) {
            return "\(side.opposite == .white ? "White" : "Black") has mate in \(abs(m))"
        }
        return "the only legal move"
    }

    /// 0-based index of the move: played from `game.positions[ply]`.
    public let ply: Int
    public let san: String
    public let side: Side
    public let verdict: MoveVerdict
    public let flags: Set<MoveFlag>
    /// The mover's winning chance with best play before the move, and after the move played.
    public let winBefore: Double
    public let winAfter: Double
    /// How much winning chance the move gave away (≥ 0).
    public var drop: Double { max(0, winBefore - winAfter) }
    /// Lichess move accuracy, 0…100.
    public let accuracy: Double
    /// Stockfish's best line from the position before the move.
    public let best: EngineLine?
    /// Stockfish's best line after the move played: how the opponent should answer.
    public let reply: EngineLine?
    public let scoreBefore: EngineScore
    public let scoreAfter: EngineScore
}

/// How much the review explains, by the player's strength.
public enum ReviewLevel: String, Codable, Sendable, CaseIterable, Identifiable {
    case beginner, intermediate, advanced, superGM

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .beginner: return "Beginner"
        case .intermediate: return "Intermediate"
        case .advanced: return "Advanced"
        case .superGM: return "Super GM"
        }
    }

    /// How many key moments to explain (nil = all that qualify).
    public var momentCount: Int? {
        switch self {
        case .beginner: return 3
        case .intermediate: return 5
        case .advanced: return 8
        case .superGM: return nil
        }
    }

    /// The smallest error worth explaining at this level.
    public var minimumVerdict: MoveVerdict {
        switch self {
        case .beginner, .intermediate: return .mistake
        case .advanced, .superGM: return .inaccuracy
        }
    }
}

/// The whole game reviewed.
public struct GameReview: Codable, Sendable, Equatable {
    public let moves: [MoveReview]
    /// Stockfish's evaluation of every position (one more than moves).
    public let positions: [PositionEval]
    public let engine: String
    /// Version of the move classification; saved reviews from another version don't load
    /// and are redone.
    public let classification: Int
    public static let classificationVersion = 6
    /// Typical (median) depth reached per position; 0 for a quick timed check.
    /// (Reviews saved before depth was recorded don't load and are redone.)
    public let depth: Int

    public init(game: Game, evals: [PositionEval], bookPlies: Set<Int> = [],
                engine: String = "Stockfish", depth: Int = 0) {
        precondition(evals.count == game.positions.count, "one evaluation per position")
        self.positions = evals
        self.engine = engine
        self.depth = depth
        self.classification = Self.classificationVersion
        var out: [MoveReview] = []
        for i in 0..<game.moves.count {
            let before = evals[i], after = evals[i + 1]
            let mover = game.positions[i].sideToMove
            let played = game.moves[i].uci
            let bestLine = before.lines.first
            let isBest = bestLine?.uci.first == played
            let winBefore = before.score.win(for: mover)
            let winAfter = after.score.win(for: mover)
            let drop = max(0, winBefore - winAfter)

            var flags: Set<MoveFlag> = []
            if bookPlies.contains(i) { flags.insert(.book) }
            if before.score.hasMate(for: mover.opposite) || game.positions[i].legalMoves().count == 1 {
                flags.insert(.forced)
            }
            if before.score.hasMate(for: mover), !after.score.hasMate(for: mover), after.score.win(for: mover) < 100 {
                flags.insert(.missedMate)
            }
            // The only good move: not a plain recapture, and not in a position that's won anyway.
            let recapture = i > 0 && game.moves[i].to == game.moves[i - 1].to && game.positions[i - 1].isCapture(game.moves[i - 1])
            if isBest, !recapture, winBefore < 90, before.lines.count >= 2,
               before.lines[0].score.win(for: mover) - before.lines[1].score.win(for: mover) >= 15 {
                flags.insert(.onlyMove)
            }

            // Gave up material for nothing visible right away, yet kept a good position.
            let playedLine = [played] + (after.lines.first?.uci ?? [])
            let materialNow = ReviewPrompts.material(game.positions[i], mover)
                - ReviewPrompts.material(game.positions[i], mover.opposite)
            // (Not when already completely winning, unless the sacrifice forces mate.)
            if drop < 2, winAfter >= 50, winBefore < 97 || after.score.hasMate(for: mover),
               ReviewPrompts.settledMaterial(playedLine, from: game.positions[i], for: mover) <= materialNow - 2 {
                flags.insert(.sacrifice)
            }
            // The opponent's last move was a blunder this move could punish.
            let opponentErred = out.last.map { $0.verdict == .blunder } ?? false

            var verdict: MoveVerdict = isBest ? .best : MoveVerdict.forDrop(drop)
            if flags.contains(.book) {
                verdict = verdict.isError ? verdict : .book
            } else if flags.contains(.sacrifice) {
                verdict = .brilliant
            } else if flags.contains(.onlyMove) {
                verdict = .great
            }
            // A miss: let a mate or the opponent's error go, without ending up worse.
            if winAfter >= 45,
               flags.contains(.missedMate) || (verdict.isError && opponentErred && winBefore >= 60) {
                verdict = .miss
            }

            let accuracy = isBest ? 100 : max(0, min(100, 103.1668 * exp(-0.04354 * drop) - 3.1669))
            out.append(MoveReview(
                ply: i, san: game.sans[i], side: mover, verdict: verdict, flags: flags,
                winBefore: winBefore, winAfter: isBest ? max(winAfter, winBefore) : winAfter,
                accuracy: accuracy, best: bestLine, reply: after.lines.first,
                scoreBefore: before.score, scoreAfter: after.score))
        }
        moves = out
    }

    /// Game accuracy for `side` (0…100), or nil if it made no moves: the average of the
    /// arithmetic and harmonic means of the move accuracies, as Lichess does, so a few big
    /// errors weigh more than many small ones.
    /// Forced moves (no real choice) are left out.
    public func accuracy(for side: Side) -> Double? {
        let mine = moves.filter { $0.side == side }
        let chosen = mine.filter { !$0.flags.contains(.forced) }
        let a = (chosen.isEmpty ? mine : chosen).map(\.accuracy)
        guard !a.isEmpty else { return nil }
        let mean = a.reduce(0, +) / Double(a.count)
        // Each move counts as at least 10 here: otherwise one move at 0 (a winning game thrown
        // away in one move) pulls the harmonic mean to almost nothing and the game's accuracy with it.
        let harmonic = Double(a.count) / a.reduce(0) { $0 + 1 / max($1, 10) }
        return (mean + harmonic) / 2
    }

    /// How many of `side`'s moves got `verdict` (forced moves aren't counted).
    public func count(_ verdict: MoveVerdict, for side: Side) -> Int {
        moves.filter { $0.side == side && $0.verdict == verdict && !$0.flags.contains(.forced) }.count
    }

    /// The moves worth explaining for `side` at `level`: the biggest errors, in game order.
    public func keyMoments(for side: Side, level: ReviewLevel) -> [MoveReview] {
        let candidates = moves
            .filter { $0.side == side && $0.verdict >= level.minimumVerdict }
            .sorted { $0.drop > $1.drop }
        let picked = level.momentCount.map { Array(candidates.prefix($0)) } ?? candidates
        return picked.sorted { $0.ply < $1.ply }
    }
}
