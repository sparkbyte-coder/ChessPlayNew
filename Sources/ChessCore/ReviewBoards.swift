import Foundation

/// A board the AI chose to show with a comment: which of Stockfish's lines (or just the
/// position), plus arrows and highlighted squares. The app draws it; the moves always come
/// from Stockfish, never from the AI.
public struct MoveBoard: Codable, Sendable, Equatable {
    public enum Show: String, Codable, Sendable, CaseIterable {
        /// The position before the move, with Stockfish's better line.
        case better
        /// The position after the move, with Stockfish's line from there (what it allows / what comes next).
        case reply
        /// The position after the move, no line.
        case position
    }
    public struct Arrow: Codable, Sendable, Equatable, Hashable {
        public let from: Int
        public let to: Int
        public init(from: Int, to: Int) { self.from = from; self.to = to }
    }

    public var show: Show
    /// Drawn on the board's first position.
    public var arrows: [Arrow]
    public var highlights: [Int]

    public init(show: Show, arrows: [Arrow] = [], highlights: [Int] = []) {
        self.show = show; self.arrows = arrows; self.highlights = highlights
    }

    /// The position the board starts from and Stockfish's moves to step through.
    public struct Line: Sendable, Equatable {
        public let start: Position
        public let moves: [Move]
        public let sans: [String]
        /// Ply of `start` in the game, for move numbers.
        public let startPly: Int
    }

    public func line(for m: MoveReview, game: Game, plies: Int) -> Line? {
        let (start, startPly, uci): (Position, Int, [String]) = switch show {
        case .better: (game.positions[m.ply], m.ply, m.best?.uci ?? [])
        case .reply: (game.positions[m.ply + 1], m.ply + 1, m.reply?.uci ?? [])
        case .position: (game.positions[m.ply + 1], m.ply + 1, [])
        }
        if show != .position && uci.isEmpty { return nil }
        var pos = start
        var moves: [Move] = [], sans: [String] = []
        for u in uci.prefix(plies) {
            guard let mv = pos.move(uci: u) else { break }
            moves.append(mv); sans.append(pos.san(mv))
            pos = pos.applying(mv)
        }
        return Line(start: start, moves: moves, sans: sans, startPly: startPly)
    }

    /// Reads the AI's board ({"show", "arrows": [{"from", "to"}], "highlight": [...]}) and keeps only
    /// what is true on the board: a line that exists, arrows that are moves of the line or real
    /// attacks, squares that exist. Nil for "none" or a line Stockfish doesn't have.
    public static func validated(_ raw: Any?, for m: MoveReview, game: Game, plies: Int) -> MoveBoard? {
        guard let d = raw as? [String: Any], let s = d["show"] as? String, let show = Show(rawValue: s) else { return nil }
        var board = MoveBoard(show: show)
        guard let line = board.line(for: m, game: game, plies: plies) else { return nil }
        var positions = [line.start]
        for mv in line.moves { positions.append(positions.last!.applying(mv)) }
        var arrows: [Arrow] = []
        for a in d["arrows"] as? [[String: Any]] ?? [] {
            guard let f = (a["from"] as? String).flatMap({ Square.parse($0[...]) }),
                  let t = (a["to"] as? String).flatMap({ Square.parse($0[...]) }), f != t else { continue }
            let ok = line.moves.contains { $0.from == f && $0.to == t }
                || positions.contains { attacks(from: f, to: t, in: $0) }
            if ok, !arrows.contains(Arrow(from: f, to: t)) { arrows.append(Arrow(from: f, to: t)) }
        }
        board.arrows = Array(arrows.prefix(3))
        var squares: [Int] = []
        for h in d["highlight"] as? [String] ?? [] {
            if let sq = Square.parse(h[...]), !squares.contains(sq) { squares.append(sq) }
        }
        board.highlights = Array(squares.prefix(4))
        return board
    }

    /// Whether the piece on `from` attacks (or defends) `to`, counting only that piece.
    static func attacks(from: Int, to: Int, in pos: Position) -> Bool {
        guard let p = pos[from] else { return false }
        var only = pos
        for s in 0..<64 where s != from {
            if let q = only[s], q.side == p.side { only.board[s] = Piece(.pawn, p.side.opposite) }
        }
        if p.kind == .pawn {
            // Pawns attack diagonally forward, which isAttacked already knows; pushes aren't attacks.
            return only.isAttacked(to, by: p.side)
        }
        return only.isAttacked(to, by: p.side)
    }
}
