import SwiftUI
import ChessCore

/// Board with evaluation bar, coordinates, side-to-move marker and control bar.
struct BoardPanel: View {
    @ObservedObject var controller: GameController
    /// Hidden while playing; kept for the analysis mode planned later.
    var showEvalBar = false

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                // Whole-point square size keeps squares and pieces on the pixel grid. The board
                // takes 80% of the largest size that fits, centred in the panel.
                let board = floor(max(200, min(geo.size.width - 110, geo.size.height - 50) * 0.8) / 8) * 8
                let sq = board / 8
                let evalWidth = max(12, board * 0.025)
                HStack(alignment: .top, spacing: 0) {
                    Spacer(minLength: 0)
                    if showEvalBar {
                        EvalBar(cp: controller.evalCP, mate: controller.evalMate, flipped: controller.flipped)
                            .frame(width: evalWidth, height: board)
                    }
                    // Rank numbers
                    VStack(spacing: 0) {
                        ForEach(0..<8, id: \.self) { row in
                            Text("\(controller.flipped ? row + 1 : 8 - row)")
                                .frame(height: sq)
                        }
                    }
                    .font(.system(size: sq * 0.2, weight: .medium))
                    .foregroundStyle(Theme.coordinate)
                    .frame(width: max(28, sq * 0.45))
                    VStack(spacing: 0) {
                        Group {
                            if let lv = controller.lineView {
                                LineBoardView(line: lv.line, board: lv.board, index: lv.index, flipped: controller.flipped,
                                              cornerRadius: board * Theme.cornerRadiusRatio)
                                    .shadow(color: .black.opacity(0.165), radius: board * 0.032, x: 0, y: board * 0.008)
                                    .overlay(alignment: .top) { lineBanner(lv).offset(y: -18) }
                            } else {
                                BoardView(controller: controller)
                            }
                        }
                        .frame(width: board, height: board)
                        // File letters + side-to-move marker
                        HStack(spacing: 0) {
                            ForEach(0..<8, id: \.self) { col in
                                Text(String(Array("ABCDEFGH")[controller.flipped ? 7 - col : col]))
                                    .frame(width: sq)
                            }
                        }
                        .font(.system(size: sq * 0.2, weight: .medium))
                        .foregroundStyle(Theme.coordinate)
                        .frame(height: max(28, sq * 0.45))
                        .overlay(alignment: .trailing) {
                            SideToMoveMarker(side: controller.shownPosition.sideToMove, size: sq * 0.22)
                                .offset(x: sq * 0.37)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
            }
            ControlBar(controller: controller)
        }
    }

    /// Over a line from the review: what it is, step buttons, and the way back to the game.
    private func lineBanner(_ lv: LineViewState) -> some View {
        HStack(spacing: 10) {
            Text(lv.title)
                .font(.system(size: 12, weight: .semibold))
            if !lv.line.moves.isEmpty {
                Text("\(lv.index)/\(lv.line.moves.count)")
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Button { controller.stepBack() } label: { Image(systemName: "chevron.left") }
                    .disabled(lv.index == 0)
                Button { controller.stepForward() } label: { Image(systemName: "chevron.right") }
                    .disabled(lv.index == lv.line.moves.count)
            }
            Divider().frame(height: 14)
            Button("Back to game") { controller.closeLine() }
                .keyboardShortcut(.escape, modifiers: [])
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12).padding(.vertical, 5)
        .background(Capsule().fill(.regularMaterial).shadow(color: .black.opacity(0.15), radius: 4, y: 1))
    }
}

struct EvalBar: View {
    let cp: Int
    let mate: Int?
    let flipped: Bool

    /// Share of the bar given to White (0...1).
    private var whiteShare: Double {
        if let mate { return mate > 0 ? 1 : 0 }
        let x = Double(cp)
        return 1 / (1 + exp(-0.0045 * x))
    }

    private var label: String {
        if let mate { return "M\(abs(mate))" }
        let v = Double(abs(cp)) / 100
        return v >= 10 ? String(format: "%.0f", v) : String(format: "%.1f", v)
    }

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let whiteH = h * whiteShare
            ZStack(alignment: flipped ? .top : .bottom) {
                Theme.evalBlack
                Theme.evalWhite.frame(height: whiteH)
                // Number sits at the end of whoever is better.
                let whiteBetter = mate.map { $0 > 0 } ?? (cp >= 0)
                Text(label)
                    .font(.system(size: max(8, w * 0.5), weight: .semibold))
                    .foregroundStyle(whiteBetter ? Color(hex: 0x555555) : Color(hex: 0xECE9E4))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.vertical, 4)
                    .frame(maxHeight: .infinity, alignment: (whiteBetter != flipped) ? .bottom : .top)
            }
            .frame(width: w, height: h)
            .clipShape(Capsule(style: .continuous))
            .animation(.easeInOut(duration: 0.35), value: whiteShare)
        }
    }
}

struct SideToMoveMarker: View {
    let side: Side
    let size: CGFloat
    var body: some View {
        Circle()
            // Solid light and dark discs, so both read the same on light and dark backgrounds.
            .fill(side == .white ? Color(hex: 0xF4F2EE) : Color(hex: 0x2A2A2A))
            .overlay(Circle().strokeBorder(Color(hex: 0x6E6E6E), lineWidth: 1))
            .frame(width: size, height: size)
            .help(side == .white ? "White to move" : "Black to move")
    }
}

struct ControlBar: View {
    @ObservedObject var controller: GameController
    @State private var confirmResign = false

    var body: some View {
        ZStack {
            // Move navigation, centred under the board.
            ToolGroup {
                tool("backward.end.fill", "First move (↑)") { controller.goToStart() }
                    .disabled(controller.shownPly == 0)
                tool("chevron.left", "Previous move (←)") { controller.stepBack() }
                    .disabled(controller.shownPly == 0)
                tool("chevron.right", "Next move (→)") { controller.stepForward() }
                    .disabled(!controller.isBrowsing)
                tool("forward.end.fill", "Latest move (↓)") { controller.goToEnd() }
                    .disabled(!controller.isBrowsing)
            }

            HStack {
                Button { controller.goHome() } label: {
                    Label("Home", systemImage: "house")
                }
                .buttonStyle(PillButtonStyle(compact: true))
                .help("Home: start a new game (⇧⌘H)")

                if let drill = controller.drill {
                    // Endgame drill: same position again, or a new one.
                    ToolGroup {
                        tool("arrow.counterclockwise", "Retry this \(drill.title.lowercased()) position (⌘R)") {
                            controller.retryDrill()
                        }
                        tool("shuffle", "New \(drill.title.lowercased()) position (⇧⌘R)") {
                            controller.newDrillPosition()
                        }
                    }
                }

                Spacer()

                ToolGroup {
                    tool("arrow.triangle.2.circlepath", "Flip board (⌘F)") { controller.flipped.toggle() }
                    tool("bolt.fill", "Move now (⌘.)") { controller.moveNow() }
                        .disabled(!controller.thinking)
                    Menu {
                        Button("Copy FEN") { controller.copyFEN() }
                        Button("Copy PGN") { controller.copyPGN() }
                        Divider()
                        Button("New Game from Position…") { controller.openPositionGame() }
                    } label: {
                        Image(systemName: "square.on.square")
                    }
                    .menuStyle(.button)
                    .buttonStyle(ToolButtonStyle())
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Copy FEN / PGN")
                    Button { confirmResign = true } label: { Image(systemName: "flag.fill") }
                        .buttonStyle(ToolButtonStyle(destructive: true))
                        .help("Resign")
                        .disabled(controller.result.isOver)
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
        .confirmationDialog("Resign this game?", isPresented: $confirmResign) {
            Button("Resign", role: .destructive) { controller.resign() }
            Button("Keep Playing", role: .cancel) {}
        }
    }

    private func tool(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(ToolButtonStyle())
            .help(help)
    }
}
