import Foundation
import Testing
@testable import ChessCore

/// Checks Resources/book.bin, built by `swift run MakeBook` from lichess's CC0 opening list.
@Suite struct BookDataTests {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    func book() throws -> PolyglotBook {
        let randoms = try PolyglotBook.parseRandoms(String(contentsOf: Self.root.appending(path: "Resources/polyglot-random64.txt"), encoding: .utf8))
        return try PolyglotBook(data: Data(contentsOf: Self.root.appending(path: "Resources/book.bin")), randoms: randoms)
    }

    func sans(_ pgn: String, _ book: PolyglotBook) throws -> [String] {
        let pos = pgn.isEmpty ? Position.start : try Game.load(pgn).current
        return book.entries(for: pos).sorted { $0.weight > $1.weight }.map { pos.san($0.move) }
    }

    @Test func mainOpeningsAreInTheBook() throws {
        let b = try book()
        let first = try sans("", b)
        #expect(Array(first.prefix(4)).contains("e4"))
        #expect(Array(first.prefix(4)).contains("d4"))
        #expect(try sans("1. e4 e5 2. Nf3 Nc6", b).prefix(3).contains("Bb5"))
        #expect(try sans("1. e4", b).prefix(3).contains("c5"))
        // Castling is stored Polyglot-style and read back as O-O.
        #expect(try sans("1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 4. Ba4 Nf6", b).contains("O-O"))
    }
}
