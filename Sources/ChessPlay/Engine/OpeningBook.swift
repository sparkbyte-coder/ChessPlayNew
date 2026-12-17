import Foundation
import ChessCore

/// The app's Polyglot opening book plus a memory of when each book move was last played,
/// so the engine rotates through the 10 most popular moves instead of repeating one line.
@MainActor
final class OpeningBook {
    static let shared: OpeningBook? = OpeningBook()

    private let book: PolyglotBook
    private let historyKey = "bookHistory"
    /// "positionKey move" -> time it was last played.
    private var history: [String: Double]

    private init?() {
        guard let bookURL = AppResources.url("book.bin"),
              let tableURL = AppResources.url("polyglot-random64.txt"),
              let data = try? Data(contentsOf: bookURL),
              let text = try? String(contentsOf: tableURL, encoding: .utf8),
              let randoms = try? PolyglotBook.parseRandoms(text),
              let book = try? PolyglotBook(data: data, randoms: randoms) else { return nil }
        self.book = book
        history = UserDefaults.standard.dictionary(forKey: historyKey) as? [String: Double] ?? [:]
    }

    private func id(_ m: Move, _ pos: Position) -> String {
        String(book.key(pos), radix: 16) + " " + m.uci
    }

    func entries(for pos: Position) -> [PolyglotBook.Entry] { book.entries(for: pos) }

    /// The least recently played of the position's 10 most popular book moves.
    func pick(for pos: Position) -> Move? {
        BookPicker.choose(book.entries(for: pos), top: 10) { self.history[self.id($0, pos)] }?.move
    }

    func recordPlayed(_ m: Move, in pos: Position) {
        history[id(m, pos)] = Date().timeIntervalSince1970
        UserDefaults.standard.set(history, forKey: historyKey)
    }
}
