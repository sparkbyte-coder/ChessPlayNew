import Foundation
import Testing
@testable import ChessCore

@Suite struct ReviewTests {
    @Test func winPercentCurve() {
        #expect(EngineScore.winPercent(cp: 0) == 50)
        #expect(abs(EngineScore.winPercent(cp: 100) - 63.41) < 0.01)
        #expect(abs(EngineScore.winPercent(cp: -300) - 16.12) < 0.01)
        #expect(EngineScore(mate: 3).whiteWin == 100)
        #expect(EngineScore(mate: -2).win(for: .black) == 100)
        #expect(EngineScore(finishedWith: nil).whiteWin == 50)
    }

    @Test func verdictThresholds() {
        #expect(MoveVerdict.forDrop(1.9) == .excellent)
        #expect(MoveVerdict.forDrop(4.9) == .good)
        #expect(MoveVerdict.forDrop(5) == .inaccuracy)
        #expect(MoveVerdict.forDrop(10) == .mistake)
        #expect(MoveVerdict.forDrop(19.9) == .mistake)
        #expect(MoveVerdict.forDrop(20) == .blunder)
        #expect(MoveVerdict.blunder > .miss && MoveVerdict.miss > .mistake && MoveVerdict.mistake > .inaccuracy)
        #expect(MoveVerdict.inaccuracy.isError && !MoveVerdict.book.isError && !MoveVerdict.brilliant.isError)
    }

    @Test func scoreText() {
        #expect(EngineScore(cp: 125).text == "+1.25")
        #expect(EngineScore(cp: -40).text == "−0.40")
        #expect(EngineScore(mate: -2).text == "−M2")
    }

    /// 1.e4 e5 2.Qh5 Nc6 3.Bc4 Nf6?? 4.Qxf7# with hand-made evaluations.
    func scholarsMate() throws -> (Game, GameReview) {
        let game = try Game.load("1. e4 e5 2. Qh5 Nc6 3. Bc4 Nf6 4. Qxf7#")
        let p = game.positions
        func line(_ cp: Int, _ uci: [String], _ i: Int) -> EngineLine { EngineLine(score: EngineScore(cp: cp), uci: uci, from: p[i]) }
        let evals: [PositionEval] = [
            PositionEval(score: EngineScore(cp: 30), lines: [line(30, ["e2e4", "e7e5"], 0)]),
            PositionEval(score: EngineScore(cp: 30), lines: [line(30, ["e7e5"], 1)]),
            PositionEval(score: EngineScore(cp: 25), lines: [line(25, ["g1f3"], 2)]),
            PositionEval(score: EngineScore(cp: 0), lines: [line(0, ["b8c6"], 3)]),
            PositionEval(score: EngineScore(cp: 20), lines: [line(20, ["f1c4"], 4)]),
            // Black to move: g6 holds; Nf6 allows mate.
            PositionEval(score: EngineScore(cp: 10), lines: [line(10, ["g7g6", "h5f3"], 5), line(900, ["g8f6", "h5f7"], 5)]),
            PositionEval(score: EngineScore(mate: 1), lines: [EngineLine(score: EngineScore(mate: 1), uci: ["h5f7"], from: p[6])]),
            PositionEval(score: EngineScore(finishedWith: .white), lines: []),
        ]
        return (game, GameReview(game: game, evals: evals, bookPlies: [0, 1]))
    }

    @Test func reviewsAGame() throws {
        let (_, review) = try scholarsMate()
        #expect(review.moves.count == 7)
        let nf6 = review.moves[5]
        #expect(nf6.san == "Nf6" && nf6.side == .black)
        #expect(nf6.verdict == .blunder)
        #expect(nf6.best?.sans == ["g6", "Qf3"])
        #expect(nf6.reply?.sans == ["Qxf7#"])
        #expect(review.moves[0].flags.contains(.book))
        #expect(review.moves[6].verdict == .best)              // Qxf7# was Stockfish's move
        #expect(review.accuracy(for: .white)! > review.accuracy(for: .black)!)
        #expect(review.count(.blunder, for: .black) == 1)
    }

    @Test func keyMomentsFollowLevel() throws {
        let (_, review) = try scholarsMate()
        let beginner = review.keyMoments(for: .black, level: .beginner)
        #expect(beginner.map(\.san) == ["Nf6"])
        #expect(review.keyMoments(for: .white, level: .beginner).isEmpty)
        // Super GM also takes inaccuracies: 2...Nc6 dropped from +0.25 for White to 0 → not an error for Black.
        #expect(review.keyMoments(for: .black, level: .superGM).map(\.san) == ["Nf6"])
    }

    @Test func pgnTagsAreKept() throws {
        let game = try Game.load("[White \"Carlsen\"]\n[Black \"Nakamura\"]\n[Result \"1-0\"]\n\n1. e4 e5 1-0")
        #expect(game.tags["White"] == "Carlsen")
        #expect(game.recordedResult == "1-0")
        #expect(try Game.load("1. e4 e5 *").recordedResult == nil)
    }

    @Test func reviewRoundTripsThroughJSON() throws {
        let (_, review) = try scholarsMate()
        let data = try JSONEncoder().encode(review)
        #expect(try JSONDecoder().decode(GameReview.self, from: data) == review)
    }

    /// Simple evaluations for every position, with `overrides` for chosen ones.
    func evals(_ game: Game, _ overrides: [Int: PositionEval]) -> [PositionEval] {
        game.positions.indices.map { i in
            overrides[i] ?? PositionEval(score: EngineScore(cp: 20), lines: [])
        }
    }

    @Test func sacrificeThatWorksIsBrilliant() throws {
        // Légal's trap: 5.Nxe5!! gives the queen; 5...Bxd1 6.Bxf7+ Ke7 7.Nd5#.
        let game = try Game.load("1. e4 e5 2. Nf3 d6 3. Bc4 Bg4 4. Nc3 g6 5. Nxe5")
        let p = game.positions
        let review = GameReview(game: game, evals: evals(game, [
            8: PositionEval(score: EngineScore(cp: 300), lines: [EngineLine(score: EngineScore(cp: 300), uci: ["f3e5"], from: p[8])]),
            9: PositionEval(score: EngineScore(cp: 300), lines: [EngineLine(score: EngineScore(cp: 300),
                                                                            uci: ["g4d1", "c4f7", "e8e7", "c3d5"], from: p[9])]),
        ]))
        #expect(review.moves[8].flags.contains(.sacrifice))
        #expect(review.moves[8].verdict == .brilliant)
        #expect(review.count(.brilliant, for: .white) == 1)
    }

    @Test func lettingMateGoIsAMiss() throws {
        // After 3...Nf6?? White has Qxf7# but plays 4.Qf3 and is still better.
        let game = try Game.load("1. e4 e5 2. Qh5 Nc6 3. Bc4 Nf6 4. Qf3")
        let p = game.positions
        let review = GameReview(game: game, evals: evals(game, [
            5: PositionEval(score: EngineScore(cp: 10), lines: [EngineLine(score: EngineScore(cp: 10), uci: ["g7g6"], from: p[5])]),
            6: PositionEval(score: EngineScore(mate: 1), lines: [EngineLine(score: EngineScore(mate: 1), uci: ["h5f7"], from: p[6])]),
            7: PositionEval(score: EngineScore(cp: 60), lines: []),
        ]))
        #expect(review.moves[5].verdict == .blunder)       // Nf6?? allowed mate
        #expect(review.moves[6].flags.contains(.missedMate))
        #expect(review.moves[6].verdict == .miss)
    }

    @Test func chessComGameLostOnTime() throws {
        let pgn = """
        [Event "Live Chess"]
        [Site "Chess.com"]
        [White "PlayerOne"]
        [Black "PlayerTwo"]
        [Result "1-0"]
        [Termination "PlayerOne won on time"]

        1. e4 {[%clk 0:09:48.1][%timestamp
        119]} 1... e5 {[%clk 0:09:52.4]} 2. Nf3 {[%clk 0:09:47.5]} 2... Nc6 3. Bc4 1-0
        """
        var game = try Game.load(pgn)
        #expect(game.moves.count == 5)
        #expect(game.result == .recorded(winner: .white, reason: "on time"))
        #expect(game.result.description == "White won on time")
        #expect(game.result.pgn == "1-0")
        // Taking a move back reopens the game.
        game.truncate(toPly: 4)
        #expect(game.result == .ongoing)
        #expect(Game.endReason("Game drawn by agreement") == "by agreement")
        #expect(Game.endReason("Time forfeit") == "on time")
    }

    @Test func oneThrownAwayMoveDoesNotSinkAccuracy() throws {
        // The Opera Game, White winning until White's 10th move "allows mate" (scores flip to a mate for Black).
        let game = try Game.load("1. e4 e5 2. Nf3 d6 3. d4 Bg4 4. dxe5 Bxf3 5. Qxf3 dxe5 6. Bc4 Nf6 7. Qb3 Qe7 8. Nc3 c6 9. Bg5 b5 10. Nxb5 cxb5 11. Bxb5+ Nbd7 12. O-O-O Rd8")
        let evals = game.positions.enumerated().map { i, p in
            let score = i > 18 ? EngineScore(mate: -5) : EngineScore(cp: 1000)
            return PositionEval(score: score, lines: i < game.moves.count ? [EngineLine(score: score, uci: [i == 18 ? "a2a3" : game.moves[i].uci], from: p)] : [])
        }
        let review = GameReview(game: game, evals: evals, bookPlies: [])
        let white = review.moves.filter { $0.side == .white }
        #expect(white.filter { $0.accuracy < 1 }.count == 1)
        #expect(white.filter { $0.accuracy > 99 }.count == white.count - 1)
        // 11 perfect moves and one at 0: the mean is ~92, and the game stays in the 70s, not ~50.
        let a = try #require(review.accuracy(for: .white))
        #expect(a > 70 && a < 92)
        // After that, White is being mated: those moves are forced, so not "Best", not counted.
        let later = white.filter { $0.ply > 18 }
        #expect(!later.isEmpty && later.allSatisfy { $0.flags.contains(.forced) && !$0.isNotable })
        #expect(later.first?.forcedReason == "Black has mate in 5")
        #expect(review.count(.best, for: .white) == white.count - 1 - later.count)
        let ch = ReviewPrompts.chapters(review: review, game: game, level: .beginner).first { $0.plies.contains(later[0].ply) }!
        #expect(ReviewPrompts.chapterCard(ch, review: review, game: game, side: .white, level: .beginner).text
            .contains("this move only delays the checkmate"))
    }
}
