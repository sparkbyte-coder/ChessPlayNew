import SwiftUI
import ChessCore

/// The chessboard, with click and drag moves.
struct BoardView: View {
    @ObservedObject var controller: GameController

    @State private var selected: Int?
    /// Self-test only: start with this square selected.
    var previewSelected: Int? = nil
    @AppStorage("lastMoveStyle") private var lastMoveStyle: LastMoveStyle = .highlight
    @State private var dragFrom: Int?
    @State private var dragLocation: CGPoint = .zero
    @State private var pendingPromotion: (from: Int, to: Int)?

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let sq = size / 8
            ZStack(alignment: .topLeading) {
                squares(sq)
                if lastMoveStyle.showsHighlight, let m = controller.shownLastMove {
                    ForEach([m.from, m.to], id: \.self) { s in
                        let o = origin(of: s, sq)
                        MoveHighlight()
                            .frame(width: sq, height: sq)
                            .position(x: o.x + sq / 2, y: o.y + sq / 2)
                    }
                    .id(m)
                }
                targetMarkers(sq)
                piecesLayer(sq)
                // Drawn over the pieces.
                if lastMoveStyle.showsArrow {
                    MoveArrow(move: controller.shownLastMove, square: sq, center: { center(of: $0, sq) })
                }
                resultBadges(sq)
                classificationBadge(sq)
                if let p = pendingPromotion {
                    promotionPicker(from: p.from, to: p.to, sq: sq)
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * Theme.cornerRadiusRatio, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: size * Theme.cornerRadiusRatio, style: .continuous)
                    .fill(Theme.lightSquare)
                    // Wide, soft shadow so the board lifts off the window.
                    .shadow(color: .black.opacity(0.165), radius: size * 0.032, x: 0, y: size * 0.008)
            )
            .contentShape(Rectangle())
            .gesture(boardGesture(sq))
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .onAppear { if let p = previewSelected { selected = p } }
        .onChange(of: controller.game.moves.count) { _, _ in selected = nil; pendingPromotion = nil }
        .onChange(of: controller.shownPly) { _, _ in selected = nil; dragFrom = nil; pendingPromotion = nil }
    }

    /// After a review: the class of the move shown (Best, Blunder…) as a badge on its square.
    @ViewBuilder
    private func classificationBadge(_ sq: CGFloat) -> some View {
        if let review = controller.currentReview, let m = controller.shownLastMove,
           let r = review.moves[safe: controller.shownPly - 1], r.isNotable {
            let o = origin(of: m.to, sq)
            let d = max(14, sq * 0.3)
            VerdictBadge(verdict: r.verdict, size: d)
                .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                .position(x: o.x + sq - d * 0.55, y: o.y + d * 0.55)
                .allowsHitTesting(false)
                .transition(.scale.combined(with: .opacity))
                .id(controller.shownPly)
        }
    }

    // MARK: Geometry

    private func origin(of square: Int, _ sq: CGFloat) -> CGPoint {
        let f = Square.file(square), r = Square.rank(square)
        let col = controller.flipped ? 7 - f : f
        let row = controller.flipped ? r : 7 - r
        return CGPoint(x: CGFloat(col) * sq, y: CGFloat(row) * sq)
    }

    private func center(of square: Int, _ sq: CGFloat) -> CGPoint {
        let o = origin(of: square, sq)
        return CGPoint(x: o.x + sq / 2, y: o.y + sq / 2)
    }

    private func square(at p: CGPoint, _ sq: CGFloat) -> Int? {
        let col = Int(floor(p.x / sq)), row = Int(floor(p.y / sq))
        guard (0..<8).contains(col), (0..<8).contains(row) else { return nil }
        let f = controller.flipped ? 7 - col : col
        let r = controller.flipped ? row : 7 - row
        return Square.make(file: f, rank: r)
    }

    // MARK: Layers

    private func squares(_ sq: CGFloat) -> some View {
        Canvas { ctx, _ in
            for s in 0..<64 {
                let o = origin(of: s, sq)
                let rect = CGRect(x: o.x, y: o.y, width: sq, height: sq)
                ctx.fill(Path(rect), with: .color(Square.isDark(s) ? Theme.darkSquare : Theme.lightSquare))
                if s == selected && dragFrom == nil {
                    // Click-selected square uses chess.com's yellow; no highlight while dragging.
                    ctx.fill(Path(rect), with: .color(Theme.moveHighlight.opacity(Theme.moveHighlightOpacity)))
                }
            }
            // Red tint on a checked king.
            if controller.shownPosition.isInCheck, let k = controller.shownPosition.kingSquare(controller.shownPosition.sideToMove) {
                let c = center(of: k, sq)
                let g = Gradient(colors: [Theme.accent.opacity(0.65), Theme.accent.opacity(0)])
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - sq * 0.6, y: c.y - sq * 0.6, width: sq * 1.2, height: sq * 1.2)),
                         with: .radialGradient(g, center: c, startRadius: 0, endRadius: sq * 0.6))
            }
        }
    }

    private var activeFrom: Int? { dragFrom ?? selected }

    private func targetMarkers(_ sq: CGFloat) -> some View {
        let pos = controller.shownPosition
        // Keyed by (piece, target) so picking up another piece shrinks the old hints
        // away and pops the new ones in.
        let from = activeFrom ?? -1
        let targets = activeFrom.map { f in Array(Set(pos.legalMoves(from: f).map(\.to))).sorted() } ?? []
        return ZStack(alignment: .topLeading) {
            ForEach(targets.map { from * 64 + $0 }, id: \.self) { key in
                let t = key % 64
                let o = origin(of: t, sq)
                MoveHint(capture: pos[t] != nil, square: sq)
                    .position(x: o.x + sq / 2, y: o.y + sq / 2)
                    .transition(.asymmetric(
                        insertion: .identity,
                        removal: .scale(scale: 0.3).combined(with: .opacity)
                            .animation(.timingCurve(0.33, 1, 0.68, 1, duration: 0.15))))
            }
        }
        .frame(width: sq * 8, height: sq * 8, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private func piecesLayer(_ sq: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(controller.pieces) { bp in
                let dragging = bp.square == dragFrom
                PieceView(piece: bp.piece, size: sq)
                    .position(dragging ? dragLocation : center(of: bp.square, sq))
                    .zIndex(dragging ? 10 : 0)
                    .animation(dragging ? nil : .easeOut(duration: 0.18), value: bp.square)
            }
        }
        .frame(width: sq * 8, height: sq * 8, alignment: .topLeading)
        .animation(.easeOut(duration: 0.18), value: controller.flipped)
        .allowsHitTesting(false)
    }

    /// Winner / loser badges on the kings once the game ends by checkmate or resignation.
    /// Only on the final position: while browsing earlier moves the kings may stand elsewhere.
    @ViewBuilder
    private func resultBadges(_ sq: CGFloat) -> some View {
        let result = controller.result
        if let (winner, lost) = ResultBadge.decided(result), !controller.isBrowsing,
           let wk = controller.position.kingSquare(winner),
           let lk = controller.position.kingSquare(winner.opposite) {
            ZStack(alignment: .topLeading) {
                ForEach([(wk, ResultBadge.Kind.winner), (lk, lost)], id: \.0) { k, kind in
                    let o = origin(of: k, sq)
                    // Top-right corner of the king's square, kept inside the board's rounded edge.
                    ResultBadge(kind: kind, size: sq * 0.4)
                        .position(x: o.x + sq * 0.8, y: o.y + sq * 0.2)
                }
            }
            .frame(width: sq * 8, height: sq * 8, alignment: .topLeading)
            .allowsHitTesting(false)
            .id(result.pgn + "\(controller.game.moves.count)")
        }
    }

    private func promotionPicker(from: Int, to: Int, sq: CGFloat) -> some View {
        let side = controller.shownPosition.sideToMove
        let kinds: [PieceKind] = [.queen, .knight, .rook, .bishop]
        let o = origin(of: to, sq)
        // Stack downward from the top edge, upward from the bottom edge.
        let down = o.y < sq * 4
        return ZStack(alignment: .topLeading) {
            Color.black.opacity(0.25)
                .onTapGesture { pendingPromotion = nil; selected = nil }
            ForEach(Array(kinds.enumerated()), id: \.offset) { i, k in
                Button {
                    pendingPromotion = nil
                    controller.humanMove(Move(from: from, to: to, promotion: k))
                } label: {
                    PieceView(piece: Piece(k, side), size: sq)
                        .background(Circle().fill(Theme.lightSquare).shadow(radius: 3))
                }
                .buttonStyle(.plain)
                .position(x: o.x + sq / 2, y: o.y + sq / 2 + CGFloat(down ? i : -i) * sq)
            }
        }
        .frame(width: sq * 8, height: sq * 8)
    }

    // MARK: Input

    private func boardGesture(_ sq: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                guard pendingPromotion == nil, controller.isHumanTurn else { return }
                if dragFrom == nil {
                    guard hypot(v.translation.width, v.translation.height) > 4,
                          let s = square(at: v.startLocation, sq),
                          controller.shownPosition[s]?.side == controller.humanSide else { return }
                    dragFrom = s
                    selected = nil
                }
                dragLocation = v.location
            }
            .onEnded { v in
                guard pendingPromotion == nil else { return }
                if let from = dragFrom {
                    dragFrom = nil
                    if let to = square(at: v.location, sq), to != from {
                        attempt(from: from, to: to)
                    }
                } else if let s = square(at: v.location, sq) {
                    click(s)
                }
            }
    }

    private func click(_ s: Int) {
        guard controller.isHumanTurn else { selected = nil; return }
        if let from = selected, controller.shownPosition.legalMoves(from: from).contains(where: { $0.to == s }) {
            attempt(from: from, to: s)
        } else if controller.shownPosition[s]?.side == controller.humanSide, s != selected {
            selected = s
        } else {
            selected = nil
        }
    }

    private func attempt(from: Int, to: Int) {
        let legal = controller.shownPosition.legalMoves(from: from).filter { $0.to == to }
        guard !legal.isEmpty else { selected = nil; return }
        if legal.count > 1 {           // promotion: ask which piece
            pendingPromotion = (from, to)
        } else {
            selected = nil
            controller.humanMove(legal[0])
        }
    }
}

struct PieceView: View {
    let piece: Piece
    let size: CGFloat
    /// Shown off the board (tiles, table headers): black pieces get a light rim in dark mode.
    var icon = false
    @Environment(\.displayScale) private var scale
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(GameAssets.sharpnessKey) private var sharpness: Double = GameAssets.defaultSharpness
    @AppStorage(GameAssets.shadowKey) private var shadow: Double = GameAssets.defaultShadow

    var body: some View {
        if let img = GameAssets.shared.pieceImage(piece, squarePoints: size, scale: scale, sharpness: sharpness.rounded()) {
            // Shown at its native pixel size: no further scaling by SwiftUI.
            Image(nsImage: img)
                .interpolation(.none)
                .frame(width: size, height: size)
                // Soft drop shadow down-right (~10 px reach at 90 px squares).
                .shadow(color: .black.opacity(shadow / 100), radius: size * 0.05, x: size * 0.025, y: size * 0.035)
                .shadow(color: rim, radius: 0.7)
                .shadow(color: rim, radius: 0.7)
        } else {
            // Fallback when the piece files are missing.
            Text(Self.glyph(piece.kind))
                .font(.system(size: size * 0.74))
                .foregroundStyle(piece.side == .white ? Color(hex: 0xF6F1E2) : Color(hex: 0x1E1E1E))
                .shadow(color: .black.opacity(piece.side == .white ? 0.9 : 0.3), radius: 0.6)
                .frame(width: size, height: size)
        }
    }

    private var rim: Color {
        icon && colorScheme == .dark && piece.side == .black ? .white.opacity(0.6) : .clear
    }

    static func glyph(_ k: PieceKind) -> String {
        switch k {
        case .king: return "♚"
        case .queen: return "♛"
        case .rook: return "♜"
        case .bishop: return "♝"
        case .knight: return "♞"
        case .pawn: return "♟\u{FE0E}"
        }
    }
}

/// chess.com's last-move highlight: #FFFF33 at 50% over the square, shown instantly
/// (its default board has no transition on highlights).
struct MoveHighlight: View {
    var body: some View {
        Rectangle()
            .fill(Theme.moveHighlight.opacity(Theme.moveHighlightOpacity))
            .allowsHitTesting(false)
    }
}

/// chess.com-style legal-move hint: a dot (about a third of the square) or a capture
/// ring, black at 14%, popping in with a springy overshoot like chess.com's
/// `grow-hint .15s cubic-bezier(.34, 1.56, .64, 1)`.
struct MoveHint: View {
    let capture: Bool
    let square: CGFloat
    @State private var appeared = false

    var body: some View {
        Group {
            if capture {
                Circle()
                    .strokeBorder(Color.black.opacity(0.14), lineWidth: square * 0.07)
                    .frame(width: square, height: square)
                    .scaleEffect(appeared ? 1 : 0.4)
            } else {
                Circle()
                    .fill(Color.black.opacity(0.14))
                    .frame(width: square * 0.33, height: square * 0.33)
                    .scaleEffect(appeared ? 1 : 0)
            }
        }
        .opacity(appeared ? 1 : 0)
        .frame(width: square, height: square)
        .onAppear {
            withAnimation(.timingCurve(0.34, 1.56, 0.64, 1, duration: 0.15)) { appeared = true }
        }
    }
}

/// Round badge on a king when the game is decided: a crown for the winner,
/// # for a checkmated king, a flag for the side that resigned.
struct ResultBadge: View {
    enum Kind { case winner, checkmated, resigned }
    let kind: Kind
    let size: CGFloat
    /// Off in the self-test, whose offscreen renders don't run onAppear animations.
    static var animatesIn = true
    @State private var appeared = !ResultBadge.animatesIn

    /// Winner and how the loser lost, or nil when the game isn't decided.
    static func decided(_ r: GameResult) -> (Side, Kind)? {
        switch r {
        case .checkmate(let w): return (w, .checkmated)
        case .resignation(let w), .recorded(let w?, _): return (w, .resigned)
        default: return nil
        }
    }

    private var symbol: String {
        switch kind {
        case .winner: return "crown.fill"
        case .checkmated: return "number"
        case .resigned: return "flag.fill"
        }
    }

    private var colour: Color { kind == .winner ? Color(hex: 0x3FA34D) : Color(hex: 0xD6453D) }

    var body: some View {
        Circle()
            .fill(colour)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.5, weight: .black))
                    .foregroundStyle(.white)
            )
            .overlay(Circle().strokeBorder(.white, lineWidth: max(1.5, size * 0.08)))
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.3), radius: size * 0.1, y: size * 0.05)
            .scaleEffect(appeared ? 1 : 0.2)
            .opacity(appeared ? 1 : 0)
            .onAppear {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.55).delay(0.2)) { appeared = true }
            }
    }
}
