import SwiftUI
import ChessCore

/// The last-move arrow: gold gradient (light tail → rich head), rounded tail,
/// softly rounded head, L-shaped for knight moves, with a faint shadow.
/// Fades in once the moved piece has finished sliding.
struct MoveArrow: View {
    let move: Move?
    let square: CGFloat
    /// Centre of a square in board coordinates (handles board flipping).
    let center: (Int) -> CGPoint

    @State private var shown = 1.0

    var body: some View {
        Canvas { ctx, _ in
            guard let move, let shape = Self.shape(for: move, sq: square, center: center) else { return }
            ctx.drawLayer { layer in
                layer.opacity = 0.93
                layer.addFilter(.shadow(color: .black.opacity(0.28), radius: square * 0.035, x: 0, y: square * 0.02))
                layer.fill(shape.path, with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Theme.arrowShaft.opacity(0.55), location: 0),
                        .init(color: Theme.arrowShaft, location: 0.55),
                        .init(color: Theme.arrowHead, location: 1),
                    ]),
                    startPoint: shape.tail, endPoint: shape.tip))
            }
        }
        .opacity(shown)
        .allowsHitTesting(false)
        .onChange(of: move) { _, _ in
            shown = 0
            withAnimation(.easeOut(duration: 0.22).delay(0.12)) { shown = 1 }
        }
    }

    struct Shape { let path: Path; let tail: CGPoint; let tip: CGPoint }

    static func shape(for m: Move, sq: CGFloat, center: (Int) -> CGPoint) -> Shape? {
        let a0 = center(m.from), b0 = center(m.to)
        guard a0 != b0 else { return nil }

        // Knight moves bend: long leg first, then the short one.
        let df = abs(Square.file(m.to) - Square.file(m.from)), dr = abs(Square.rank(m.to) - Square.rank(m.from))
        let isKnight = (df == 1 && dr == 2) || (df == 2 && dr == 1)
        let corner: CGPoint? = isKnight
            ? (abs(b0.x - a0.x) > abs(b0.y - a0.y) ? CGPoint(x: b0.x, y: a0.y) : CGPoint(x: a0.x, y: b0.y))
            : nil

        func unit(_ p: CGPoint, _ q: CGPoint) -> CGPoint {
            let l = hypot(q.x - p.x, q.y - p.y); return CGPoint(x: (q.x - p.x) / l, y: (q.y - p.y) / l)
        }
        let u1 = unit(a0, corner ?? b0)          // first segment direction
        let u2 = unit(corner ?? a0, b0)          // last segment direction

        let shaftHalf = sq * 0.065, headHalf = sq * 0.19, headLen = sq * 0.30
        // Tail starts 0.2 square past the from-centre; tip stops ~0.21 before the to-centre.
        let tail = CGPoint(x: a0.x + u1.x * sq * 0.2, y: a0.y + u1.y * sq * 0.2)
        let tip = CGPoint(x: b0.x - u2.x * sq * 0.21, y: b0.y - u2.y * sq * 0.21)
        let base = CGPoint(x: tip.x - u2.x * headLen, y: tip.y - u2.y * headLen)

        var spine = Path()
        spine.move(to: tail)
        if let corner { spine.addArc(tangent1End: corner, tangent2End: base, radius: sq * 0.22) }
        spine.addLine(to: base)
        let shaft = spine.strokedPath(StrokeStyle(lineWidth: shaftHalf * 2, lineCap: .round, lineJoin: .round))

        let n = CGPoint(x: -u2.y, y: u2.x)
        var head = Path()
        head.move(to: tip)
        head.addLine(to: CGPoint(x: base.x + n.x * headHalf, y: base.y + n.y * headHalf))
        head.addLine(to: CGPoint(x: base.x - n.x * headHalf, y: base.y - n.y * headHalf))
        head.closeSubpath()
        // Soften the head's corners.
        let roundedHead = head.union(head.strokedPath(StrokeStyle(lineWidth: sq * 0.045, lineJoin: .round)))

        return Shape(path: shaft.union(roundedHead), tail: tail, tip: tip)
    }
}
