/// Basic mating endgames, set up as a fresh random position each time.
public enum Endgame: String, CaseIterable, Identifiable, Sendable {
    case queen, rook, twoRooks, twoBishops, bishopKnight

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .queen: return "Queen mate"
        case .rook: return "Rook mate"
        case .twoRooks: return "Two rooks"
        case .twoBishops: return "Two bishops"
        case .bishopKnight: return "Bishop + knight"
        }
    }

    /// Material, written like "K + Q vs K".
    public var material: String {
        "K + " + pieces.map { String($0.letter) }.joined(separator: " + ") + " vs K"
    }

    public var hint: String {
        switch self {
        case .queen: return "Push the king to the edge with the queen a knight's move away. Watch for stalemate"
        case .rook: return "Use the rook to cut the king off, then bring your king up and use the opposition"
        case .twoRooks: return "The ladder: the rooks take turns checking, pushing the king to the edge"
        case .twoBishops: return "Bishops side by side make a wall. Drive the king to a corner"
        case .bishopKnight: return "Hard: mate only in a corner of the bishop's colour, using the W manoeuvre"
        }
    }

    /// True for the harder endgames.
    public var isHard: Bool { self == .bishopKnight }

    /// The attacker's pieces besides the king.
    public var pieces: [PieceKind] {
        switch self {
        case .queen: return [.queen]
        case .rook: return [.rook]
        case .twoRooks: return [.rook, .rook]
        case .twoBishops: return [.bishop, .bishop]
        case .bishopKnight: return [.bishop, .knight]
        }
    }

    /// A random position for this endgame: `attacker` has the pieces and the move.
    ///
    /// Every position is a fair exercise: legal, the lone king not on the edge and not in check,
    /// the kings at least three squares apart, no piece next to the lone king (so none hangs),
    /// the bishops on opposite colours, and no mate in one.
    public func randomPosition<R: RandomNumberGenerator>(attacker: Side, using rng: inout R) -> Position {
        let defender = attacker.opposite
        while true {
            var board = [Piece?](repeating: nil, count: 64)
            // Lone king: away from the edge, so there's work to do.
            let defKing = Square.make(file: Int.random(in: 1...6, using: &rng), rank: Int.random(in: 1...6, using: &rng))
            board[defKing] = Piece(.king, defender)

            var free = (0..<64).filter { $0 != defKing }
            func take(_ ok: (Int) -> Bool) -> Int? {
                let options = free.filter(ok)
                guard let sq = options.randomElement(using: &rng) else { return nil }
                free.removeAll { $0 == sq }
                return sq
            }

            guard let attKing = take({ Self.distance($0, defKing) >= 3 }) else { continue }
            board[attKing] = Piece(.king, attacker)

            var firstBishopDark: Bool?
            var placedAll = true
            for kind in pieces {
                let sq = take { sq in
                    guard Self.distance(sq, defKing) >= 2 else { return false }   // not next to the lone king
                    if kind == .bishop, let dark = firstBishopDark { return Square.isDark(sq) != dark }
                    return true
                }
                guard let sq else { placedAll = false; break }
                if kind == .bishop { firstBishopDark = Square.isDark(sq) }
                board[sq] = Piece(kind, attacker)
            }
            guard placedAll else { continue }

            var pos = Position.start
            pos.board = board
            pos.sideToMove = attacker
            pos.castling = []
            pos.epSquare = nil
            pos.halfmoveClock = 0
            pos.fullmoveNumber = 1

            // The lone king may not be in check with the attacker to move.
            guard !pos.isAttacked(defKing, by: attacker) else { continue }
            // No mate in one: that's no exercise.
            let mateInOne = pos.legalMoves().contains { m in
                let next = pos.applying(m)
                return next.isInCheck && next.legalMoves().isEmpty
            }
            guard !mateInOne else { continue }
            return pos
        }
    }

    public func randomPosition(attacker: Side) -> Position {
        var rng = SystemRandomNumberGenerator()
        return randomPosition(attacker: attacker, using: &rng)
    }

    /// King-move distance between two squares.
    static func distance(_ a: Int, _ b: Int) -> Int {
        max(abs(Square.file(a) - Square.file(b)), abs(Square.rank(a) - Square.rank(b)))
    }
}
