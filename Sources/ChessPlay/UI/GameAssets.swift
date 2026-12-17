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

    var hasPieces: Bool { svgs.count == 12 }

    private init() {
        for side in [Side.white, .black] {
            for kind in PieceKind.allCases {
                let name = (side == .white ? "w" : "b") + String(kind.letter)
                if let url = AppResources.url("Pieces/cburnett/\(name).svg"), let img = NSImage(contentsOf: url) {
                    svgs[Piece(kind, side)] = img
                }
            }
        }
    }

    /// The piece's SVG, for drawing at any size (figurines in the move list, the app icon).
    func vector(_ piece: Piece) -> NSImage? { svgs[piece] }

    /// The piece rendered for a square of `squarePoints` points at the screen's `scale`.
    func pieceImage(_ piece: Piece, squarePoints: CGFloat, scale: CGFloat) -> NSImage? {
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
