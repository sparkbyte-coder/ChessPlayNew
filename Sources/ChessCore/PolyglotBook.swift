import Foundation

/// A Polyglot opening book (.bin): 16-byte big-endian entries sorted by position key.
/// Format: http://hgm.nubati.net/book_format.html
public struct PolyglotBook: Sendable {
    public struct Entry: Sendable, Hashable {
        public let move: Move
        /// How often/strongly the move was played; higher = more popular.
        public let weight: Int
        public init(move: Move, weight: Int) { self.move = move; self.weight = weight }
    }

    public enum LoadError: Error { case badKeyTable, badBook }

    private let data: Data
    private let randoms: [UInt64]
    private var count: Int { data.count / 16 }

    /// - Parameters:
    ///   - data: contents of the .bin file.
    ///   - randoms: the standard 781 Polyglot Random64 values.
    public init(data: Data, randoms: [UInt64]) throws {
        guard randoms.count == 781 else { throw LoadError.badKeyTable }
        guard data.count % 16 == 0, !data.isEmpty else { throw LoadError.badBook }
        self.data = data
        self.randoms = randoms
    }

    /// Parses the Random64 table from text holding 781 hex numbers (0x-prefixed or not).
    public static func parseRandoms(_ text: String) throws -> [UInt64] {
        let values = text.split(whereSeparator: { !$0.isHexDigit && $0 != "x" && $0 != "X" })
            .compactMap { tok -> UInt64? in
                var s = Substring(tok)
                if s.hasPrefix("0x") || s.hasPrefix("0X") { s = s.dropFirst(2) }
                return UInt64(s, radix: 16)
            }
        guard values.count == 781 else { throw LoadError.badKeyTable }
        return values
    }

    // MARK: Key

    public func key(_ pos: Position) -> UInt64 {
        var k: UInt64 = 0
        for sq in 0..<64 {
            guard let p = pos[sq] else { continue }
            // Polyglot piece order: bp wp bn wn bb wb br wr bq wq bk wk
            let kind = 2 * p.kind.rawValue + (p.side == .white ? 1 : 0)
            k ^= randoms[64 * kind + sq]
        }
        if pos.castling.contains(.whiteKing) { k ^= randoms[768] }
        if pos.castling.contains(.whiteQueen) { k ^= randoms[769] }
        if pos.castling.contains(.blackKing) { k ^= randoms[770] }
        if pos.castling.contains(.blackQueen) { k ^= randoms[771] }
        // En passant counts only if a pawn of the side to move stands next to the pushed pawn.
        if let ep = pos.epSquare {
            let file = Square.file(ep)
            let rank = pos.sideToMove == .white ? 4 : 3   // rank of the capturing pawns (0-based)
            let ours = Piece(.pawn, pos.sideToMove)
            let beside = [file - 1, file + 1].filter { (0..<8).contains($0) }
            if beside.contains(where: { pos[Square.make(file: $0, rank: rank)] == ours }) {
                k ^= randoms[772 + file]
            }
        }
        if pos.sideToMove == .white { k ^= randoms[780] }
        return k
    }

    // MARK: Lookup

    private func u64(at offset: Int) -> UInt64 {
        var v: UInt64 = 0
        for i in 0..<8 { v = v << 8 | UInt64(data[data.startIndex + offset + i]) }
        return v
    }
    private func u16(at offset: Int) -> Int {
        Int(data[data.startIndex + offset]) << 8 | Int(data[data.startIndex + offset + 1])
    }

    /// Legal book moves for `pos`, most popular first. Moves with weight 0 are skipped.
    public func entries(for pos: Position) -> [Entry] {
        let target = key(pos)
        var lo = 0, hi = count
        while lo < hi {
            let mid = (lo + hi) / 2
            if u64(at: mid * 16) < target { lo = mid + 1 } else { hi = mid }
        }
        let legal = pos.legalMoves()
        var out: [Entry] = []
        var i = lo
        while i < count, u64(at: i * 16) == target {
            let raw = u16(at: i * 16 + 8), weight = u16(at: i * 16 + 10)
            i += 1
            guard weight > 0, let m = decode(raw, in: pos, legal: legal),
                  !out.contains(where: { $0.move == m }) else { continue }
            out.append(Entry(move: m, weight: weight))
        }
        return out.sorted { $0.weight > $1.weight }
    }

    private func decode(_ raw: Int, in pos: Position, legal: [Move]) -> Move? {
        let to = Square.make(file: raw & 7, rank: (raw >> 3) & 7)
        let from = Square.make(file: (raw >> 6) & 7, rank: (raw >> 9) & 7)
        let promo: PieceKind? = switch (raw >> 12) & 7 {
            case 1: .knight
            case 2: .bishop
            case 3: .rook
            case 4: .queen
            default: nil
        }
        var dest = to
        // Castling is stored as "king takes own rook" (e1h1); we use e1g1.
        if pos[from]?.kind == .king, let r = pos[to], r.kind == .rook, r.side == pos[from]?.side {
            dest = to > from ? from + 2 : from - 2
        }
        let m = Move(from: from, to: dest, promotion: promo)
        return legal.contains(m) ? m : nil
    }
}

/// Picks a book move: drops rare moves (under `minShare` of the position's total weight,
/// but always keeps the most popular), then among the `top` most popular of the rest plays
/// the one played longest ago (never-played moves first, in popularity order).
public enum BookPicker {
    public static func choose(_ entries: [PolyglotBook.Entry], top: Int = 10, minShare: Double = 0.05,
                              lastPlayed: (Move) -> Double?) -> PolyglotBook.Entry? {
        let total = Double(entries.reduce(0) { $0 + $1.weight })
        // entries are already most-popular first
        let popular = entries.enumerated()
            .filter { $0.offset == 0 || Double($0.element.weight) >= minShare * total }
            .map(\.element)
        let candidates = Array(popular.prefix(top))
        return candidates.enumerated().min { a, b in
            let ta = lastPlayed(a.element.move) ?? -.infinity
            let tb = lastPlayed(b.element.move) ?? -.infinity
            return ta != tb ? ta < tb : a.offset < b.offset
        }?.element
    }
}
