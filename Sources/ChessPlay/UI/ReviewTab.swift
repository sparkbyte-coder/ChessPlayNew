import SwiftUI
import AppKit
import ChessCore

/// The Review tab: Stockfish's verdict on the game, accuracy, and the key moments for the
/// chosen side and level. (Phase 2 adds the AI's explanation under each moment.)
struct ReviewTab: View {
    @ObservedObject var controller: GameController
    @ObservedObject var reviewer: GameReviewer
    @ObservedObject var writer: ReviewWriter
    @AppStorage(Figurines.defaultsKey) private var figurines = true
    /// Which part of the review to show.
    enum Page: String { case moments = "Key moments", moves = "Move by move" }
    @AppStorage("reviewPage") private var page: Page = .moments

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                controls
                switch controller.reviewState {
                case .running: progress
                case .failed(let message): failed(message)
                case .idle:
                    if let review = controller.currentReview { results(review) } else { intro }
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

    // MARK: Controls

    private var controls: some View {
        HStack(spacing: 8) {
            Picker("Side", selection: $controller.reviewSide) {
                Text("White").tag(Side.white)
                Text("Black").tag(Side.black)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Whose moves to review")
            Picker("Level", selection: $controller.reviewLevel) {
                ForEach(ReviewLevel.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            .help("Your strength: decides how many moments are explained")
            Spacer(minLength: 0)
        }
        .controlSize(.small)
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Stockfish checks every move of the game and marks the mistakes. Then you see the key moments for your level.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                controller.startReview()
            } label: {
                Label("Review game", systemImage: "sparkle.magnifyingglass")
            }
            .buttonStyle(PillButtonStyle(prominent: true, compact: true))
            .disabled(!controller.canReview)
            if !controller.canReview {
                Text(controller.game.moves.isEmpty ? "No moves to review yet." : "Available when the game is over.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 8) {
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
    }

    private var progressText: String {
        var s = "Position \(min(reviewer.done + 1, max(1, reviewer.total))) of \(reviewer.total)"
        if reviewer.currentDepth > 0 { s += " · depth \(reviewer.currentDepth)" }
        if let left = reviewer.secondsLeft {
            s += left < 60 ? " · under a minute left" : " · about \(Int((left / 60).rounded())) min left"
        }
        return s
    }

    private func failed(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(Theme.accent)
                .fixedSize(horizontal: false, vertical: true)
            Button("Try again") { controller.startReview() }
                .buttonStyle(PillButtonStyle(compact: true))
        }
    }

    // MARK: Results

    private func results(_ review: GameReview) -> some View {
        let side = controller.reviewSide
        let level = controller.reviewLevel
        let moments = review.keyMoments(for: side, level: level)
        return VStack(alignment: .leading, spacing: 14) {
            accuracyRow(review)
            Text(summaryLine(review, side: side))
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Picker("Show", selection: $page) {
                Text(Page.moments.rawValue).tag(Page.moments)
                Text(Page.moves.rawValue).tag(Page.moves)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)

            if page == .moves {
                walkSection(review, side: side, level: level)
            } else {
                momentsPage(review, side: side, level: level, moments: moments)
            }

            HStack {
                Text(review.depth > 0 ? "\(review.engine) · depth \(review.depth), up to 4 s per position" : "\(review.engine) · quick check")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("Re-run") { controller.startReview() }
                    .buttonStyle(.link)
                    .font(.system(size: 11))
            }
        }
    }

    @ViewBuilder
    private func momentsPage(_ review: GameReview, side: Side, level: ReviewLevel, moments: [MoveReview]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            aiSection(review, side: side, level: level, moments: moments)

            if moments.isEmpty {
                Label("No \(level.minimumVerdict == .mistake ? "mistakes" : "inaccuracies") by \(side == .white ? "White" : "Black"). Nicely played.",
                      systemImage: "checkmark.seal")
                    .font(.system(size: 12.5))
            } else {
                Text("Key moments")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                ForEach(moments, id: \.ply) { momentCard($0, level: level) }
            }
        }
    }

    // MARK: Move by move

    @ViewBuilder
    private func walkSection(_ review: GameReview, side: Side, level: ReviewLevel) -> some View {
        let chapters = ReviewPrompts.chapters(review: review, game: controller.game, level: level)
        let w = writer.walkthrough
        VStack(alignment: .leading, spacing: 14) {
            switch writer.state {
            case .writingChapter(let i, let n, let thinking):
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("\(modelName) is \(thinking ? "thinking about" : "writing") part \(i + 1) of \(n)…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Stop") { writer.stop() }
                        .buttonStyle(PillButtonStyle(compact: true))
                }
            case .writing:
                Text("Writing the key moments first…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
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
                    VStack(alignment: .leading, spacing: 4) {
                        Button { walk(review, fresh: false) } label: {
                            Label(w == nil ? "Write move-by-move review" : "Finish the review", systemImage: "text.book.closed")
                        }
                        .buttonStyle(PillButtonStyle(prominent: true, compact: true))
                        Text("\(modelName) goes through every move at \(level.title) level, in \(chapters.count) parts. \(walkEstimate(chapters, level: level)) It runs on this Mac.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            ForEach(chapters, id: \.index) { ch in
                let writingThis: Bool = { if case .writingChapter(ch.index, _, _) = writer.state { true } else { false } }()
                if writingThis || w?.overview(ch.index) != nil || ch.plies.contains(where: { w?.note($0) != nil }) {
                    chapterView(ch, review: review, side: side, walkthrough: w, known: knownMoves(review))
                }
            }
        }
    }

    /// Moves the AI may mention: the game's, plus Stockfish's better moves and replies.
    private func knownMoves(_ review: GameReview) -> Set<String> {
        Set(controller.game.sans + review.moves.flatMap { ($0.best?.sans.prefix(1) ?? []) + ($0.reply?.sans.prefix(1) ?? []) })
    }

    private func chapterView(_ ch: ReviewPrompts.Chapter, review: GameReview, side: Side, walkthrough w: AIWalkthrough?,
                             known: Set<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ch.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            if let o = w?.overview(ch.index) {
                Text(o)
                    .font(.system(size: 12.5, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(ch.plies), id: \.self) { ply in
                if let note = w?.note(ply) { moveRow(ply, note: note, review: review, side: side, known: known) }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.03)))
    }

    private func moveRow(_ ply: Int, note: String, review: GameReview, side: Side, known: Set<String>) -> some View {
        let m = review.moves[safe: ply]
        let mine = m?.side == side
        let shown = controller.shownPly == ply + 1
        let label = ReviewPrompts.label(ply, controller.game)
        let unknown = ReviewPrompts.unknownMoves(in: note, allowed: known)
        return VStack(alignment: .leading, spacing: 2) {
            (Figurines.text(label, size: 12.5, bold: true, enabled: figurines)
                .foregroundColor(mine ? .primary : .secondary)
             + Text(m?.verdict.symbol ?? "").bold().foregroundColor(m.map { VerdictMark.color($0.verdict) } ?? .secondary)
             + Text("  " + note))
                .font(.system(size: 12.5))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            if !unknown.isEmpty {
                Text("⚠ Not from the game or Stockfish: \(unknown.joined(separator: ", "))")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 3).padding(.horizontal, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 5).fill(shown ? Color.accentColor.opacity(0.10) : .clear))
        .contentShape(Rectangle())
        .onTapGesture { controller.goTo(ply: ply + 1) }   // the position after the move
        .help("Show the position after this move")
    }

    /// Rough time for the whole move-by-move review with a local model (~17 tokens/s, ~60% of the limit).
    private func walkEstimate(_ chapters: [ReviewPrompts.Chapter], level: ReviewLevel) -> String {
        let tokens = chapters.reduce(0) { $0 + ReviewPrompts.chapterMaxTokens(level, plies: $1.plies.count) }
        let minutes = Int((Double(tokens) * 0.6 / 17 / 60).rounded(.up))
        return "About \(minutes) min."
    }

    private func walk(_ review: GameReview, fresh: Bool) {
        writer.walk(review: review, game: controller.game, side: controller.reviewSide,
                    level: controller.reviewLevel, fresh: fresh)
    }

    private func accuracyRow(_ review: GameReview) -> some View {
        HStack(spacing: 10) {
            ForEach([Side.white, .black], id: \.self) { s in
                VStack(alignment: .leading, spacing: 2) {
                    Text(s == .white ? "White" : "Black")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text(review.accuracy(for: s).map { String(format: "%.0f%%", $0) } ?? "–")
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    HStack(spacing: 6) {
                        ForEach([MoveVerdict.blunder, .mistake, .inaccuracy], id: \.self) { v in
                            HStack(spacing: 1) {
                                Text("\(review.count(v, for: s))").monospacedDigit()
                                VerdictMark(verdict: v)
                            }
                        }
                    }
                    .font(.system(size: 11))
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(s == controller.reviewSide ? 0.06 : 0.025)))
            }
        }
    }

    /// One app-written line, e.g. "Black: 1 blunder, 2 mistakes. Accuracy 71%."
    private func summaryLine(_ review: GameReview, side: Side) -> String {
        let name = side == .white ? "White" : "Black"
        let parts = [(MoveVerdict.blunder, "blunder"), (.mistake, "mistake"), (.inaccuracy, "inaccuracy")]
            .compactMap { v, word -> String? in
                let n = review.count(v, for: side)
                guard n > 0 else { return nil }
                return "\(n) \(n == 1 ? word : (word == "inaccuracy" ? "inaccuracies" : word + "s"))"
            }
        let acc = review.accuracy(for: side).map { String(format: "Accuracy %.0f%%.", $0) } ?? ""
        return parts.isEmpty ? "\(name) made no errors. \(acc)" : "\(name): " + parts.joined(separator: ", ") + ". " + acc
    }

    private func momentCard(_ m: MoveReview, level: ReviewLevel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Figurines.text(moveLabel(m.ply, m.san), size: 14, bold: true, enabled: figurines)
                VerdictMark(verdict: m.verdict).font(.system(size: 14, weight: .bold))
                Text(m.verdict.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(VerdictMark.color(m.verdict))
                if m.flags.contains(.missedMate) {
                    Text("missed mate")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
                Spacer(minLength: 0)
                if level != .beginner {
                    Text("\(m.scoreBefore.text) → \(m.scoreAfter.text)")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            if let best = m.best, !best.sans.isEmpty {
                factRow("Better", line(best.sans, from: m.ply, length: level == .beginner ? 1 : 4))
            }
            if let reply = m.reply, !reply.sans.isEmpty {
                factRow("Allows", line(reply.sans, from: m.ply + 1, length: level == .beginner ? 1 : 3))
            }
            if level == .beginner {
                Text("Winning chance \(Int(m.winBefore.rounded()))% → \(Int(m.winAfter.rounded()))%")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            momentNote(m, level: level)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(VerdictMark.color(m.verdict).opacity(0.06)))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2).fill(VerdictMark.color(m.verdict)).frame(width: 3).padding(.vertical, 6)
        }
        .contentShape(Rectangle())
        .onTapGesture { controller.goTo(ply: m.ply) }   // the position before the move
        .help("Show the position before this move")
    }

    // MARK: AI

    private var modelName: String {
        let m = AISettings.model
        return m.isEmpty ? "the local AI" : String(m.split(separator: "/").last ?? Substring(m))
    }

    @ViewBuilder
    private func aiSection(_ review: GameReview, side: Side, level: ReviewLevel, moments: [MoveReview]) -> some View {
        let e = writer.explanation
        VStack(alignment: .leading, spacing: 10) {
            if let summary = e?.summary, !summary.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Coach's summary", systemImage: "sparkles")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                    let parsed = ReviewPrompts.parseSummary(summary)
                    Text(parsed.summary)
                        .font(.system(size: 12.5))
                        .lineSpacing(2)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if !parsed.practise.isEmpty {
                        Text("What to practise")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.top, 2)
                        ForEach(Array(parsed.practise.enumerated()), id: \.offset) { _, p in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("•").foregroundStyle(.secondary)
                                Text(p).fixedSize(horizontal: false, vertical: true)
                            }
                            .font(.system(size: 12.5))
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.06)))
            }

            switch writer.state {
            case .writing(let ply, let thinking):
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(writingText(ply: ply, thinking: thinking, moments: moments))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Stop") { writer.stop() }
                        .buttonStyle(PillButtonStyle(compact: true))
                }
            case .writingChapter:
                Text("Writing the move-by-move review first…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            case .failed(let message):
                VStack(alignment: .leading, spacing: 6) {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.accent)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button("Try again") { explain(review, fresh: false) }
                            .buttonStyle(PillButtonStyle(compact: true))
                        SettingsLink { Text("Open Settings") }
                            .buttonStyle(.link)
                            .font(.system(size: 11.5))
                    }
                }
            case .idle:
                if e?.complete == true {
                    HStack(spacing: 8) {
                        Button { copyMarkdown(review) } label: { Label("Copy", systemImage: "doc.on.doc") }
                            .buttonStyle(PillButtonStyle(compact: true))
                        Button { saveMarkdown(review) } label: { Label("Save…", systemImage: "square.and.arrow.down") }
                            .buttonStyle(PillButtonStyle(compact: true))
                        Spacer()
                        Button("Rewrite") { explain(review, fresh: true) }
                            .buttonStyle(.link)
                            .font(.system(size: 11))
                            .help("Ask \(modelName) to write the explanations again")
                    }
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Button { explain(review, fresh: false) } label: {
                            Label(e == nil ? "Explain with AI" : "Finish explaining", systemImage: "sparkles")
                        }
                        .buttonStyle(PillButtonStyle(prominent: true, compact: true))
                        Text("\(modelName) explains \(moments.isEmpty ? "the game" : "each key moment") at \(level.title) level. It runs on this Mac.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func writingText(ply: Int?, thinking: Bool, moments: [MoveReview]) -> String {
        let what: String
        if let ply, let i = moments.firstIndex(where: { $0.ply == ply }) {
            what = "moment \(i + 1) of \(moments.count)"
        } else {
            what = "the summary"
        }
        return "\(modelName) is \(thinking ? "thinking about" : "writing") \(what)…"
    }

    private func explain(_ review: GameReview, fresh: Bool) {
        writer.explain(review: review, game: controller.game, side: controller.reviewSide,
                       level: controller.reviewLevel, fresh: fresh)
    }

    @ViewBuilder
    private func momentNote(_ m: MoveReview, level: ReviewLevel) -> some View {
        let note = writer.explanation?.note(m.ply)
        let writingThis: Bool = { if case .writing(m.ply, _) = writer.state { true } else { false } }()
        if let note, !note.isEmpty {
            let parts = ReviewPrompts.parseNote(note)
            Divider().padding(.vertical, 2)
            VStack(alignment: .leading, spacing: 5) {
                if !parts.why.isEmpty { Text(parts.why) }
                if !parts.better.isEmpty {
                    (Text("Better: ").fontWeight(.semibold) + Text(parts.better))
                }
                if !parts.tip.isEmpty {
                    Label { Text("Next time: ").fontWeight(.semibold) + Text(parts.tip) } icon: {
                        Image(systemName: "lightbulb").foregroundStyle(.orange)
                    }
                }
            }
            .font(.system(size: 12.5))
            .lineSpacing(2)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            if !writingThis {
                let card = ReviewPrompts.card(for: m, game: controller.game, level: level)
                let unknown = ReviewPrompts.unknownMoves(in: note, allowed: card.moves)
                if !unknown.isEmpty {
                    Label("Not from Stockfish: \(unknown.joined(separator: ", ")). Check these moves.", systemImage: "exclamationmark.triangle")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.orange)
                        .help("The AI mentioned moves that aren't in Stockfish's facts; they may be wrong.")
                }
            }
        } else if writingThis {
            Divider().padding(.vertical, 2)
            Text("…").font(.system(size: 12.5)).foregroundStyle(.secondary)
        }
    }

    private func markdown(_ review: GameReview) -> String {
        ReviewWriter.markdown(review: review, game: controller.game, side: controller.reviewSide,
                              level: controller.reviewLevel, explanation: writer.explanation,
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

    private func factRow(_ label: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .leading)
            Figurines.text(text, size: 12.5, enabled: figurines)
                .fixedSize(horizontal: false, vertical: true)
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

/// "?!", "?" or "??" in its colour.
struct VerdictMark: View {
    let verdict: MoveVerdict

    var body: some View {
        Text(verdict.symbol).foregroundStyle(Self.color(verdict))
    }

    static func color(_ v: MoveVerdict) -> Color {
        switch v {
        case .inaccuracy: return Color(hex: 0xD4A017)
        case .mistake: return Color(hex: 0xE0701C)
        case .blunder: return Color(hex: 0xD0312D)
        default: return .secondary
        }
    }
}
