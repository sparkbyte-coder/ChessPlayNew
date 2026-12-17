import Testing
@testable import ChessCore

/// Small seeded generator so the tests are repeatable.
private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

@Test(arguments: Endgame.allCases)
func randomEndgamePositionsAreFair(_ endgame: Endgame) {
    var rng = SplitMix64(state: 42)
    var fens = Set<String>()
    for i in 0..<200 {
        let attacker: Side = i.isMultiple(of: 2) ? .white : .black
        let pos = endgame.randomPosition(attacker: attacker, using: &rng)
        let fen = pos.fen
        fens.insert(fen)

        // Round-trips through FEN, so the app can load it like any other position.
        #expect(Position(fen: fen) != nil, "bad FEN \(fen)")
        #expect(pos.sideToMove == attacker)

        // Exactly the right material.
        let mine = pos.board.compactMap { $0 }.filter { $0.side == attacker && $0.kind != .king }.map(\.kind)
        #expect(mine.sorted { $0.rawValue < $1.rawValue } == endgame.pieces.sorted { $0.rawValue < $1.rawValue })
        let theirs = pos.board.compactMap { $0 }.filter { $0.side != attacker }
        #expect(theirs.count == 1 && theirs[0].kind == .king)

        // Fair: lone king off the edge, not in check, kings apart, attacker can move, no mate in one.
        let defKing = pos.kingSquare(attacker.opposite)!
        #expect((1...6).contains(Square.file(defKing)) && (1...6).contains(Square.rank(defKing)))
        #expect(!pos.isAttacked(defKing, by: attacker))
        #expect(Endgame.distance(defKing, pos.kingSquare(attacker)!) >= 3)
        #expect(!pos.legalMoves().isEmpty)
        #expect(!pos.legalMoves().contains { m in
            let n = pos.applying(m); return n.isInCheck && n.legalMoves().isEmpty
        }, "mate in one in \(fen)")

        if endgame == .twoBishops {
            let bishops = (0..<64).filter { pos[$0]?.kind == .bishop }
            #expect(Square.isDark(bishops[0]) != Square.isDark(bishops[1]), "same-colour bishops in \(fen)")
        }
    }
    // A new position each time, not the same few.
    #expect(fens.count > 190)
}
