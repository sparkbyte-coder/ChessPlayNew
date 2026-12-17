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

    /// Lichess: 50 + 50 · (2 / (1 + e^(−0.00368208 · cp)) − 1).
    public static func winPercent(cp: Int) -> Double {
        let c = Double(max(-1000, min(1000, cp)))
        return 50 + 50 * (2 / (1 + exp(-0.00368208 * c)) - 1)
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

public enum MoveVerdict: String, Codable, Sendable, Comparable, CaseIterable {
    case best, good, inaccuracy, mistake, blunder

    private var rank: Int { Self.allCases.firstIndex(of: self)! }
    public static func < (a: Self, b: Self) -> Bool { a.rank < b.rank }

    /// "?!", "?", "??" or "".
    public var symbol: String {
        switch self {
        case .inaccuracy: return "?!"
        case .mistake: return "?"
        case .blunder: return "??"
        default: return ""
        }
    }

    public var title: String {
        switch self {
        case .best: return "Best"
        case .good: return "Good"
        case .inaccuracy: return "Inaccuracy"
        case .mistake: return "Mistake"
        case .blunder: return "Blunder"
        }
    }

    /// Lichess thresholds on the drop in winning chance (percentage points).
    public static func forDrop(_ drop: Double) -> MoveVerdict {
        drop >= 15 ? .blunder : drop >= 10 ? .mistake : drop >= 5 ? .inaccuracy : .good
    }
}

public enum MoveFlag: String, Codable, Sendable {
    /// In the opening book.
    case book
    /// The best move, and every other move was much worse.
    case onlyMove
    /// A forced mate was there and this move let it go.
    case missedMate
}

public struct MoveReview: Codable, Sendable, Equatable {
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
    /// Typical (median) depth reached per position; 0 for a quick timed check.
    /// (Reviews saved before depth was recorded don't load and are redone.)
    public let depth: Int

    public init(game: Game, evals: [PositionEval], bookPlies: Set<Int> = [],
                engine: String = "Stockfish", depth: Int = 0) {
        precondition(evals.count == game.positions.count, "one evaluation per position")
        self.positions = evals
        self.engine = engine
        self.depth = depth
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
            if before.score.hasMate(for: mover), !after.score.hasMate(for: mover), after.score.win(for: mover) < 100 {
                flags.insert(.missedMate)
            }
            if isBest, before.lines.count >= 2,
               before.lines[0].score.win(for: mover) - before.lines[1].score.win(for: mover) >= 15 {
                flags.insert(.onlyMove)
            }

            var verdict: MoveVerdict = isBest ? .best : MoveVerdict.forDrop(drop)
            if flags.contains(.book) { verdict = min(verdict, .good) }
            if flags.contains(.missedMate) { verdict = max(verdict, .mistake) }

            let accuracy = isBest ? 100 : max(0, min(100, 103.1668 * exp(-0.04354 * drop) - 3.1669))
            out.append(MoveReview(
                ply: i, san: game.sans[i], side: mover, verdict: verdict, flags: flags,
                winBefore: winBefore, winAfter: isBest ? max(winAfter, winBefore) : winAfter,
                accuracy: accuracy, best: bestLine, reply: after.lines.first,
                scoreBefore: before.score, scoreAfter: after.score))
        }
        moves = out
    }

    /// Mean move accuracy for `side`, or nil if it made no moves.
    public func accuracy(for side: Side) -> Double? {
        let a = moves.filter { $0.side == side }.map(\.accuracy)
        return a.isEmpty ? nil : a.reduce(0, +) / Double(a.count)
    }

    /// Counts of inaccuracies, mistakes and blunders for `side`.
    public func count(_ verdict: MoveVerdict, for side: Side) -> Int {
        moves.filter { $0.side == side && $0.verdict == verdict }.count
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
