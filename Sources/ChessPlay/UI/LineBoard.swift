import SwiftUI
import ChessCore

/// A board drawn from one of Stockfish's lines: the position after `index` moves, the AI's
/// arrows and squares on the first position, and the last line move highlighted after that.
struct LineBoardView: View {
    let line: MoveBoard.Line
    let board: MoveBoard
    let index: Int
    let flipped: Bool
    var cornerRadius: CGFloat = 8

    static let arrowColor = Color(hex: 0x2F8F4E)
    static let markColor = Color(hex: 0xE5533D)

    private var position: Position {
        line.moves.prefix(index).reduce(line.start) { $0.applying($1) }
    }

    var body: some View {
        GeometryReader { geo in
            let sq = min(geo.size.width, geo.size.height) / 8
            let pos = position
            let last = index > 0 ? line.moves[index - 1] : nil
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    for s in 0..<64 {
                        let rect = CGRect(origin: origin(s, sq), size: CGSize(width: sq, height: sq))
                        ctx.fill(Path(rect), with: .color(Square.isDark(s) ? Theme.darkSquare : Theme.lightSquare))
                        if let last, s == last.from || s == last.to {
                            ctx.fill(Path(rect), with: .color(Theme.moveHighlight.opacity(Theme.moveHighlightOpacity)))
                        }
                    }
                    if index == 0 {
                        for s in board.highlights {
                            let c = center(s, sq)
                            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - sq * 0.44, y: c.y - sq * 0.44, width: sq * 0.88, height: sq * 0.88)),
                                       with: .color(Self.markColor.opacity(0.85)), lineWidth: max(1.5, sq * 0.08))
                        }
                    }
                }
                ForEach(0..<64, id: \.self) { s in
                    if let p = pos[s] {
                        PieceView(piece: p, size: sq)
                            .position(center(s, sq))
                    }
                }
                Canvas { ctx, _ in
                    let arrows: [(Move, Color)] = index == 0
                        ? board.arrows.map { (Move(from: $0.from, to: $0.to), Self.arrowColor) }
                        : last.map { [($0, Theme.arrowHead)] } ?? []
                    for (m, color) in arrows {
                        guard let shape = MoveArrow.shape(for: m, sq: sq, center: { center($0, sq) }) else { continue }
                        ctx.fill(shape.path, with: .color(color.opacity(0.82)))
                    }
                }
                .allowsHitTesting(false)
            }
            .frame(width: sq * 8, height: sq * 8)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func origin(_ s: Int, _ sq: CGFloat) -> CGPoint {
        let f = Square.file(s), r = Square.rank(s)
        return CGPoint(x: CGFloat(flipped ? 7 - f : f) * sq, y: CGFloat(flipped ? r : 7 - r) * sq)
    }

    private func center(_ s: Int, _ sq: CGFloat) -> CGPoint {
        let o = origin(s, sq)
        return CGPoint(x: o.x + sq / 2, y: o.y + sq / 2)
    }
}

/// The board in a move card: the AI's chosen line, steppable, and openable on the main board.
struct LineViewer: View {
    @ObservedObject var controller: GameController
    let line: MoveBoard.Line
    let board: MoveBoard
    let title: String
    let ply: Int
    @AppStorage(Figurines.defaultsKey) private var figurines = true
    @State private var index = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    controller.showLine(LineViewState(line: line, board: board, index: index, title: title, ply: ply))
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Open on the main board")
            }
            LineBoardView(line: line, board: board, index: index, flipped: controller.flipped)
                .frame(maxWidth: 240)
                .frame(maxWidth: .infinity)
                .onTapGesture { if index < line.moves.count { index += 1 } }
            if !line.moves.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    stepButton("chevron.left", enabled: index > 0) { index -= 1 }
                    LineMoves(line: line, index: index, figurines: figurines) { index = $0 }
                    Spacer(minLength: 0)
                    stepButton("chevron.right", enabled: index < line.moves.count) { index += 1 }
                }
            }
        }
        .animation(.easeOut(duration: 0.15), value: index)
    }

    private func stepButton(_ symbol: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold))
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.primary.opacity(0.06)))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }
}

/// The line's moves as clickable chips: "18.exd5 Nf4 19.Nd2"; the one on the board is marked.
struct LineMoves: View {
    let line: MoveBoard.Line
    let index: Int
    let figurines: Bool
    let select: (Int) -> Void

    var body: some View {
        FlowLayout(hSpacing: 3, vSpacing: 3) {
            ForEach(Array(line.sans.enumerated()), id: \.offset) { i, san in
                Button { select(i + 1) } label: {
                    Figurines.text(label(i, san), size: 12, bold: i + 1 == index, enabled: figurines)
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 4).fill(i + 1 == index ? Theme.arrowHead.opacity(0.3) : .clear))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func label(_ i: Int, _ san: String) -> String {
        let whiteFirst = line.start.sideToMove == .white
        let n = line.start.fullmoveNumber + (i + (whiteFirst ? 0 : 1)) / 2
        let white = (i % 2 == 0) == whiteFirst
        if white { return "\(n).\(san)" }
        return i == 0 ? "\(n)...\(san)" : san
    }
}

/// A line shown on the main board in place of the game.
struct LineViewState: Equatable {
    let line: MoveBoard.Line
    let board: MoveBoard
    var index: Int
    let title: String
    /// The game move the line belongs to.
    let ply: Int
}
