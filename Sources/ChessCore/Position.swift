// Chess rules: board representation, legal move generation, FEN and SAN.
// Squares are 0...63 with 0 = a1, 7 = h1, 56 = a8, 63 = h8.

public enum Side: Int, Sendable, Hashable, Codable {
    case white = 0, black = 1
    public var opposite: Side { self == .white ? .black : .white }
}

public enum PieceKind: Int, Sendable, Hashable, CaseIterable {
    case pawn = 0, knight, bishop, rook, queen, king

    public var letter: Character {
        switch self {
        case .pawn: return "P"
        case .knight: return "N"
        case .bishop: return "B"
        case .rook: return "R"
        case .queen: return "Q"
        case .king: return "K"
        }
    }

    init?(letter: Character) {
        switch letter.uppercased() {
        case "P": self = .pawn
        case "N": self = .knight
        case "B": self = .bishop
        case "R": self = .rook
        case "Q": self = .queen
        case "K": self = .king
        default: return nil
        }
    }
}

public struct Piece: Sendable, Hashable {
    public let kind: PieceKind
    public let side: Side
    public init(_ kind: PieceKind, _ side: Side) { self.kind = kind; self.side = side }

    var fenChar: Character {
        let c = kind.letter
        return side == .white ? c : Character(c.lowercased())
    }
}

public struct CastlingRights: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let whiteKing = CastlingRights(rawValue: 1)
    public static let whiteQueen = CastlingRights(rawValue: 2)
    public static let blackKing = CastlingRights(rawValue: 4)
    public static let blackQueen = CastlingRights(rawValue: 8)
    public static let all: CastlingRights = [.whiteKing, .whiteQueen, .blackKing, .blackQueen]
}

public struct Move: Sendable, Hashable {
    public let from: Int
    public let to: Int
    public let promotion: PieceKind?

    public init(from: Int, to: Int, promotion: PieceKind? = nil) {
        self.from = from; self.to = to; self.promotion = promotion
    }

    /// UCI long algebraic notation, e.g. "e2e4", "e7e8q".
    public var uci: String {
        var s = Square.name(from) + Square.name(to)
        if let p = promotion { s.append(Character(p.letter.lowercased())) }
        return s
    }
}

public enum Square {
    public static func file(_ sq: Int) -> Int { sq & 7 }
    public static func rank(_ sq: Int) -> Int { sq >> 3 }
    public static func make(file: Int, rank: Int) -> Int { rank * 8 + file }
    public static func name(_ sq: Int) -> String {
        let files = Array("abcdefgh")
        return "\(files[file(sq)])\(rank(sq) + 1)"
    }
    public static func parse(_ s: Substring) -> Int? {
        let chars = Array(s)
        guard chars.count == 2,
              let f = "abcdefgh".firstIndex(of: chars[0]).map({ "abcdefgh".distance(from: "abcdefgh".startIndex, to: $0) }),
              let r = chars[1].wholeNumberValue, (1...8).contains(r) else { return nil }
        return make(file: f, rank: r - 1)
    }
    /// True for dark squares (a1 is dark).
    public static func isDark(_ sq: Int) -> Bool { (file(sq) + rank(sq)) % 2 == 0 }
}

public struct Position: Sendable, Hashable {
    public var board: [Piece?]
    public var sideToMove: Side
    public var castling: CastlingRights
    public var epSquare: Int?
    public var halfmoveClock: Int
    public var fullmoveNumber: Int

    public static let startFEN = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
    public static var start: Position { Position(fen: startFEN)! }

    public subscript(_ sq: Int) -> Piece? { board[sq] }

    // MARK: FEN

    public init?(fen: String) {
        let parts = fen.split(separator: " ")
        guard parts.count >= 4 else { return nil }
        var board = [Piece?](repeating: nil, count: 64)
        let rows = parts[0].split(separator: "/")
        guard rows.count == 8 else { return nil }
        for (i, row) in rows.enumerated() {
            let rank = 7 - i
            var file = 0
            for c in row {
                if let n = c.wholeNumberValue {
                    file += n
                } else {
                    guard file < 8, let kind = PieceKind(letter: c) else { return nil }
                    board[Square.make(file: file, rank: rank)] = Piece(kind, c.isUppercase ? .white : .black)
                    file += 1
                }
            }
            guard file == 8 else { return nil }
        }
        self.board = board
        switch parts[1] {
        case "w": sideToMove = .white
        case "b": sideToMove = .black
        default: return nil
        }
        var cr: CastlingRights = []
        for c in parts[2] {
            switch c {
            case "K": cr.insert(.whiteKing)
            case "Q": cr.insert(.whiteQueen)
            case "k": cr.insert(.blackKing)
            case "q": cr.insert(.blackQueen)
            case "-": break
            default: return nil
            }
        }
        castling = cr
        epSquare = parts[3] == "-" ? nil : Square.parse(parts[3])
        halfmoveClock = parts.count > 4 ? Int(parts[4]) ?? 0 : 0
        fullmoveNumber = parts.count > 5 ? Int(parts[5]) ?? 1 : 1
    }

    public var fen: String {
        var s = ""
        for rank in stride(from: 7, through: 0, by: -1) {
            var empty = 0
            for file in 0..<8 {
                if let p = board[Square.make(file: file, rank: rank)] {
                    if empty > 0 { s += "\(empty)"; empty = 0 }
                    s.append(p.fenChar)
                } else {
                    empty += 1
                }
            }
            if empty > 0 { s += "\(empty)" }
            if rank > 0 { s += "/" }
        }
        s += sideToMove == .white ? " w " : " b "
        var c = ""
        if castling.contains(.whiteKing) { c += "K" }
        if castling.contains(.whiteQueen) { c += "Q" }
        if castling.contains(.blackKing) { c += "k" }
        if castling.contains(.blackQueen) { c += "q" }
        s += c.isEmpty ? "-" : c
        s += " " + (epSquare.map(Square.name) ?? "-")
        s += " \(halfmoveClock) \(fullmoveNumber)"
        return s
    }

    /// Key for threefold repetition: placement, side, castling, and en passant only if capturable.
    public var repetitionKey: String {
        let f = fen.split(separator: " ")
        let ep = (epSquare != nil && legalMoves().contains { $0.to == epSquare && board[$0.from]?.kind == .pawn }) ? String(f[3]) : "-"
        return "\(f[0]) \(f[1]) \(f[2]) \(ep)"
    }

    // MARK: Attacks

    static let knightOffsets = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
    static let kingOffsets = [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]
    static let rookDirs = [(1, 0), (-1, 0), (0, 1), (0, -1)]
    static let bishopDirs = [(1, 1), (1, -1), (-1, 1), (-1, -1)]

    @inline(__always)
    static func offset(_ sq: Int, _ df: Int, _ dr: Int) -> Int? {
        let f = Square.file(sq) + df, r = Square.rank(sq) + dr
        guard f >= 0, f < 8, r >= 0, r < 8 else { return nil }
        return r * 8 + f
    }

    public func isAttacked(_ sq: Int, by side: Side) -> Bool {
        // Pawns: a pawn of `side` attacks sq if it sits diagonally behind sq (from side's point of view).
        let pawnDir = side == .white ? -1 : 1
        for df in [-1, 1] {
            if let s = Position.offset(sq, df, pawnDir), let p = board[s], p.side == side, p.kind == .pawn { return true }
        }
        for (df, dr) in Position.knightOffsets {
            if let s = Position.offset(sq, df, dr), let p = board[s], p.side == side, p.kind == .knight { return true }
        }
        for (df, dr) in Position.kingOffsets {
            if let s = Position.offset(sq, df, dr), let p = board[s], p.side == side, p.kind == .king { return true }
        }
        for (dirs, kinds) in [(Position.rookDirs, [PieceKind.rook, .queen]), (Position.bishopDirs, [PieceKind.bishop, .queen])] {
            for (df, dr) in dirs {
                var cur = sq
                while let s = Position.offset(cur, df, dr) {
                    if let p = board[s] {
                        if p.side == side && kinds.contains(p.kind) { return true }
                        break
                    }
                    cur = s
                }
            }
        }
        return false
    }

    public func kingSquare(_ side: Side) -> Int? {
        board.firstIndex { $0 == Piece(.king, side) }
    }

    public var isInCheck: Bool {
        guard let k = kingSquare(sideToMove) else { return false }
        return isAttacked(k, by: sideToMove.opposite)
    }

    // MARK: Move generation

    func pseudoLegalMoves() -> [Move] {
        var moves: [Move] = []
        moves.reserveCapacity(48)
        let us = sideToMove
        for sq in 0..<64 {
            guard let p = board[sq], p.side == us else { continue }
            switch p.kind {
            case .pawn:
                let dir = us == .white ? 1 : -1
                let startRank = us == .white ? 1 : 6
                let promoRank = us == .white ? 7 : 0
                func add(_ to: Int) {
                    if Square.rank(to) == promoRank {
                        for k in [PieceKind.queen, .rook, .bishop, .knight] { moves.append(Move(from: sq, to: to, promotion: k)) }
                    } else {
                        moves.append(Move(from: sq, to: to))
                    }
                }
                if let one = Position.offset(sq, 0, dir), board[one] == nil {
                    add(one)
                    if Square.rank(sq) == startRank, let two = Position.offset(sq, 0, 2 * dir), board[two] == nil {
                        moves.append(Move(from: sq, to: two))
                    }
                }
                for df in [-1, 1] {
                    guard let t = Position.offset(sq, df, dir) else { continue }
                    if let q = board[t], q.side != us { add(t) } else if t == epSquare { moves.append(Move(from: sq, to: t)) }
                }
            case .knight, .king:
                let offs = p.kind == .knight ? Position.knightOffsets : Position.kingOffsets
                for (df, dr) in offs {
                    if let t = Position.offset(sq, df, dr), board[t]?.side != us { moves.append(Move(from: sq, to: t)) }
                }
                if p.kind == .king { addCastling(from: sq, into: &moves) }
            case .bishop, .rook, .queen:
                let dirs: [(Int, Int)] = p.kind == .bishop ? Position.bishopDirs
                    : p.kind == .rook ? Position.rookDirs : Position.rookDirs + Position.bishopDirs
                for (df, dr) in dirs {
                    var cur = sq
                    while let t = Position.offset(cur, df, dr) {
                        if let q = board[t] {
                            if q.side != us { moves.append(Move(from: sq, to: t)) }
                            break
                        }
                        moves.append(Move(from: sq, to: t))
                        cur = t
                    }
                }
            }
        }
        return moves
    }

    private func addCastling(from sq: Int, into moves: inout [Move]) {
        let us = sideToMove, them = us.opposite
        let home = us == .white ? 4 : 60
        guard sq == home else { return }
        let (kRight, qRight): (CastlingRights, CastlingRights) = us == .white ? (.whiteKing, .whiteQueen) : (.blackKing, .blackQueen)
        if castling.contains(kRight), board[home + 3] == Piece(.rook, us),
           board[home + 1] == nil, board[home + 2] == nil,
           !isAttacked(home, by: them), !isAttacked(home + 1, by: them), !isAttacked(home + 2, by: them) {
            moves.append(Move(from: home, to: home + 2))
        }
        if castling.contains(qRight), board[home - 4] == Piece(.rook, us),
           board[home - 1] == nil, board[home - 2] == nil, board[home - 3] == nil,
           !isAttacked(home, by: them), !isAttacked(home - 1, by: them), !isAttacked(home - 2, by: them) {
            moves.append(Move(from: home, to: home - 2))
        }
    }

    public func legalMoves() -> [Move] {
        pseudoLegalMoves().filter { m in
            let next = applying(m)
            guard let k = next.kingSquare(sideToMove) else { return false }
            return !next.isAttacked(k, by: sideToMove.opposite)
        }
    }

    public func legalMoves(from sq: Int) -> [Move] {
        legalMoves().filter { $0.from == sq }
    }

    public func isCastling(_ m: Move) -> Bool {
        board[m.from]?.kind == .king && abs(m.to - m.from) == 2
    }

    public func isEnPassant(_ m: Move) -> Bool {
        board[m.from]?.kind == .pawn && m.to == epSquare && board[m.to] == nil && Square.file(m.from) != Square.file(m.to)
    }

    public func isCapture(_ m: Move) -> Bool {
        board[m.to] != nil || isEnPassant(m)
    }

    /// Plays a move without checking legality.
    public func applying(_ m: Move) -> Position {
        var p = self
        guard let piece = board[m.from] else { return p }
        let us = sideToMove
        let capture = isCapture(m)

        if isEnPassant(m) {
            p.board[m.to + (us == .white ? -8 : 8)] = nil
        }
        if isCastling(m) {
            let (rf, rt) = m.to > m.from ? (m.from + 3, m.from + 1) : (m.from - 4, m.from - 1)
            p.board[rt] = p.board[rf]
            p.board[rf] = nil
        }
        p.board[m.to] = m.promotion.map { Piece($0, us) } ?? piece
        p.board[m.from] = nil

        // Castling rights lost when king/rook moves or a rook is captured on its home square.
        for sq in [m.from, m.to] {
            switch sq {
            case 4: p.castling.subtract([.whiteKing, .whiteQueen])
            case 60: p.castling.subtract([.blackKing, .blackQueen])
            case 0: p.castling.remove(.whiteQueen)
            case 7: p.castling.remove(.whiteKing)
            case 56: p.castling.remove(.blackQueen)
            case 63: p.castling.remove(.blackKing)
            default: break
            }
        }

        p.epSquare = (piece.kind == .pawn && abs(m.to - m.from) == 16) ? (m.from + m.to) / 2 : nil
        p.halfmoveClock = (piece.kind == .pawn || capture) ? 0 : halfmoveClock + 1
        if us == .black { p.fullmoveNumber += 1 }
        p.sideToMove = us.opposite
        return p
    }

    // MARK: Notation

    /// Finds the legal move matching a UCI string such as "e7e8q".
    public func move(uci: String) -> Move? {
        let s = Array(uci)
        guard s.count >= 4,
              let from = Square.parse(Substring(String(s[0...1]))),
              let to = Square.parse(Substring(String(s[2...3]))) else { return nil }
        let promo = s.count > 4 ? PieceKind(letter: s[4]) : nil
        return legalMoves().first { $0.from == from && $0.to == to && $0.promotion == promo }
    }

    /// Standard algebraic notation for a legal move in this position.
    public func san(_ m: Move) -> String {
        guard let piece = board[m.from] else { return m.uci }
        var s: String
        if isCastling(m) {
            s = m.to > m.from ? "O-O" : "O-O-O"
        } else {
            s = ""
            if piece.kind == .pawn {
                if isCapture(m) { s.append(Array("abcdefgh")[Square.file(m.from)]) }
            } else {
                s.append(piece.kind.letter)
                let rivals = legalMoves().filter {
                    $0.to == m.to && $0.from != m.from && board[$0.from]?.kind == piece.kind
                }
                if !rivals.isEmpty {
                    let sameFile = rivals.contains { Square.file($0.from) == Square.file(m.from) }
                    let sameRank = rivals.contains { Square.rank($0.from) == Square.rank(m.from) }
                    let name = Square.name(m.from)
                    if !sameFile { s.append(name.first!) }
                    else if !sameRank { s.append(name.last!) }
                    else { s += name }
                }
            }
            if isCapture(m) { s += "x" }
            s += Square.name(m.to)
            if let promo = m.promotion { s += "=\(promo.letter)" }
        }
        let next = applying(m)
        if next.isInCheck {
            s += next.legalMoves().isEmpty ? "#" : "+"
        }
        return s
    }

    // MARK: Draw rules

    public var hasInsufficientMaterial: Bool {
        var minors: [(PieceKind, Int)] = []
        for sq in 0..<64 {
            guard let p = board[sq], p.kind != .king else { continue }
            switch p.kind {
            case .bishop, .knight: minors.append((p.kind, sq))
            default: return false
            }
        }
        if minors.count <= 1 { return true }
        // Only bishops, all on the same colour of square.
        if minors.allSatisfy({ $0.0 == .bishop }) {
            let colours = Set(minors.map { Square.isDark($0.1) })
            return colours.count == 1
        }
        return false
    }

    /// Counts leaf nodes to `depth`, used to verify move generation.
    public func perft(_ depth: Int) -> Int {
        if depth == 0 { return 1 }
        let moves = legalMoves()
        if depth == 1 { return moves.count }
        return moves.reduce(0) { $0 + applying($1).perft(depth - 1) }
    }
}
