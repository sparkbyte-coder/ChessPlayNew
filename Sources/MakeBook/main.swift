import Foundation
import ChessCore

// Builds Resources/book.bin, a Polyglot opening book, and Resources/openings.tsv, the opening
// names by position, from lichess's chess-openings data
// (data/openings/*.tsv, CC0: https://github.com/lichess-org/chess-openings).
//
// Every named opening line adds 1 to the weight of each of its moves, so moves that many
// named lines go through (the main lines) get the most weight.
//
//   swift run MakeBook [data/openings] [Resources/polyglot-random64.txt] [Resources/book.bin]

let args = CommandLine.arguments
let dataDir = URL(fileURLWithPath: args.count > 1 ? args[1] : "data/openings")
let randomsURL = URL(fileURLWithPath: args.count > 2 ? args[2] : "Resources/polyglot-random64.txt")
let outURL = URL(fileURLWithPath: args.count > 3 ? args[3] : "Resources/book.bin")

let randoms = try PolyglotBook.parseRandoms(String(contentsOf: randomsURL, encoding: .utf8))
// A one-entry dummy book gives access to the key function.
let hasher = try PolyglotBook(data: Data(count: 16), randoms: randoms)

/// Polyglot move encoding; castling is stored as the king taking its own rook (e1h1).
func encode(_ m: Move, in pos: Position) -> UInt16 {
    var to = m.to
    if pos.isCastling(m) { to = m.to > m.from ? m.from + 3 : m.from - 4 }
    let promo: Int = switch m.promotion {
        case .knight?: 1
        case .bishop?: 2
        case .rook?: 3
        case .queen?: 4
        default: 0
    }
    return UInt16(Square.file(to) | Square.rank(to) << 3 | Square.file(m.from) << 6 | Square.rank(m.from) << 9 | promo << 12)
}

struct Key: Hashable { let key: UInt64; let move: UInt16 }
var weights: [Key: Int] = [:]
var lines = 0, failed = 0
var names = Openings()

let files = try FileManager.default.contentsOfDirectory(at: dataDir, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "tsv" }.sorted { $0.path < $1.path }
for file in files {
    for row in try String(contentsOf: file, encoding: .utf8).split(separator: "\n").dropFirst() {
        let cols = row.split(separator: "\t", omittingEmptySubsequences: false)
        guard cols.count >= 3 else { continue }
        guard let game = try? Game.load(String(cols[2])) else { failed += 1; continue }
        lines += 1
        names.add(eco: String(cols[0]), name: String(cols[1]), reaching: game.positions[game.moves.count])
        for (i, m) in game.moves.enumerated() {
            let pos = game.positions[i]
            weights[Key(key: hasher.key(pos), move: encode(m, in: pos)), default: 0] += 1
        }
    }
}

var out = Data()
func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.bigEndian) { out.append(contentsOf: $0) } }
for (k, w) in weights.sorted(by: { ($0.key.key, $0.key.move) < ($1.key.key, $1.key.move) }) {
    put(k.key); put(k.move); put(UInt16(min(w, 65535))); put(UInt32(0))
}
try out.write(to: outURL)
print("\(lines) lines (\(failed) unreadable) → \(weights.count) entries, \(out.count) bytes → \(outURL.path)")

let namesURL = outURL.deletingLastPathComponent().appending(path: "openings.tsv")
try names.positionsTSV.write(to: namesURL, atomically: true, encoding: .utf8)
print("\(names.count) named positions → \(namesURL.path)")
