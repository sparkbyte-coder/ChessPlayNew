import Foundation
import Testing
@testable import ChessCore

@Suite struct ReviewPromptsTests {
    @Test func cardStatesTheFactsInWords() throws {
        let (game, review) = try ReviewTests().scholarsMate()
        let nf6 = review.moves[5]
        let card = ReviewPrompts.card(for: nf6, game: game, level: .beginner)
        print(card.text)
        #expect(card.text.contains("Black played 3...Nf6: the knight moves from g8 to f6."))
        #expect(card.text.contains("Better was 3...g6: the pawn moves from g7 to g6."))
        #expect(card.text.contains("White's best answer is 4.Qxf7#: the queen on h5 takes the pawn on f7, checkmate."))
        #expect(card.text.contains("forced checkmate in 1"))
        #expect(!card.text.contains("losing material"))
        // Beginner cards have no piece list or evaluations.
        #expect(!card.text.contains("Pieces before"))
        #expect(!card.text.contains("evaluation"))
        #expect(card.moves == ["Nf6", "g6", "Qxf7#"])

        let advanced = ReviewPrompts.card(for: nf6, game: game, level: .advanced)
        #expect(advanced.text.contains("Pieces before the move: White: Kе1".replacingOccurrences(of: "е", with: "e")))
        #expect(advanced.text.contains("evaluation +0.10 → M1"))
    }

    @Test func hangingPieces() throws {
        // After 1.e4 e5 2.Qh5 Nc6 3.Bc4: the f7 pawn is attacked twice but protected by the king;
        // the e5 pawn is attacked by the queen and protected by the knight on c6.
        let game = try Game.load("1. e4 e5 2. Qh5 Nc6 3. Bc4")
        #expect(ReviewPrompts.hangingPieces(of: .black, in: game.current) == "")
        // 1.e4 e5 2.Nf3: the e5 pawn is attacked by the knight and not protected.
        let g2 = try Game.load("1. e4 e5 2. Nf3")
        #expect(ReviewPrompts.hangingPieces(of: .black, in: g2.current) == "pawn on e5")
        // 1.e4 d5: d5 is attacked, but the queen on d8 protects it.
        #expect(ReviewPrompts.hangingPieces(of: .black, in: try Game.load("1. e4 d5").current) == "")
    }

    @Test func materialIsCountedAtQuietPoints() throws {
        let p = try Game.load("1. e4 d5").current
        // 2.exd5 Qxd5: level again after the recapture.
        #expect(ReviewPrompts.settledMaterial(["e4d5", "d8d5"], from: p, for: .white) == 0)
        // 2.exd5 Nf6: White keeps the pawn.
        #expect(ReviewPrompts.settledMaterial(["e4d5", "g8f6"], from: p, for: .white) == 1)
        // A line ending right after a capture (recapture not in it) doesn't count it.
        #expect(ReviewPrompts.settledMaterial(["g1f3", "b8c6", "e4d5"], from: p, for: .white) == 0)
    }

    @Test func materialCostComparesWithTheBestLine() throws {
        // 1.e4 d5: Black plays 1...Nf6?? instead of recapturing… set up after 2.exd5:
        let p = try Game.load("1. e4 d5 2. exd5").current
        // Played 2...Nf6 3.c4 (pawn kept) vs best 2...Qxd5 3.Nc3: Black is a pawn short.
        #expect(ReviewPrompts.materialCost(played: "g8f6", reply: ["c2c4", "c7c6"], best: ["d8d5", "b1c3"], from: p, for: .black)
                == "Compared with the better move, if play goes on as Stockfish expects, Black ends up with less material: worth a pawn.")
        #expect(ReviewPrompts.materialCost(played: "d8d5", reply: ["b1c3"], best: ["d8d5", "b1c3"], from: p, for: .black) == nil)
    }

    @Test func attacksAfterAMove() throws {
        // Opera Game, 7.Qb3: the queen hits b7. Its line to f7 is blocked by its own bishop on c4.
        let pos = try Game.load("1. e4 e5 2. Nf3 d6 3. d4 Bg4 4. dxe5 Bxf3 5. Qxf3 dxe5 6. Bc4 Nf6").current
        #expect(ReviewPrompts.attacks(pos.move(uci: "f3b3")!, in: pos) == "the queen on b3 attacks the pawn on b7 (not protected)")
        // After 1.e4 d5 2.Nc3, the knight on c3 after 1.e4 d5 2.Nc3 attacks the d5 pawn (protected by the queen).
        let p2 = try Game.load("1. e4 d5").current
        #expect(ReviewPrompts.attacks(p2.move(uci: "b1c3")!, in: p2) == "the knight on c3 attacks the pawn on d5 (protected)")
        #expect(ReviewPrompts.attacks(pos.move(uci: "h2h3")!, in: pos) == nil)
    }

    @Test func notesAreParsed() {
        let n = ReviewPrompts.parseNote("WHY: Your knight move let White attack b7.\n**BETTER:** Qf6 trades queens\nand keeps things calm.\nTIP: \"Is my pawn protected?\"")
        #expect(n == ReviewPrompts.Note(why: "Your knight move let White attack b7.", better: "Qf6 trades queens and keeps things calm.", tip: "Is my pawn protected?"))
        // No labels: everything is the explanation.
        #expect(ReviewPrompts.parseNote("Just text.").why == "Just text.")
        let (summary, practise) = ReviewPrompts.parseSummary("SUMMARY: You lost by checkmate.\nPRACTISE: Check loose pieces.\n- PRACTICE: Castle early.\nPRACTISE: Count attackers.")
        #expect(summary == "You lost by checkmate.")
        #expect(practise == ["Check loose pieces.", "Castle early.", "Count attackers."])
    }

    nonisolated static let opera = "1. e4 e5 2. Nf3 d6 3. d4 Bg4 4. dxe5 Bxf3 5. Qxf3 dxe5 6. Bc4 Nf6 7. Qb3 Qe7 8. Nc3 c6 9. Bg5 b5 10. Nxb5 cxb5 11. Bxb5+ Nbd7 12. O-O-O Rd8 13. Rxd7 Rxd7 14. Rd1 Qe6 15. Bxd7+ Nxd7 16. Qb8+ Nxb8 17. Rd8#"

    /// A review with flat evaluations (every move "best"), with `book` book plies.
    static func flatReview(_ game: Game, book: Int) -> GameReview {
        let evals = game.positions.enumerated().map { i, p in
            p.legalMoves().isEmpty ? PositionEval(score: EngineScore(finishedWith: .white), lines: [])
                : PositionEval(score: EngineScore(cp: 0), lines: i < game.moves.count ? [EngineLine(score: EngineScore(cp: 0), uci: [game.moves[i].uci], from: p)] : [])
        }
        return GameReview(game: game, evals: evals, bookPlies: Set(0..<book))
    }

    @Test func chaptersSplitTheGame() throws {
        let game = try Game.load(Self.opera)
        let review = Self.flatReview(game, book: 5)
        let ch = ReviewPrompts.chapters(review: review, game: game, level: .beginner)
        #expect(ch.first?.plies == 0..<5)
        #expect(ch.first?.title == "Opening theory, moves 1–3")
        #expect(ch.map(\.plies.count).dropFirst().dropLast().allSatisfy { $0 == 6 })
        #expect(ch.last?.plies.upperBound == game.moves.count)
        #expect(ch.last?.title.hasSuffix("and the end") == true)
        // Every ply is in exactly one chapter.
        #expect(ch.flatMap { Array($0.plies) } == Array(0..<game.moves.count))
        // Super GM gets bigger chapters.
        #expect(ReviewPrompts.chapters(review: review, game: game, level: .superGM).count < ch.count)
    }

    @Test func chapterCardListsEveryMove() throws {
        let game = try Game.load(Self.opera)
        let review = Self.flatReview(game, book: 5)
        let ch = ReviewPrompts.chapters(review: review, game: game, level: .beginner)
        let card = ReviewPrompts.chapterCard(ch[1], review: review, game: game, side: .black, level: .beginner)
        print(card.text)
        #expect(card.text.contains("3...Bg4 (Black, you): the bishop moves from c8 to g4."))
        #expect(card.text.contains("Idea: develops a piece"))
        #expect(card.text.contains("4...Bxf3 (Black, you): the bishop on g4 takes the knight on f3."))
        #expect(card.text.contains("5.Qxf3 (White, your opponent)"))
        #expect(card.text.contains("Idea: takes back (recaptures)"))
        #expect(card.text.contains("Answer with JSON only: {\"overview\""))
        #expect(card.text.contains("\"move\": \"3...Bg4\""))
        // The first part names the opening the app found.
        let first = ReviewPrompts.chapterCard(ch[0], review: review, game: game, side: .black, level: .beginner,
                                              opening: Openings.Opening(eco: "C41", name: "Philidor Defense"))
        #expect(first.text.contains("The opening is the Philidor Defense (ECO C41)."))
        #expect(first.text.contains("{\"opening\""))
        let last = ReviewPrompts.chapterCard(ch.last!, review: review, game: game, side: .black, level: .beginner)
        #expect(last.text.contains("The game ended here: White won by checkmate."))
        #expect(last.text.contains("Idea: checkmate"))
    }

    @Test func ideasInPlainWords() throws {
        let g = try Game.load("1. e4 e5 2. Qh5 Nc6 3. Bc4 Nf6 4. Qxf7#")
        func ideas(_ ply: Int) -> [String] { ReviewPrompts.ideas(g.moves[ply], in: g.positions[ply], ply: ply, game: g) }
        #expect(ideas(0) == ["takes space in the center"])
        #expect(ideas(2) == ["brings the queen out early"])
        #expect(ideas(3) == ["develops a piece"])
        #expect(ideas(6) == ["checkmate"])
        let c = try Game.load("1. e4 e5 2. Nf3 Nc6 3. Bc4 Bc5 4. O-O Ke7")
        #expect(ReviewPrompts.ideas(c.moves[6], in: c.positions[6], ply: 6, game: c).first?.hasPrefix("castles") == true)
        #expect(ReviewPrompts.ideas(c.moves[7], in: c.positions[7], ply: 7, game: c) == ["the king moves and can no longer castle"])
    }

    @Test func castlingLabelsParse() throws {
        let game = try Game.load(Self.opera)
        let ch = ReviewPrompts.Chapter(index: 0, title: "", plies: 22..<24)
        let (_, notes) = ReviewPrompts.parseChapter("12.O-O-O: Castles long.\n12...Rd8 - Rook comes.", chapter: ch, game: game)
        #expect(notes[22] == "Castles long.")
        #expect(notes[23] == "Rook comes.")
    }

    @Test func sacrificesChecksAndTrades() throws {
        let game = try Game.load(Self.opera)
        func ideas(_ ply: Int) -> [String] { ReviewPrompts.ideas(game.moves[ply], in: game.positions[ply], ply: ply, game: game) }
        // 4...Bxf3: bishop takes the protected knight: a trade.
        #expect(ideas(7).contains("takes a protected knight, so it's a trade if the other side takes back"))
        // 11...Nbd7 blocks the check from b5.
        #expect(ideas(21).first == "gets out of check by putting a piece in the way (blocking)")
        // 16.Qb8+: the queen offers itself to the knight.
        #expect(ideas(30).contains("puts the queen where it can be taken (an offer or a sacrifice, if it's on purpose)"))
        #expect(ideas(30).contains("gives check"))
    }

    @Test func chapterAnswersAreParsed() throws {
        let game = try Game.load(Self.opera)
        let review = Self.flatReview(game, book: 5)
        let ch = ReviewPrompts.chapters(review: review, game: game, level: .beginner)[1]
        let text = """
        OVERVIEW: Black gives up the bishop pair.
        It goes downhill.
        3...Bg4: Pins the knight.
        4.dxe5 - White takes.
        12.O-O-O: Castles.
        **4…Bxf3:** Trades the bishop
        for the knight.
        5.Qxf3: Takes back.
        """
        let (overview, notes) = ReviewPrompts.parseChapter(text, chapter: ch, game: game)
        #expect(overview == "Black gives up the bishop pair. It goes downhill.")
        #expect(notes[5] == "Pins the knight.")
        #expect(notes[6] == "White takes.")
        #expect(notes[7] == "Trades the bishop for the knight.")
        #expect(notes[8] == "Takes back.")
        // Not in this chapter: ignored, and doesn't swallow the previous line.
        #expect(notes.count == 4)
    }

    @Test func numberedLines() throws {
        let p = try Game.load("1. e4 e5 2. Nf3").current
        #expect(ReviewPrompts.numbered(["Nc6", "Bb5", "a6"], from: p) == "2...Nc6 3.Bb5 a6")
        #expect(ReviewPrompts.numbered(["Bb5"], from: try Game.load("1. e4 e5 2. Nf3 Nc6").current) == "3.Bb5")
    }

    @Test func unknownMovesAreFlagged() {
        let text = "Your knight on f6 let the queen take: Qxf7# ends it. Instead g6 or Nh6 would help, and O-O later. Black's e5 pawn is fine."
        let flagged = ReviewPrompts.unknownMoves(in: text, allowed: ["Nf6", "g6", "Qxf7#"])
        #expect(flagged == ["Nh6", "O-O"])
        // Check marks don't matter, and words like "Black" are not moves.
        #expect(ReviewPrompts.unknownMoves(in: "after Qxf7 it is over", allowed: ["Qxf7#"]).isEmpty)
    }
}
