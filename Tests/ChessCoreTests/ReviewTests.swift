import Foundation
import Testing
@testable import ChessCore

@Suite struct ReviewTests {
    @Test func winPercentMatchesLichess() {
        #expect(EngineScore.winPercent(cp: 0) == 50)
        #expect(abs(EngineScore.winPercent(cp: 100) - 59.10) < 0.01)
        #expect(abs(EngineScore.winPercent(cp: -300) - 24.89) < 0.01)
        #expect(EngineScore(mate: 3).whiteWin == 100)
        #expect(EngineScore(mate: -2).win(for: .black) == 100)
        #expect(EngineScore(finishedWith: nil).whiteWin == 50)
    }

    @Test func verdictThresholds() {
        #expect(MoveVerdict.forDrop(4.9) == .good)
        #expect(MoveVerdict.forDrop(5) == .inaccuracy)
        #expect(MoveVerdict.forDrop(10) == .mistake)
        #expect(MoveVerdict.forDrop(15) == .blunder)
        #expect(MoveVerdict.blunder > .mistake && MoveVerdict.mistake > .inaccuracy)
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
}
