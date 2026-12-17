import Foundation

public enum GameResult: Sendable, Equatable {
    case ongoing
    case checkmate(winner: Side)
    case stalemate
    case fiftyMoveRule
    case threefoldRepetition
    case insufficientMaterial
    case resignation(winner: Side)
    /// A loaded game that ended off the board (on time, by resignation, by agreement…), as its
    /// PGN says. `reason` is e.g. "on time" or "by agreement", or empty if unknown.
    case recorded(winner: Side?, reason: String)

    public var isOver: Bool { self != .ongoing }

    /// PGN result tag value.
    public var pgn: String {
        switch self {
        case .ongoing: return "*"
        case .checkmate(let w), .resignation(let w): return w == .white ? "1-0" : "0-1"
        case .recorded(let w?, _): return w == .white ? "1-0" : "0-1"
        default: return "1/2-1/2"
        }
    }

    public var description: String {
        switch self {
        case .ongoing: return ""
        case .checkmate(let w): return "\(w == .white ? "White" : "Black") won by checkmate"
        case .stalemate: return "Draw by stalemate"
        case .fiftyMoveRule: return "Draw by the 50-move rule"
        case .threefoldRepetition: return "Draw by threefold repetition"
        case .insufficientMaterial: return "Draw by insufficient material"
        case .resignation(let w): return "\(w == .white ? "White" : "Black") won by resignation"
        case .recorded(let w?, let reason):
            return "\(w == .white ? "White" : "Black") won" + (reason.isEmpty ? "" : " \(reason)")
        case .recorded(nil, let reason): return reason.isEmpty ? "Draw" : "Draw \(reason)"
        }
    }
}

/// A game as a list of moves from a starting position.
public struct Game: Sendable {
    public private(set) var positions: [Position]
    public private(set) var moves: [Move] = []
    public private(set) var sans: [String] = []
    public var resignation: Side? = nil   // side that resigned
    /// PGN header tags of a loaded game (White, Black, Result, Event…). Empty for games played here.
    public var tags: [String: String] = [:]

    /// The result written in a loaded PGN's Result tag, if it says the game is over.
    public var recordedResult: String? {
        guard let r = tags["Result"], ["1-0", "0-1", "1/2-1/2"].contains(r) else { return nil }
        return r
    }

    public init(start: Position = .start) {
        positions = [start]
    }

    public var startPosition: Position { positions[0] }
    public var current: Position { positions[positions.count - 1] }
    public var lastMove: Move? { moves.last }

    @discardableResult
    public mutating func play(_ m: Move) -> Bool {
        guard !result.isOver, current.legalMoves().contains(m) else { return false }
        sans.append(current.san(m))
        positions.append(current.applying(m))
        moves.append(m)
        return true
    }

    public mutating func undo() {
        guard !moves.isEmpty else { return }
        moves.removeLast(); sans.removeLast(); positions.removeLast()
        tags["Result"] = nil; tags["Termination"] = nil
        resignation = nil
    }

    /// Drops every move after `ply` (take-back). Also clears a resignation.
    public mutating func truncate(toPly ply: Int) {
        let keep = min(max(0, ply), moves.count)
        positions.removeSubrange((keep + 1)...)
        moves.removeSubrange(keep...)
        if keep < sans.count { tags["Result"] = nil; tags["Termination"] = nil }
        sans.removeSubrange(keep...)
        resignation = nil
    }

    public var result: GameResult {
        if let r = resignation { return .resignation(winner: r.opposite) }
        let pos = current
        if pos.legalMoves().isEmpty {
            return pos.isInCheck ? .checkmate(winner: pos.sideToMove.opposite) : .stalemate
        }
        if pos.hasInsufficientMaterial { return .insufficientMaterial }
        if pos.halfmoveClock >= 100 { return .fiftyMoveRule }
        let key = pos.repetitionKey
        if positions.filter({ $0.repetitionKey == key }).count >= 3 { return .threefoldRepetition }
        if let r = recordedResult {
            return .recorded(winner: r == "1-0" ? .white : r == "0-1" ? .black : nil,
                             reason: Self.endReason(tags["Termination"]))
        }
        return .ongoing
    }

    /// How a game ended, from a PGN Termination tag (chess.com: "PlayerOne won on time",
    /// "Game drawn by agreement"; lichess: "Time forfeit").
    static func endReason(_ termination: String?) -> String {
        guard let t = termination?.lowercased() else { return "" }
        if t.contains("on time") || t.contains("time forfeit") { return "on time" }
        if t.contains("resignation") { return "by resignation" }
        if t.contains("abandon") { return "by abandonment" }
        if t.contains("checkmate") { return "by checkmate" }
        if let r = t.range(of: "drawn by ") { return "by " + t[r.upperBound...].trimmingCharacters(in: .whitespaces) }
        return ""
    }

    /// The UCI `position` command for this game.
    public var uciPositionCommand: String {
        let base = startPosition.fen == Position.startFEN ? "position startpos" : "position fen \(startPosition.fen)"
        return moves.isEmpty ? base : base + " moves " + moves.map(\.uci).joined(separator: " ")
    }

    /// PGN text with the given header tags.
    public func pgn(white: String, black: String, event: String = "Casual game", date: Date = Date()) -> String {
        let df = DateFormatter(); df.dateFormat = "yyyy.MM.dd"
        var tags = [
            ("Event", event), ("Site", "ChessPlay"), ("Date", df.string(from: date)),
            ("Round", "-"), ("White", white), ("Black", black), ("Result", result.pgn),
        ]
        if startPosition.fen != Position.startFEN {
            tags += [("SetUp", "1"), ("FEN", startPosition.fen)]
        }
        var out = tags.map { "[\($0.0) \"\($0.1)\"]" }.joined(separator: "\n") + "\n\n"
        var tokens: [String] = []
        for (i, san) in sans.enumerated() {
            let pos = positions[i]
            if pos.sideToMove == .white { tokens.append("\(pos.fullmoveNumber).") }
            else if i == 0 { tokens.append("\(pos.fullmoveNumber)...") }
            tokens.append(san)
        }
        tokens.append(result.pgn)
        // Wrap at ~80 columns.
        var line = ""
        for t in tokens {
            if line.count + t.count + 1 > 80 { out += line + "\n"; line = "" }
            line += line.isEmpty ? t : " " + t
        }
        return out + line + "\n"
    }
}
