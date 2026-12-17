import Foundation
import Testing
@testable import ChessCore

/// The real Polyglot key table, if it has been added to the project.
private let realRandoms: [UInt64]? = {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../Resources/polyglot-random64.txt")
    return (try? String(contentsOf: url, encoding: .utf8)).flatMap { try? PolyglotBook.parseRandoms($0) }
}()

/// Deterministic stand-in key table for tests that only need consistency.
private let fakeRandoms: [UInt64] = {
    var x: UInt64 = 0x9E3779B97F4A7C15
    return (0..<781).map { _ in x ^= x << 13; x ^= x >> 7; x ^= x << 17; return x }
}()

private func bookData(_ rows: [(UInt64, Int, Int)]) -> Data {
    var d = Data()
    for (key, move, weight) in rows.sorted(by: { $0.0 < $1.0 }) {
        for i in (0..<8).reversed() { d.append(UInt8(truncatingIfNeeded: key >> (8 * UInt64(i)))) }
        d.append(UInt8(move >> 8)); d.append(UInt8(move & 0xff))
        d.append(UInt8(weight >> 8)); d.append(UInt8(weight & 0xff))
        d.append(contentsOf: [0, 0, 0, 0])
    }
    return d
}

private func raw(_ from: String, _ to: String, promo: Int = 0) -> Int {
    let f = Square.parse(Substring(from))!, t = Square.parse(Substring(to))!
    return promo << 12 | Square.rank(f) << 9 | Square.file(f) << 6 | Square.rank(t) << 3 | Square.file(t)
}

@Suite struct BookTests {
    @Test(.enabled(if: realRandoms != nil)) func specKeys() throws {
        let book = try PolyglotBook(data: bookData([(0, 0, 1)]), randoms: realRandoms!)
        let cases: [([String], UInt64)] = [
            ([], 0x463b96181691fc9c),
            (["e2e4"], 0x823c9b50fd114196),
            (["e2e4", "d7d5"], 0x0756b94461c50fb0),
            (["e2e4", "d7d5", "e4e5"], 0x662fafb965db29d4),
            (["e2e4", "d7d5", "e4e5", "f7f5"], 0x22a48b5a8e47ff78),
            (["e2e4", "d7d5", "e4e5", "f7f5", "e1e2"], 0x652a607ca3f242c1),
            (["e2e4", "d7d5", "e4e5", "f7f5", "e1e2", "e8f7"], 0x00fdd303c946bdd9),
            (["a2a4", "b7b5", "h2h4", "b5b4", "c2c4"], 0x3c8123ea7b067637),
            (["a2a4", "b7b5", "h2h4", "b5b4", "c2c4", "b4c3", "a1a3"], 0x5c3f9b829b279560),
        ]
        for (moves, expected) in cases {
            var g = Game()
            for u in moves { let ok = g.play(g.current.move(uci: u)!); #expect(ok) }
            #expect(book.key(g.current) == expected, "after \(moves)")
        }
    }

    @Test func lookupSortsDecodesAndSkipsJunk() throws {
        let probe = try PolyglotBook(data: bookData([(0, 0, 1)]), randoms: fakeRandoms)
        let start = Position.start
        let k = probe.key(start)
        let book = try PolyglotBook(data: bookData([
            (k, raw("d2", "d4"), 50), (k, raw("e2", "e4"), 90), (k, raw("g1", "f3"), 0),
            (k, raw("e2", "e5"), 99),               // illegal — ignored
            (k &+ 1, raw("c2", "c4"), 70),           // other position
            (k &- 1, raw("b2", "b3"), 70),
        ]), randoms: fakeRandoms)
        let e = book.entries(for: start)
        #expect(e.map(\.move.uci) == ["e2e4", "d2d4"])
        #expect(e.map(\.weight) == [90, 50])
    }

    @Test func castlingAndPromotionDecode() throws {
        let pos = Position(fen: "r3k2r/1P6/8/8/8/8/8/R3K2R w KQkq - 0 1")!
        let probe = try PolyglotBook(data: bookData([(0, 0, 1)]), randoms: fakeRandoms)
        let k = probe.key(pos)
        let book = try PolyglotBook(data: bookData([
            (k, raw("e1", "h1"), 3), (k, raw("e1", "a1"), 2), (k, raw("b7", "a8", promo: 4), 1),
        ]), randoms: fakeRandoms)
        #expect(book.entries(for: pos).map(\.move.uci) == ["e1g1", "e1c1", "b7a8q"])
    }

    @Test func pickerCyclesThroughTopTenLeastRecentlyUsed() {
        let moves = Position.start.legalMoves()
        let entries = moves.enumerated().map { PolyglotBook.Entry(move: $1, weight: 100 - $0) }
        var history: [Move: Double] = [:]
        var picked: [Move] = []
        for t in 0..<25 {
            let e = BookPicker.choose(entries, minShare: 0, lastPlayed: { history[$0] })!
            history[e.move] = Double(t)
            picked.append(e.move)
        }
        // First ten games: the ten most popular moves, in popularity order; then it repeats.
        #expect(picked.prefix(10) == ArraySlice(moves.prefix(10)))
        #expect(Array(picked[10..<20]) == Array(moves.prefix(10)))
        #expect(Set(picked).count == 10)
    }

    @Test func pickerDropsRareMoves() {
        // Typical start-position weights from a games book: only moves with ≥5% of the games survive.
        let weights = [10439, 10366, 2146, 1645, 102, 32, 5, 3]
        let moves = Position.start.legalMoves()
        let entries = zip(moves, weights).map { PolyglotBook.Entry(move: $0, weight: $1) }
        var history: [Move: Double] = [:]
        var picked: Set<Move> = []
        for t in 0..<20 {
            let e = BookPicker.choose(entries, lastPlayed: { history[$0] })!
            history[e.move] = Double(t); picked.insert(e.move)
        }
        #expect(picked == Set(moves.prefix(4)))
        // A position where one move dominates still keeps that move.
        let lone = [PolyglotBook.Entry(move: moves[0], weight: 1)]
        #expect(BookPicker.choose(lone, lastPlayed: { _ in nil })?.move == moves[0])
    }
}
