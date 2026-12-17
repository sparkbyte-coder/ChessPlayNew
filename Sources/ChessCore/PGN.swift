import Foundation

public enum LoadError: LocalizedError, Equatable {
    case empty
    case invalidFEN(String)
    case illegalMove(String, moveNumber: Int)
    case notRecognised

    public var errorDescription: String? {
        switch self {
        case .empty: return "Paste a FEN or PGN."
        case .invalidFEN(let why): return "Invalid FEN: \(why)"
        case .illegalMove(let san, let n): return "Illegal or unreadable move \"\(san)\" at move \(n)."
        case .notRecognised: return "Not a valid FEN or PGN."
        }
    }
}

extension Position {
    /// Reasons this position can't be played, or nil if it is fine.
    public var validationError: String? {
        let wk = board.filter { $0 == Piece(.king, .white) }.count
        let bk = board.filter { $0 == Piece(.king, .black) }.count
        if wk != 1 || bk != 1 { return "each side needs exactly one king" }
        for sq in 0..<64 where board[sq]?.kind == .pawn {
            let r = Square.rank(sq)
            if r == 0 || r == 7 { return "pawns can't stand on the first or last rank" }
        }
        if let k = kingSquare(sideToMove.opposite), isAttacked(k, by: sideToMove) {
            return "the side not to move is in check"
        }
        return nil
    }

    /// Finds the legal move written in SAN (tolerates +, #, !, ?, 0-0, missing "=").
    public func move(san raw: String) -> Move? {
        func norm(_ s: String) -> String {
            var t = s.replacingOccurrences(of: "0", with: "O")
                .replacingOccurrences(of: "e.p.", with: "")
                .replacingOccurrences(of: "=", with: "")
            while let last = t.last, "+#!?".contains(last) { t.removeLast() }
            return t
        }
        let target = norm(raw)
        guard !target.isEmpty else { return nil }
        return legalMoves().first { norm(san($0)) == target }
    }
}

extension Game {
    /// Loads a FEN (single line) or a PGN (tags and/or movetext).
    public static func load(_ text: String) throws -> Game {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { throw LoadError.empty }

        // FEN: one line, 8 ranks separated by "/".
        if !trimmed.contains("\n"), !trimmed.contains("["),
           let first = trimmed.split(separator: " ").first, first.split(separator: "/").count == 8 {
            guard let pos = Position(fen: trimmed) else { throw LoadError.invalidFEN("couldn't read it") }
            if let why = pos.validationError { throw LoadError.invalidFEN(why) }
            return Game(start: pos)
        }
        return try parsePGN(trimmed)
    }

    static func parsePGN(_ text: String) throws -> Game {
        // Tags
        var tags: [String: String] = [:]
        let tagRegex = try! NSRegularExpression(pattern: #"\[\s*(\w+)\s+"((?:[^"\\]|\\.)*)"\s*\]"#)
        let ns = text as NSString
        for m in tagRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            tags[ns.substring(with: m.range(at: 1))] = ns.substring(with: m.range(at: 2))
        }
        var movetext = tagRegex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: " ")

        // Strip comments, variations, NAGs.
        var out = ""
        var depth = 0, inBrace = false, inLineComment = false
        for c in movetext {
            if inLineComment { if c == "\n" { inLineComment = false; out.append(" ") }; continue }
            if inBrace { if c == "}" { inBrace = false; out.append(" ") }; continue }
            switch c {
            case "{": inBrace = true
            case ";": inLineComment = true
            case "(": depth += 1
            case ")": depth = max(0, depth - 1); out.append(" ")
            default: if depth == 0 { out.append(c) }
            }
        }
        movetext = out.replacingOccurrences(of: #"\$\d+"#, with: " ", options: .regularExpression)
        // Split "12.e4" / "12...e5" into separate tokens.
        movetext = movetext.replacingOccurrences(of: #"(\d+)\.+"#, with: " ", options: .regularExpression)

        var start = Position.start
        if let fen = tags["FEN"] {
            guard let p = Position(fen: fen) else { throw LoadError.invalidFEN("FEN tag couldn't be read") }
            if let why = p.validationError { throw LoadError.invalidFEN(why) }
            start = p
        }
        var game = Game(start: start)
        let results: Set<String> = ["1-0", "0-1", "1/2-1/2", "*", "½-½"]
        var sawMove = false
        for token in movetext.split(whereSeparator: { $0.isWhitespace }).map(String.init) {
            if results.contains(token) { continue }
            guard let m = game.current.move(san: token) else {
                if !sawMove && tags.isEmpty { throw LoadError.notRecognised }
                throw LoadError.illegalMove(token, moveNumber: game.current.fullmoveNumber)
            }
            game.play(m)
            sawMove = true
        }
        if !sawMove && tags.isEmpty { throw LoadError.notRecognised }
        // Tags last: a Result tag ends the game, and no more moves could be played after it.
        game.tags = tags
        return game
    }
}
