import SwiftUI
import ChessCore

/// Figurine notation: K Q R B N in moves drawn as small Cburnett pieces, as in printed chess
/// books. Turned on and off with Game → Piece Symbols in Moves.
enum Figurines {
    static let defaultsKey = "figurineNotation"

    private static let kinds: [Character: PieceKind] = ["K": .king, "Q": .queen, "R": .rook, "B": .bishop, "N": .knight]
    @MainActor private static var cache: [String: NSImage] = [:]

    @MainActor static var available: Bool { GameAssets.shared.hasPieces }

    /// A piece sized to sit in a line of text of `size` points.
    @MainActor private static func glyph(_ kind: PieceKind, size: CGFloat) -> NSImage? {
        let key = "\(kind)-\(size)"
        if let hit = cache[key] { return hit }
        guard let svg = GameAssets.shared.vector(Piece(kind, .white)) else { return nil }
        let side = (size * 1.2).rounded()
        let img = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            svg.draw(in: rect)
            return true
        }
        cache[key] = img
        return img
    }

    /// Move text with piece letters swapped for figurines. The rest stays in the system font.
    @MainActor static func text(_ s: String, size: CGFloat, bold: Bool = false, enabled: Bool) -> Text {
        let base = Font.system(size: size, weight: bold ? .semibold : .regular)
        guard enabled, available else { return Text(s).font(base) }
        var result = Text("")
        var run = ""
        for ch in s {
            // Only K Q R B N are upper case in a move (files are lower case, castling is O-O).
            if let kind = kinds[ch], let img = glyph(kind, size: size) {
                if !run.isEmpty { result = result + Text(run).font(base); run = "" }
                result = result + Text(Image(nsImage: img)).baselineOffset(-size * 0.2)
            } else {
                run.append(ch)
            }
        }
        if !run.isEmpty { result = result + Text(run).font(base) }
        return result
    }
}
