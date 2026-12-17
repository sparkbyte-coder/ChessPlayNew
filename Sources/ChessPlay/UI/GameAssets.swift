import AppKit
import ChessCore

/// Piece artwork: the standard "Cburnett" set from Wikimedia Commons (by Colin M.L. Burnett,
/// GPL-2.0-or-later / BSD-3-Clause), as SVG files in Resources/Pieces/cburnett.
/// The SVGs are rendered into bitmaps at the exact pixel size, so pieces are sharp at any
/// board size. If the files are missing, Unicode pieces are used instead.
@MainActor
final class GameAssets {
    static let shared = GameAssets()

    private var svgs: [Piece: NSImage] = [:]
    /// Rendered pieces, keyed by pixel size.
    private var cache: [Int: [Piece: NSImage]] = [:]
    /// The sharpness the SVGs were last coloured for.
    private var loadedSharpness: Double = -1

    /// Piece sharpness (Settings ▸ Pieces): 0 = soft ivory/charcoal, 100 = pure white and black.
    nonisolated static let sharpnessKey = "pieceSharpness"
    nonisolated static let defaultSharpness: Double = 40
    /// Piece shadow strength (Settings ▸ Pieces), 0–100 = shadow opacity in percent.
    nonisolated static let shadowKey = "pieceShadow"
    nonisolated static let defaultShadow: Double = 43

    var hasPieces: Bool { svgs.count == 12 }

    private init() {
        load(sharpness: UserDefaults.standard.object(forKey: Self.sharpnessKey) as? Double ?? Self.defaultSharpness)
    }

    /// Soft colour as stored in the SVG files → its pure (sharp) counterpart.
    private static let colourPairs: [(soft: UInt32, sharp: UInt32)] = [
        (0xF3EFE6, 0xFFFFFF),  // white body
        (0x3B3B3B, 0x000000),  // white-piece outline
        (0x383838, 0x000000),  // black body and outline
        (0xC9C4BA, 0xFFFFFF),  // black-piece detail lines
    ]

    private static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> String {
        func ch(_ v: UInt32, _ shift: UInt32) -> Double { Double((v >> shift) & 0xFF) }
        let parts = [16, 8, 0].map { s in Int((ch(a, UInt32(s)) * (1 - t) + ch(b, UInt32(s)) * t).rounded()) }
        return String(format: "#%02X%02X%02X", parts[0], parts[1], parts[2])
    }

    private func load(sharpness: Double) {
        let t = min(max(sharpness / 100, 0), 1)
        svgs = [:]
        cache = [:]
        loadedSharpness = sharpness
        for side in [Side.white, .black] {
            for kind in PieceKind.allCases {
                let name = (side == .white ? "w" : "b") + String(kind.letter)
                guard let url = AppResources.url("Pieces/cburnett/\(name).svg"),
                      var text = try? String(contentsOf: url, encoding: .utf8) else { continue }
                for pair in Self.colourPairs {
                    text = text.replacingOccurrences(of: String(format: "#%06X", pair.soft),
                                                     with: Self.mix(pair.soft, pair.sharp, t),
                                                     options: .caseInsensitive)
                }
                if let img = NSImage(data: Data(text.utf8)) { svgs[Piece(kind, side)] = img }
            }
        }
    }

    /// The piece's SVG, for drawing at any size (figurines in the move list, the app icon).
    func vector(_ piece: Piece) -> NSImage? { svgs[piece] }

    /// The piece rendered for a square of `squarePoints` points at the screen's `scale`.
    func pieceImage(_ piece: Piece, squarePoints: CGFloat, scale: CGFloat, sharpness: Double = GameAssets.defaultSharpness) -> NSImage? {
        if sharpness != loadedSharpness { load(sharpness: sharpness) }
        guard let svg = svgs[piece] else { return nil }
        let px = max(8, Int((squarePoints * scale).rounded()))
        if let hit = cache[px]?[piece] { return hit }
        if cache[px] == nil && cache.count >= 4 { cache.removeAll() }

        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        svg.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()

        let img = NSImage(size: NSSize(width: CGFloat(px) / scale, height: CGFloat(px) / scale))
        img.addRepresentation(rep)
        cache[px, default: [:]][piece] = img
        return img
    }
}
