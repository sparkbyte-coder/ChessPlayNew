import Foundation

/// Opening names from the lichess chess-openings list (CC0), looked up by position, so move
/// orders that transpose get the same name. MakeBook turns the list (moves per name, slow to
/// replay) into a table by position (`positionsTSV`), which the app reads quickly.
public struct Openings: Sendable {
    public struct Opening: Sendable, Equatable {
        public let eco: String
        public let name: String
    }

    private var byPosition: [String: Opening] = [:]

    public init() {}

    /// Reads TSV text (with or without the "eco name pgn" header). Later lines win for the same position.
    public mutating func add(tsv: String) {
        for line in tsv.split(separator: "\n") {
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard parts.count >= 3, parts[0] != "eco", let game = try? Game.load(String(parts[2])) else { continue }
            add(eco: String(parts[0]), name: String(parts[1]), reaching: game.positions[game.moves.count])
        }
    }

    public mutating func add(eco: String, name: String, reaching pos: Position) {
        byPosition[Self.key(pos)] = Opening(eco: eco, name: name)
    }

    /// "position key \t eco \t name" per line, sorted.
    public var positionsTSV: String {
        byPosition.sorted { $0.key < $1.key }.map { "\($0.key)\t\($0.value.eco)\t\($0.value.name)" }.joined(separator: "\n") + "\n"
    }

    /// Reads `positionsTSV`.
    public init(positionsTSV: String) {
        for line in positionsTSV.split(separator: "\n") {
            let p = line.split(separator: "\t", omittingEmptySubsequences: false)
            if p.count >= 3 { byPosition[String(p[0])] = Opening(eco: String(p[1]), name: String(p[2])) }
        }
    }

    public var count: Int { byPosition.count }

    /// The most specific named opening the game passed through, and the ply it was reached at.
    public func classify(_ game: Game) -> (opening: Opening, ply: Int)? {
        var found: (Opening, Int)?
        for (ply, pos) in game.positions.enumerated() {
            if let o = byPosition[Self.key(pos)] { found = (o, ply) }
        }
        return found
    }

    /// Board, side to move and castling rights: the en-passant square is left out, since
    /// writers differ on when to give it.
    static func key(_ pos: Position) -> String {
        pos.fen.split(separator: " ").prefix(3).joined(separator: " ")
    }
}
