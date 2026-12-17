import SwiftUI
import AppKit
import ChessCore

/// The Review tab: choose your side and level, then Stockfish's verdict on the game (accuracy,
/// move classes, the move on the board) and the AI's move-by-move explanation for your side.
struct ReviewTab: View {
    @ObservedObject var controller: GameController
    @ObservedObject var reviewer: GameReviewer
    @ObservedObject var writer: ReviewWriter
    @AppStorage(Figurines.defaultsKey) private var figurines = true
    /// The class table also lists Good, Book and Inaccuracy.
    @State private var allClasses = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                switch controller.reviewState {
                case .running: progress
                case .failed(let message): failed(message)
                case .idle:
                    if let review = controller.currentReview { results(review) } else { setup }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // Show the saved AI text for this game, side and level.
        .task(id: writerSelection) {
            if controller.currentReview != nil {
                writer.select(key: ReviewStore.key(for: controller.game), side: controller.reviewSide, level: controller.reviewLevel)
            }
        }
    }

    private var writerSelection: String {
        "\(controller.currentReview != nil)|\(controller.game.moves.count)|\(controller.reviewSide)|\(controller.reviewLevel)"
    }

    // MARK: Setup

    private var sidePicker: some View {
        Picker("Side", selection: $controller.reviewSide) {
            Text("White").tag(Side.white)
            Text("Black").tag(Side.black)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private var levelPicker: some View {
        Picker("Level", selection: $controller.reviewLevel) {
            ForEach(ReviewLevel.allCases) { Text($0.title).tag($0) }
        }
        .labelsHidden()
    }

    private func settingRow<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .leading)
            content()
        }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Game Review")
                .font(.system(size: 15, weight: .semibold))
            settingRow("Review") { sidePicker }
            settingRow("Your level") { levelPicker }
            Button {
                controller.startReview()
            } label: {
                Label("Start Review", systemImage: "sparkle.magnifyingglass")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButtonStyle(prominent: true))
            .keyboardShortcut(.defaultAction)
            .disabled(!controller.canReview)
            if !controller.canReview {
                Text(controller.game.moves.isEmpty ? "No moves yet." : "Finish the game to review it.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .controlSize(.regular)
        .padding(16)
        .background(Card())
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Analysing the game…")
                .font(.system(size: 15, weight: .semibold))
            ProgressView(value: Double(reviewer.done), total: Double(max(1, reviewer.total)))
                .tint(Theme.accent)
            HStack {
                Text(progressText)
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Stop") { controller.cancelReview() }
                    .buttonStyle(PillButtonStyle(compact: true))
            }
        }
        .padding(16)
        .background(Card())
    }

    private var progressText: String {
        var s = "Move \(min(reviewer.done + 1, max(1, reviewer.total))) of \(reviewer.total)"
        if let left = reviewer.secondsLeft {
            s += left < 60 ? " · under a minute left" : " · about \(Int((left / 60).rounded())) min left"
        }
        return s
    }

    private func failed(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(Theme.accent)
                .fixedSize(horizontal: false, vertical: true)
            Button("Try again") { controller.startReview() }
                .buttonStyle(PillButtonStyle(compact: true))
        }
        .padding(16)
        .background(Card())
    }

    // MARK: Results

    private func results(_ review: GameReview) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            accuracyHeader(review)
            openingRow
            classTable(review)
            // Below the table, so its changing height doesn't move the rest.
            if let ply = Optional(controller.shownPly - 1), let m = review.moves[safe: ply] {
                moveCard(m, review: review)
            }
            aiControls(review)
            HStack {
                Spacer()
                Button("Analyse again") { controller.startReview() }
                    .buttonStyle(.link)
                    .font(.system(size: 11))
            }
        }
    }

    // MARK: Results parts

    /// Both players' accuracy; the reviewed side (yours) is highlighted.
    private func accuracyHeader(_ review: GameReview) -> some View {
        HStack(spacing: 10) {
            ForEach([Side.white, .black], id: \.self) { s in
                let selected = s == controller.reviewSide
                Group {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            PieceView(piece: Piece(.king, s), size: 20)
                            Text(playerName(s))
                                .font(.system(size: 13, weight: .medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            Text(review.accuracy(for: s).map { String(format: "%.1f", $0) } ?? "–")
                                .font(.system(size: 30, weight: .bold, design: .rounded))
                                .monospacedDigit()
                            Text("Accuracy")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(selected ? Theme.accent.opacity(0.07) : Color(nsColor: .controlBackgroundColor))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(selected ? Theme.accent.opacity(0.75) : Color.primary.opacity(0.08),
                                          lineWidth: selected ? 1.5 : 1)
                    )
                }
            }
        }
    }

    /// Every move class with White's and Black's counts. A count steps through those moves.
    private func classTable(_ review: GameReview) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("Move quality")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                PieceView(piece: Piece(.king, .white), size: 20).frame(width: 46)
                PieceView(piece: Piece(.king, .black), size: 20).frame(width: 46)
            }
            .padding(.bottom, 8)
            ForEach(shownClasses(review), id: \.self) { v in
                if v == .inaccuracy || (v == .mistake && !allClasses) { Divider().padding(.vertical, 6) }
                classRow(review, v)
            }
            Button {
                withAnimation(.easeOut(duration: 0.2)) { allClasses.toggle() }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(allClasses ? 180 : 0))
                    .frame(maxWidth: .infinity)
                    .frame(height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(allClasses ? "Show fewer" : "Show all classes")
            .padding(.top, 4)
        }
        .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 6)
        .background(Card())
    }

    /// Like chess.com: the classes that matter, Brilliant only when there is one; the rest on request.
    private func shownClasses(_ review: GameReview) -> [MoveVerdict] {
        if allClasses { return MoveVerdict.allCases }
        let brilliant = review.count(.brilliant, for: .white) + review.count(.brilliant, for: .black) > 0
        return (brilliant ? [.brilliant] : []) + [.great, .best, .excellent, .mistake, .miss, .blunder]
    }

    private func classRow(_ review: GameReview, _ v: MoveVerdict) -> some View {
        let empty = review.count(v, for: .white) + review.count(v, for: .black) == 0
        return HStack(spacing: 10) {
            VerdictBadge(verdict: v, size: 22)
            Text(v.title)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(empty ? .secondary : .primary)
            Spacer(minLength: 4)
            countCell(review, v, .white)
            countCell(review, v, .black)
        }
        .frame(height: 32)
    }

    private func countCell(_ review: GameReview, _ v: MoveVerdict, _ side: Side) -> some View {
        let n = review.count(v, for: side)
        let color = VerdictMark.color(v)
        return Button { jumpToNext(v, side: side, in: review) } label: {
            Text("\(n)")
                .font(.system(size: 14.5, weight: n > 0 ? .bold : .regular, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(n > 0 ? AnyShapeStyle(color) : AnyShapeStyle(.quaternary))
                .frame(width: 38, height: 26)
                .background(Capsule().fill(n > 0 ? color.opacity(0.13) : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(n == 0)
        .frame(width: 46)
        .help(n > 0 ? "Show \(side == .white ? "White" : "Black")'s \(v.title.lowercased()) moves" : "")
    }

    /// The move on the board, coach-style. Your moves: the class and the better move.
    /// The opponent's errors are your chance: how to punish them.
    private func moveCard(_ m: MoveReview, review: GameReview) -> some View {
        let mine = m.side == controller.reviewSide
        let color = VerdictMark.color(m.verdict)
        let opponentError = !mine && m.verdict.isError
        let notable = m.isNotable
        let showBest = mine && !m.flags.contains(.forced) && m.verdict != .best && m.verdict != .book && m.verdict != .brilliant && m.verdict != .great
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                if notable { VerdictBadge(verdict: m.verdict, size: 34) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(notable ? headline(m, mine: mine) : (mine ? "Your move" : "\(playerName(m.side))'s move"))
                        .font(.system(size: 15, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(notable && mine ? color : .primary)
                    (Figurines.text(moveLabel(m.ply, m.san), size: 12.5, enabled: figurines)
                     + Text(m.forcedReason.map { " · Forced: \($0)" } ?? "").font(.system(size: 12)))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                EvalPill(text: m.scoreAfter.text)
            }
            if showBest, let best = m.best, let first = best.sans.first, first != m.san {
                movePill("Best move", line(best.sans, from: m.ply, length: 1), tint: VerdictMark.color(.best))
            }
            if opponentError, let reply = m.reply, !reply.sans.isEmpty {
                movePill("Your chance", line(reply.sans, from: m.ply + 1, length: 1), tint: VerdictMark.color(.great))
            }
            aiNote(m, review: review)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(mine && notable ? color.opacity(0.10) : Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(mine && notable ? color.opacity(0.35) : Color.primary.opacity(0.08))
        )
        .animation(.easeOut(duration: 0.15), value: m.ply)
    }

    /// "Mistake" for your own move; "PlayerOne blundered" or "PlayerOne · Best move" for the opponent's.
    private func headline(_ m: MoveReview, mine: Bool) -> String {
        if mine {
            switch m.verdict {
            case .brilliant: return "Brilliant!"
            case .great: return "Great move"
            case .best: return "Best move"
            case .book: return "Book move"
            default: return m.verdict.title
            }
        }
        let who = controller.isLoadedGame && controller.game.tags[m.side == .white ? "White" : "Black"] == nil
            ? "Opponent" : playerName(m.side)
        switch m.verdict {
        case .inaccuracy: return "\(who) played an inaccuracy"
        case .mistake: return "\(who) made a mistake"
        case .miss: return "\(who) missed a chance"
        case .blunder: return "\(who) blundered"
        case .brilliant: return "\(who) found a brilliant move"
        case .great: return "\(who) found a great move"
        case .book: return "\(who) played a book move"
        default: return "\(who) played \(m.verdict == .best ? "the best move" : "a \(m.verdict.title.lowercased()) move")"
        }
    }

    /// A labelled move chip, e.g. "Best move  9...♔d8".
    private func movePill(_ label: String, _ moves: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            Figurines.text(moves, size: 13.5, bold: true, enabled: figurines)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(tint.opacity(0.14)))
                .overlay(Capsule().strokeBorder(tint.opacity(0.35)))
        }
    }

    private func playerName(_ s: Side) -> String {
        if let tag = controller.game.tags[s == .white ? "White" : "Black"], !tag.isEmpty, tag != "?" { return tag }
        guard !controller.isLoadedGame else { return s == .white ? "White" : "Black" }
        return s == controller.humanSide ? "You" : controller.engineName
    }

    /// Shows the next move of class `v` by `side` after the one on the board (wrapping round).
    private func jumpToNext(_ v: MoveVerdict, side: Side, in review: GameReview) {
        let plies = review.moves.filter { $0.side == side && $0.verdict == v && !$0.flags.contains(.forced) }.map(\.ply)
        guard let first = plies.first else { return }
        let current = controller.shownPly - 1
        controller.goTo(ply: (plies.first { $0 > current } ?? first) + 1)
    }

    // MARK: Move by move

    /// The AI's comment on this move, under the facts. While the move-by-move review is being
    /// written, the board follows it, so the comment streams in here.
    @ViewBuilder
    private func aiNote(_ m: MoveReview, review: GameReview) -> some View {
        let w = writer.walkthrough
        let note = w?.note(m.ply)
        let writingThis = writer.writingPly == m.ply
        let chapter = ReviewPrompts.chapters(review: review, game: controller.game, level: controller.reviewLevel)
            .first { $0.plies.lowerBound == m.ply }
        let overview = chapter.flatMap { w?.overview($0.index) }
        if note != nil || overview != nil || writingThis {
            VStack(alignment: .leading, spacing: 8) {
                Divider()
                if let overview {
                    Text(overview)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let note, !note.isEmpty {
                    Label {
                        Text(note)
                            .font(.system(size: 13.5))
                            .lineSpacing(3)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "sparkles").foregroundStyle(Theme.accent)
                    }
                    let unknown = writingThis ? [] : ReviewPrompts.unknownMoves(in: note, allowed: knownMoves(review))
                    if !unknown.isEmpty {
                        Label("Unverified: \(unknown.joined(separator: ", "))", systemImage: "exclamationmark.triangle")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.orange)
                            .help("Not in Stockfish's analysis")
                    }
                } else if writingThis {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Writing…").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                if let b = w?.board(m.ply), let line = b.line(for: m, game: controller.game, plies: ReviewPrompts.walkLinePlies(controller.reviewLevel)) {
                    LineViewer(controller: controller, line: line, board: b, title: boardTitle(b, m), ply: m.ply)
                        .id("\(m.ply)-\(b.show.rawValue)")
                        .padding(.top, 2)
                        .transition(.opacity)
                }
            }
        }
    }

    private func boardTitle(_ b: MoveBoard, _ m: MoveReview) -> String {
        let played = moveLabel(m.ply, m.san)
        switch b.show {
        case .better: return "Better: " + line(m.best?.sans ?? [], from: m.ply, length: 1)
        case .reply: return m.verdict.isError ? "What \(played) allows" : "After \(played)"
        case .position: return "After \(played)"
        }
    }

    /// "C50 · Italian Game: Giuoco Pianissimo", from the opening list, else from the AI.
    @ViewBuilder
    private var openingRow: some View {
        let known = OpeningNames.classify(controller.game)?.opening
        if let text = known.map({ "\($0.eco) · \($0.name)" }) ?? writer.walkthrough?.opening {
            Label {
                Text(text).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "book.closed").foregroundStyle(VerdictMark.color(.book))
            }
            .font(.system(size: 12.5, weight: .medium))
            .padding(.horizontal, 4)
        }
    }

    /// Explain with AI, its progress, and Copy / Save / Rewrite when it's done.
    @ViewBuilder
    private func aiControls(_ review: GameReview) -> some View {
        let w = writer.walkthrough
        switch writer.state {
        case .writingChapter(let i, let n, _):
            HStack(spacing: 8) {
                ProgressView(value: Double(i), total: Double(max(n, 1)))
                    .tint(Theme.accent)
                Text("Explaining · part \(i + 1) of \(n)")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .fixedSize()
                if !controller.isFollowingWriter, writer.writingPly != nil {
                    Button { controller.followWriter() } label: { Label("Follow", systemImage: "scope") }
                        .buttonStyle(PillButtonStyle(compact: true))
                        .help("Go to the move being written, and follow along")
                }
                Button("Stop") { writer.stop() }
                    .buttonStyle(PillButtonStyle(compact: true))
            }
        case .writing:
            ProgressView().controlSize(.small)
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button("Try again") { walk(review, fresh: false) }
                        .buttonStyle(PillButtonStyle(compact: true))
                    SettingsLink { Text("Open Settings") }
                        .buttonStyle(.link)
                        .font(.system(size: 11.5))
                }
            }
        case .idle:
            if w?.complete == true {
                HStack(spacing: 8) {
                    Button { copyMarkdown(review) } label: { Label("Copy", systemImage: "doc.on.doc") }
                        .buttonStyle(PillButtonStyle(compact: true))
                    Button { saveMarkdown(review) } label: { Label("Save…", systemImage: "square.and.arrow.down") }
                        .buttonStyle(PillButtonStyle(compact: true))
                    Spacer()
                    Button("Rewrite") { walk(review, fresh: true) }
                        .buttonStyle(.link)
                        .font(.system(size: 11))
                }
            } else {
                VStack(spacing: 6) {
                    Button { walk(review, fresh: false) } label: {
                        Label(w == nil ? "Explain with AI" : "Continue explaining", systemImage: "sparkles")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PillButtonStyle(prominent: true))
                    Text(walkEstimate(ReviewPrompts.chapters(review: review, game: controller.game, level: controller.reviewLevel),
                                      review: review, level: controller.reviewLevel))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Moves the AI may mention: the game's, plus Stockfish's better moves and replies.
    private func knownMoves(_ review: GameReview) -> Set<String> {
        Set(controller.game.sans + review.moves.flatMap { ($0.best?.sans ?? []) + ($0.reply?.sans ?? []) })
    }

    /// Rough time for the whole move-by-move review with a local model (~17 tokens/s, ~60% of the limit).
    private func walkEstimate(_ chapters: [ReviewPrompts.Chapter], review: GameReview, level: ReviewLevel) -> String {
        let errors = review.moves.filter { ReviewPrompts.needsDepth($0, side: controller.reviewSide) }.count
        let tokens = chapters.reduce(0) { $0 + ReviewPrompts.chapterMaxTokens($1, review: review, level: level) }
            + errors * ReviewPrompts.errorMaxTokens(level)
            + review.moves.filter(ReviewPrompts.isTurningPoint).count * 110
        let minutes = Int((Double(tokens) * 0.6 / 17 / 60).rounded(.up))
        return "About \(minutes) min"
    }

    private func walk(_ review: GameReview, fresh: Bool) {
        writer.walk(review: review, game: controller.game, side: controller.reviewSide,
                    level: controller.reviewLevel, fresh: fresh)
    }


    private func markdown(_ review: GameReview) -> String {
        ReviewWriter.markdown(review: review, game: controller.game, side: controller.reviewSide,
                              level: controller.reviewLevel, explanation: nil,
                              walkthrough: writer.walkthrough)
    }

    private func copyMarkdown(_ review: GameReview) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown(review), forType: .string)
    }

    private func saveMarkdown(_ review: GameReview) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.init(filenameExtension: "md")!]
        let white = controller.game.tags["White"] ?? "White", black = controller.game.tags["Black"] ?? "Black"
        panel.nameFieldStringValue = "Review \(white) - \(black).md"
        if panel.runModal() == .OK, let url = panel.url {
            try? markdown(review).write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// "14...Nxe5" or "15.Qa4+" for the move played from `game.positions[ply]`.
    private func moveLabel(_ ply: Int, _ san: String) -> String {
        let pos = controller.game.positions[ply]
        return pos.sideToMove == .white ? "\(pos.fullmoveNumber).\(san)" : "\(pos.fullmoveNumber)...\(san)"
    }

    /// A SAN line numbered from the position at `ply`, e.g. "14...Bd6 15.O-O O-O".
    private func line(_ sans: [String], from ply: Int, length: Int) -> String {
        guard ply < controller.game.positions.count else { return sans.prefix(length).joined(separator: " ") }
        let start = controller.game.positions[ply]
        var number = start.fullmoveNumber
        var white = start.sideToMove == .white
        var parts: [String] = []
        for (i, san) in sans.prefix(length).enumerated() {
            if white { parts.append("\(number).\(san)") }
            else if i == 0 { parts.append("\(number)...\(san)") }
            else { parts.append(san) }
            if !white { number += 1 }
            white.toggle()
        }
        return parts.joined(separator: " ")
    }
}

/// The annotation symbol ("!!", "?!", "??"…) in its class colour, for move lists.
struct VerdictMark: View {
    let verdict: MoveVerdict

    var body: some View {
        Text(verdict.symbol).foregroundStyle(Self.color(verdict))
    }

    /// Class colours, close to the ones players know from chess.com.
    static func color(_ v: MoveVerdict) -> Color {
        switch v {
        case .brilliant: return Color(hex: 0x1BACA6)
        case .great: return Color(hex: 0x5B8BB0)
        case .best: return Color(hex: 0x81B64C)
        case .excellent: return Color(hex: 0x96BC4B)
        case .good: return Color(hex: 0x95AF8A)
        case .book: return Color(hex: 0xA88865)
        case .inaccuracy: return Color(hex: 0xE6B422)
        case .mistake: return Color(hex: 0xF08A3C)
        case .miss: return Color(hex: 0xEE6B5B)
        case .blunder: return Color(hex: 0xD63A2F)
        }
    }
}

extension MoveVerdict {
    /// Worth a label on its own: Brilliant, Great, Best and the errors. Excellent, Good and Book
    /// moves are counted but not labelled one by one, so the labels keep their meaning.
    var isNotable: Bool { ![.excellent, .good, .book].contains(self) }   // (moves: MoveReview.isNotable)
}

/// A round badge for a move class: colour plus symbol or icon.
struct VerdictBadge: View {
    let verdict: MoveVerdict
    var size: CGFloat = 18

    var body: some View {
        Circle()
            .fill(VerdictMark.color(verdict))
            .frame(width: size, height: size)
            .overlay { glyph.foregroundStyle(.white) }
    }

    @ViewBuilder private var glyph: some View {
        switch verdict {
        case .best: Image(systemName: "star.fill").font(.system(size: size * 0.5, weight: .bold))
        case .excellent: Image(systemName: "hand.thumbsup.fill").font(.system(size: size * 0.48, weight: .bold))
        case .good: Image(systemName: "checkmark").font(.system(size: size * 0.48, weight: .heavy))
        case .book: Image(systemName: "book.fill").font(.system(size: size * 0.46, weight: .bold))
        case .miss: Image(systemName: "xmark").font(.system(size: size * 0.46, weight: .heavy))
        default:
            Text(verdict.symbol)
                .font(.system(size: size * (verdict.symbol.count > 1 ? 0.46 : 0.58), weight: .heavy, design: .rounded))
                .tracking(-0.5)
        }
    }
}

/// The rounded panel behind review sections.
private struct Card: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }
}

/// A small grey capsule with an evaluation, e.g. "+5.46" or "+1.38 → +2.96".
private struct EvalPill: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Capsule().fill(Color.primary.opacity(0.07)))
    }
}
