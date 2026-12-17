import Testing
import ChessCore

// Reference counts from https://www.chessprogramming.org/Perft_Results
@Suite struct PerftTests {
    @Test func startPosition() {
        let p = Position.start
        #expect(p.perft(1) == 20)
        #expect(p.perft(2) == 400)
        #expect(p.perft(3) == 8902)
        #expect(p.perft(4) == 197281)
    }

    @Test func kiwipete() {
        let p = Position(fen: "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1")!
        #expect(p.perft(1) == 48)
        #expect(p.perft(2) == 2039)
        #expect(p.perft(3) == 97862)
    }

    @Test func position3() {
        let p = Position(fen: "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1")!
        #expect(p.perft(4) == 43238)
    }

    @Test func position4() {
        let p = Position(fen: "r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1")!
        #expect(p.perft(3) == 9467)
    }

    @Test func position5() {
        let p = Position(fen: "rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8")!
        #expect(p.perft(3) == 62379)
    }
}

@Suite struct NotationTests {
    @Test func fenRoundTrip() {
        let fen = "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1"
        #expect(Position(fen: fen)!.fen == fen)
    }

    @Test func sanBasics() {
        var g = Game()
        for u in ["e2e4", "e7e5", "g1f3", "b8c6", "f1b5", "g8f6", "e1g1"] {
            let ok = g.play(g.current.move(uci: u)!)
            #expect(ok)
        }
        #expect(g.sans == ["e4", "e5", "Nf3", "Nc6", "Bb5", "Nf6", "O-O"])
    }

    @Test func scholarsMate() {
        var g = Game()
        for u in ["e2e4", "e7e5", "f1c4", "b8c6", "d1h5", "g8f6", "h5f7"] {
            g.play(g.current.move(uci: u)!)
        }
        #expect(g.sans.last == "Qxf7#")
        #expect(g.result == .checkmate(winner: .white))
    }

    @Test func disambiguation() {
        let p = Position(fen: "4k3/8/8/8/8/8/4K3/R6R w - - 0 1")!
        // Ra1-d1 vs Rh1-d1
        #expect(p.san(p.move(uci: "a1d1")!) == "Rad1")
        let q = Position(fen: "4k3/8/8/R7/8/8/8/R3K3 w - - 0 1")!
        #expect(q.san(q.move(uci: "a1a3")!) == "R1a3")
    }

    @Test func enPassantAndPromotion() {
        let p = Position(fen: "4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1")!
        #expect(p.san(p.move(uci: "e5d6")!) == "exd6")
        let q = Position(fen: "4k3/1P6/8/8/8/8/8/4K3 w - - 0 1")!
        #expect(q.san(q.move(uci: "b7b8q")!) == "b8=Q+")
    }

    @Test func insufficientMaterial() {
        #expect(Position(fen: "4k3/8/8/8/8/8/8/4KB2 w - - 0 1")!.hasInsufficientMaterial)
        #expect(!Position(fen: "4k3/8/8/8/8/8/8/4KR2 w - - 0 1")!.hasInsufficientMaterial)
    }

    @Test func repetition() {
        var g = Game()
        for _ in 0..<2 {
            for u in ["g1f3", "g8f6", "f3g1", "f6g8"] { g.play(g.current.move(uci: u)!) }
        }
        #expect(g.result == .threefoldRepetition)
    }
}

@Suite struct LoadTests {
    @Test func loadFEN() throws {
        let g = try Game.load("r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3")
        #expect(g.moves.isEmpty)
        #expect(g.current.sideToMove == .white)
    }

    @Test func rejectBadFEN() {
        #expect(throws: LoadError.self) { try Game.load("8/8/8/8/8/8/8/8 w - - 0 1") }
        #expect(throws: LoadError.self) { try Game.load("hello world") }
    }

    @Test func loadPGNWithCommentsAndVariations() throws {
        let pgn = """
        [Event "Test"]
        [White "A"]
        [Black "B"]

        1. e4 {best by test} e5 (1... c5 2. Nf3) 2. Nf3 $1 Nc6 3.Bb5 a6 4. Ba4 Nf6 5. 0-0 Be7 *
        """
        let g = try Game.load(pgn)
        #expect(g.sans == ["e4", "e5", "Nf3", "Nc6", "Bb5", "a6", "Ba4", "Nf6", "O-O", "Be7"])
    }

    @Test func loadPGNFromFEN() throws {
        let pgn = """
        [SetUp "1"]
        [FEN "4k3/1P6/8/8/8/8/8/4K3 w - - 0 1"]

        1. b8=Q+ Kd7 *
        """
        let g = try Game.load(pgn)
        #expect(g.sans == ["b8=Q+", "Kd7"])
    }

    @Test func pgnRoundTrip() throws {
        var g = Game()
        for u in ["d2d4", "g8f6", "c2c4", "e7e6", "b1c3", "f8b4"] { g.play(g.current.move(uci: u)!) }
        let back = try Game.load(g.pgn(white: "W", black: "B"))
        #expect(back.sans == g.sans)
        #expect(back.current.fen == g.current.fen)
    }

    @Test func illegalMoveReported() {
        #expect(throws: LoadError.illegalMove("Ke3", moveNumber: 1)) { try Game.load("1. e4 Ke3") }
    }

    @Test func truncateForTakeBack() {
        var g = Game()
        for san in ["e4", "e5", "Nf3", "Nc6", "Bb5"] { let ok = g.play(g.current.move(san: san)!); #expect(ok) }
        g.resignation = .black
        g.truncate(toPly: 2)
        #expect(g.moves.count == 2 && g.sans == ["e4", "e5"] && g.positions.count == 3)
        #expect(!g.result.isOver)
        var fresh = Game()
        for san in ["e4", "e5"] { _ = fresh.play(fresh.current.move(san: san)!) }
        #expect(g.current.fen == fresh.current.fen)
        let ok = g.play(g.current.move(san: "d4")!); #expect(ok)
        #expect(g.sans == ["e4", "e5", "d4"])
        g.truncate(toPly: 0)
        #expect(g.moves.isEmpty && g.current.fen == Position.startFEN)
    }
}
