import Testing
import Foundation
@testable import ChessCore

@Suite struct ReviewBoardsTests {
    static let opera = ReviewPromptsTests.opera

    /// A review whose every line is the rest of the game (4 plies), so "better" and "reply" lines exist.
    static func lineReview(_ game: Game) -> GameReview {
        let evals = game.positions.enumerated().map { i, p in
            p.legalMoves().isEmpty ? PositionEval(score: EngineScore(finishedWith: .white), lines: [])
                : PositionEval(score: EngineScore(cp: 0), lines: [EngineLine(score: EngineScore(cp: 0),
                    uci: game.moves[i...].prefix(4).map(\.uci), from: p)])
        }
        return GameReview(game: game, evals: evals, bookPlies: [])
    }

    @Test func partialJSONIsReadWhileStreaming() {
        #expect((PartialJSON.parse(#"{"overview": "Hel"#) as? [String: Any])?["overview"] as? String == "Hel")
        let moves = (PartialJSON.parse(#"{"overview": "x", "moves": [{"move": "1.e4", "comment": "Takes the cen"#) as? [String: Any])?["moves"] as? [[String: Any]]
        #expect(moves?.first?["comment"] as? String == "Takes the cen")
        #expect((PartialJSON.parse(#"{"a": 1, "b"#) as? [String: Any])?["a"] as? Int == 1)
        #expect((PartialJSON.parse(#"{"a": 1, "b": tr"#) as? [String: Any])?["a"] as? Int == 1)
        #expect((PartialJSON.parse(#"{"s": "a \"quote"#) as? [String: Any])?["s"] as? String == "a \"quote")
        let board = (PartialJSON.parse(#"{"comment": "x", "board": {"show": "better", "arrows": [{"from": "e2", "to""#) as? [String: Any])?["board"] as? [String: Any]
        #expect(board?["show"] as? String == "better")
        // Text before the JSON (some models add it) is skipped.
        #expect((PartialJSON.parse("Sure:\n{\"a\": 2}") as? [String: Any])?["a"] as? Int == 2)
        #expect(PartialJSON.parse("no json here") == nil)
    }

    @Test func boardsKeepOnlyWhatIsTrue() throws {
        let game = try Game.load(Self.opera)
        let review = Self.lineReview(game)
        let m = review.moves[3]   // 2...d6; the reply line is 3.d4 Bg4 4.dxe5 Bxf3
        let raw: [String: Any] = [
            "show": "reply",
            "arrows": [["from": "d2", "to": "d4"],      // a move of the line
                       ["from": "a1", "to": "h8"],      // nonsense
                       ["from": "f1", "to": "a6"],      // the bishop's real diagonal
                       ["from": "d2", "to": "d4"]],     // duplicate
            "highlight": ["e5", "z9", "e5"],
        ]
        let b = try #require(MoveBoard.validated(raw, for: m, game: game, plies: 4))
        #expect(b.show == .reply)
        #expect(b.arrows == [MoveBoard.Arrow(from: Square.parse("d2")!, to: Square.parse("d4")!),
                             MoveBoard.Arrow(from: Square.parse("f1")!, to: Square.parse("a6")!)])
        #expect(b.highlights == [Square.parse("e5")!])
        let line = try #require(b.line(for: m, game: game, plies: 4))
        #expect(line.sans == ["d4", "Bg4", "dxe5", "Bxf3"])
        #expect(line.start == game.positions[4])
        // "none", unknown boards, and a line that doesn't exist give no board.
        #expect(MoveBoard.validated(["show": "none"], for: m, game: game, plies: 4) == nil)
        #expect(MoveBoard.validated(["show": "sideways"], for: m, game: game, plies: 4) == nil)
        let last = review.moves[game.moves.count - 1]
        #expect(MoveBoard.validated(["show": "reply", "arrows": [], "highlight": []], for: last, game: game, plies: 4) == nil)
        #expect(MoveBoard.validated(["show": "position", "arrows": [], "highlight": []], for: last, game: game, plies: 4)?.show == .position)
    }

    @Test func chapterAnswersAreRead() throws {
        let game = try Game.load(Self.opera)
        let review = Self.lineReview(game)
        let ch = ReviewPrompts.chapters(review: review, game: game, level: .beginner)[0]
        let json = """
        {"opening": "Philidor Defense", "overview": "Both sides fight for the center.",
         "moves": [{"move": "1.e4", "comment": "Takes the center.", "board": {"show": "none", "arrows": [], "highlight": []}},
                   {"move": "1...e5", "comment": "Same idea.", "board": {"show": "position", "arrows": [{"from": "e5", "to": "d4"}], "highlight": ["e4"]}},
                   {"move": "2.Nf3", "comment": "Attacks e5
        """
        let a = try #require(ReviewPrompts.parseChapterJSON(json, chapter: ch, review: review, game: game, level: .beginner))
        #expect(a.opening == "Philidor Defense")
        #expect(a.overview == "Both sides fight for the center.")
        #expect(a.notes[0] == "Takes the center.")
        #expect(a.notes[2] == "Attacks e5")           // still streaming
        #expect(a.boards[0] == nil)
        #expect(a.boards[1] == MoveBoard(show: .position, arrows: [MoveBoard.Arrow(from: Square.parse("e5")!, to: Square.parse("d4")!)],
                                         highlights: [Square.parse("e4")!]))
        // The old line format isn't JSON.
        #expect(ReviewPrompts.parseChapterJSON("OVERVIEW: x\n1.e4: y", chapter: ch, review: review, game: game, level: .beginner) == nil)
        // The schema lists the part's moves, in order.
        let schemaText = ReviewPrompts.chapterSchema(ch, game: game)
        let schema = try #require(try JSONSerialization.jsonObject(with: Data(schemaText.utf8)) as? [String: Any])
        // Keys stay in order: the comment streams before the board.
        let c = try #require(schemaText.range(of: #""comment""#)), b = try #require(schemaText.range(of: #""board""#))
        #expect(c.lowerBound < b.lowerBound)
        #expect(try JSONSerialization.jsonObject(with: Data(ReviewPrompts.errorSchema(board: false).utf8)) is [String: Any])
        // A turning point must show a board: "none" isn't allowed.
        #expect(ReviewPrompts.errorSchema(board: false).contains(#""none""#))
        #expect(!ReviewPrompts.errorSchema(board: true).contains(#""none""#))
        let moves = (schema["properties"] as? [String: Any])?["moves"] as? [String: Any]
        let labels = ((moves?["items"] as? [String: Any])?["properties"] as? [String: Any])?["move"] as? [String: Any]
        #expect(labels?["enum"] as? [String] == ch.plies.map { ReviewPrompts.label($0, game) })
    }

    @Test func openingsAreNamedByPosition() throws {
        var o = Openings()
        o.add(tsv: "eco\tname\tpgn\nC20\tKing's Pawn Game\t1. e4 e5\nC41\tPhilidor Defense\t1. e4 e5 2. Nf3 d6\nB00\tOdd\t1. e4 g6 2. h4")
        #expect(o.count == 3)
        let game = try Game.load(Self.opera)
        let found = try #require(o.classify(game))
        #expect(found.opening == Openings.Opening(eco: "C41", name: "Philidor Defense"))
        #expect(found.ply == 4)
        // A transposition reaches the same name.
        let other = try Game.load("1. Nf3 d6 2. e4 e5")
        #expect(o.classify(other)?.opening.name == "Philidor Defense")
        #expect(o.classify(try Game.load("1. d4 d5")) == nil)
    }

    @Test func theShippedListLoads() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../Resources/openings.tsv")
        let o = Openings(positionsTSV: try String(contentsOf: url, encoding: .utf8))
        #expect(o.count > 3000)
        let italian = try Game.load("1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 4. O-O")
        #expect(o.classify(italian)?.opening.name.hasPrefix("Italian Game") == true)
        // The table round-trips.
        #expect(Openings(positionsTSV: o.positionsTSV).count == o.count)
    }

    @Test func turningPointsSayWhatHappenedNext() throws {
        let game = try Game.load(Self.opera)
        // Level until 4...Bxf3 (ply 7), then White is clearly better.
        let evals = game.positions.enumerated().map { i, p in
            p.legalMoves().isEmpty ? PositionEval(score: EngineScore(finishedWith: .white), lines: [])
                : PositionEval(score: EngineScore(cp: i >= 8 ? 300 : 0), lines: [EngineLine(score: EngineScore(cp: i >= 8 ? 300 : 0),
                    uci: i == 7 ? ["g4h5"] : game.moves[i...].prefix(4).map(\.uci), from: p)])
        }
        let review = GameReview(game: game, evals: evals, bookPlies: [])
        let m = review.moves[7]
        #expect(ReviewPrompts.isTurningPoint(m))
        #expect(!ReviewPrompts.isTurningPoint(review.moves[6]))
        let card = ReviewPrompts.errorCard(m, review: review, game: game, side: .black, level: .beginner).text
        #expect(card.contains("TURNING POINT"))
        #expect(card.contains("[WHAT HAPPENED NEXT] Your opponent found the best answer, 5.Qxf3"))
        #expect(card.contains(#""show": "better|reply|position""#))
        let chapter = ReviewPrompts.chapters(review: review, game: game, level: .beginner).first { $0.plies.contains(7) }!
        #expect(ReviewPrompts.chapterCard(chapter, review: review, game: game, side: .black, level: .beginner).text
            .contains("TURNING POINT: the evaluation swings a lot here."))
    }
}
