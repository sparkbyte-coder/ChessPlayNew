import SwiftUI
import ChessCore

/// Players, status and the move list.
struct SidePanel: View {
    @ObservedObject var controller: GameController
    enum Tab: String { case moves = "Moves", review = "Review" }
    @State private var tab: Tab = .moves

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            players
                .padding(16)
            Divider()
            AnalysisSection(controller: controller, analyzer: controller.analyzer)
            Divider()
            // Moves (or the review) sit in a white box, like a score sheet.
            VStack(spacing: 0) {
                tabBar
                Divider()
                switch tab {
                case .moves: MoveList(controller: controller)
                case .review: ReviewTab(controller: controller, reviewer: controller.reviewer, writer: controller.writer)
                }
            }
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.1)))
                .padding(.horizontal, 12).padding(.top, 12)
            HStack(spacing: 8) {
                if controller.thinking { ProgressView().controlSize(.small) }
                Text(controller.statusText)
                    .font(.system(size: 13, weight: controller.result.isOver ? .semibold : .regular))
                    .foregroundStyle(controller.errorMessage != nil ? Theme.accent : .primary)
                Spacer()
                if controller.result.isOver && tab == .moves && controller.currentReview == nil {
                    Button { tab = .review } label: {
                        Label("Review", systemImage: "sparkle.magnifyingglass")
                    }
                    .buttonStyle(PillButtonStyle(compact: true))
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            ForEach([Tab.moves, .review], id: \.self) { t in
                Button { tab = t } label: {
                    HStack(spacing: 4) {
                        Text(t.rawValue)
                        if t == .review, controller.reviewState == .running {
                            ProgressView().controlSize(.mini)
                        }
                    }
                    .font(.system(size: 12, weight: tab == t ? .semibold : .regular))
                    .foregroundStyle(tab == t ? Color.primary : Color.secondary)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(tab == t ? Color.primary.opacity(0.07) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
    }

    private var players: some View {
        VStack(alignment: .leading, spacing: 8) {
            playerRow(side: .white)
            playerRow(side: .black)
        }
    }

    private func playerRow(side: Side) -> some View {
        // A loaded game shows its players (from the PGN) rather than You vs Stockfish.
        let loadedName: String? = controller.isLoadedGame
            ? (controller.game.tags[side == .white ? "White" : "Black"].flatMap { $0.isEmpty || $0 == "?" ? nil : $0 }
               ?? (side == .white ? "White" : "Black"))
            : nil
        let isEngine = loadedName == nil && side != controller.humanSide
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            SideToMoveMarker(side: side, size: 11)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(loadedName ?? (isEngine ? controller.engineName : "You"))
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    if isEngine { levelBadge }
                }
                if isEngine {
                    Text(controller.thinkTimeLabel)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if !controller.result.isOver && controller.position.sideToMove == side {
                Circle().fill(Theme.accent).frame(width: 6, height: 6)
            }
        }
    }
}

extension SidePanel {
    /// The engine's strength for this game, e.g. "Level 5 · ≈ 2197 Elo".
    fileprivate var levelBadge: some View {
        let level = controller.activeSkillLevel
        let full = level >= 20
        return Text("Level \(level) · \(SkillLevel.description(level))")
            .font(.system(size: 11, weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(full ? Theme.accent : Color.primary.opacity(0.75))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Capsule().fill((full ? Theme.accent : Color.primary).opacity(0.08)))
    }
}

struct MoveList: View {
    @ObservedObject var controller: GameController
    @AppStorage(Figurines.defaultsKey) private var figurines = true

    /// One wrapping unit: a move, with its move number in front for White's moves
    /// (and for Black's first move when the game starts with Black: "1… e5").
    private struct Token: Identifiable {
        let ply: Int          // ply reached after this move
        let number: String?   // "12." or "12…"
        let san: String
        var id: Int { ply }
    }

    var body: some View {
        let sans = controller.game.sans
        let start = controller.game.startPosition
        let tokens: [Token] = sans.enumerated().map { i, san in
            // Who plays move i (0-based), and its move number.
            let blackToMove = (start.sideToMove == .black) != !i.isMultiple(of: 2)
            let halfIndex = i + (start.sideToMove == .black ? 1 : 0)
            let no = start.fullmoveNumber + halfIndex / 2
            let number: String? = !blackToMove ? "\(no)." : (i == 0 ? "\(no)…" : nil)
            return Token(ply: i + 1, number: number, san: san)
        }
        let shown = controller.shownPly

        ScrollViewReader { proxy in
            ScrollView {
                FlowLayout(hSpacing: 2, vSpacing: 3) {
                    ForEach(tokens) { t in
                        moveToken(t, shown: shown).id(t.ply)
                    }
                    if controller.result.isOver {
                        Text(controller.result.pgn)
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(height: 1).id("end")
            }
            .onChange(of: sans.count) { _, _ in
                withAnimation { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: shown) { _, new in
                // Keep the viewed move visible while stepping through the game.
                guard new > 0 else { return }
                withAnimation { proxy.scrollTo(new, anchor: nil) }
            }
        }
    }

    /// The review's mark for the move that reached `ply` ("?!", "?", "??" or "").
    private func verdictSymbol(_ ply: Int) -> String {
        controller.currentReview?.moves[safe: ply - 1]?.verdict.symbol ?? ""
    }

    private func verdictColor(_ ply: Int) -> Color {
        controller.currentReview?.moves[safe: ply - 1].map { VerdictMark.color($0.verdict) } ?? .secondary
    }

    private func moveToken(_ t: Token, shown: Int) -> some View {
        let highlighted = t.ply == shown
        return HStack(spacing: 3) {
            if let n = t.number {
                Text(n).foregroundStyle(.secondary).monospacedDigit()
            }
            (Figurines.text(t.san, size: 14, bold: highlighted, enabled: figurines)
                + Text(verdictSymbol(t.ply)).foregroundColor(verdictColor(t.ply)).bold())
                .padding(.horizontal, 4).padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(highlighted ? Theme.accent.opacity(0.14) : .clear)
                )
                .contentShape(Rectangle())
                .onTapGesture { controller.goTo(ply: t.ply) }
                .help("Go to this move")
        }
        .font(.system(size: 14))
        .padding(.leading, t.number != nil ? 4 : 0)
    }
}

/// Lays children out left to right, wrapping to a new line when the width runs out.
struct FlowLayout: Layout {
    var hSpacing: CGFloat = 4
    var vSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            for (index, x) in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                // Centre each item vertically in its row.
                subviews[index].place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + row.y + (row.height - size.height) / 2),
                                      proposal: .unspecified)
            }
        }
    }

    private struct Row { var items: [(Int, CGFloat)] = []; var y: CGFloat = 0; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for (i, sub) in subviews.enumerated() {
            let size = sub.sizeThatFits(.unspecified)
            var row = rows[rows.count - 1]
            let x = row.items.isEmpty ? 0 : row.width + hSpacing
            if !row.items.isEmpty && x + size.width > maxWidth {
                let y = row.y + row.height + vSpacing
                rows.append(Row(items: [(i, 0)], y: y, width: size.width, height: size.height))
                continue
            }
            row.items.append((i, x))
            row.width = x + size.width
            row.height = max(row.height, size.height)
            rows[rows.count - 1] = row
        }
        return rows
    }
}

/// Engine evaluation and best lines as text, with an on/off switch.
struct AnalysisSection: View {
    @ObservedObject var controller: GameController
    @ObservedObject var analyzer: Analyzer
    @AppStorage(Figurines.defaultsKey) private var figurines = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
                .padding(.horizontal, 4)
            if controller.analysisActive { content }
        }
        // Box edges line up with the move list box below (12 pt in from the panel).
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .animation(.easeOut(duration: 0.15), value: controller.analysisActive)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Engine lines")
                .font(.system(size: 13, weight: .semibold))
            if controller.analysisActive, let d = analyzer.lines.first?.depth, d > 0 {
                Text("depth \(d)")
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: Binding(get: { controller.analysisActive },
                                     set: { controller.setAnalysis($0) }))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .help("Show Stockfish's evaluation and best lines (⌘E)")
        }
    }

    /// Room for three lines: rows of 20 pt, 4 pt apart, plus the box's padding.
    private static let rowHeight: CGFloat = 20
    private static let boxHeight: CGFloat = rowHeight * 3 + 4 * 2 + 8 * 2

    /// A white box of fixed height (three lines), whatever it holds, so the panel never jumps.
    private var content: some View {
        boxContent
            .padding(.horizontal, 4).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: Self.boxHeight, maxHeight: Self.boxHeight, alignment: .topLeading)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1)))
    }

    @ViewBuilder
    private var boxContent: some View {
        if let error = analyzer.errorMessage {
            message { Text(error).foregroundStyle(Theme.accent) }
        } else if controller.shownPosition.legalMoves().isEmpty {
            message { Text(controller.shownPosition.isInCheck ? "Checkmate" : "Stalemate").foregroundStyle(.secondary) }
        } else if analyzer.lines.isEmpty {
            message {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Analyzing…").foregroundStyle(.secondary)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(analyzer.lines.prefix(3)) { line in row(line) }
            }
        }
    }

    /// A one-line note in the first row of the box.
    private func message<V: View>(@ViewBuilder _ v: () -> V) -> some View {
        v()
            .font(.system(size: 12.5))
            .padding(.leading, 10)
            .frame(height: Self.rowHeight)
    }

    private func row(_ line: AnalysisLine) -> some View {
        let text = analyzer.position.map { line.text(from: $0) } ?? line.sans.joined(separator: " ")
        return HStack(spacing: 8) {
            Text(line.scoreText)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(width: 46, alignment: .trailing)
                .foregroundStyle(line.id == 1 ? Color.primary : Color.secondary)
            Figurines.text(text, size: 12.5, enabled: figurines)
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(line.id == 1 ? Color.primary : Color.secondary)
            Spacer(minLength: 0)
        }
        .frame(height: Self.rowHeight)
        .help(text)
    }
}
