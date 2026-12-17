import SwiftUI
import ChessCore

/// The Home screen: fills the window and holds every choice for a new game.
/// Left column: the game (start position, side). Right column: Stockfish (strength, time, options).
struct HomeView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var controller: GameController

    private let times: [(value: String, unit: String, ms: Int?)] = [
        ("1", "sec", 1000), ("2", "sec", 2000), ("5", "sec", 5000),
        ("10", "sec", 10000), ("30", "sec", 30000), ("∞", "no limit", nil),
    ]

    var body: some View {
        let prepared = controller.preparedStart()
        let custom = controller.settings.startFrom == .custom
        // A pasted game that has ended is opened for review: you pick whose side you were.
        let finished: Game? = {
            guard custom, case .success(let g) = prepared, g.result.isOver, !g.moves.isEmpty else { return nil }
            return g
        }()
        let toMove: Side? = {
            guard custom, finished == nil, case .success(let g) = prepared else { return nil }
            return g.current.sideToMove
        }()
        let ready: Bool = { if case .success = prepared { return true }; return false }()

        VStack(spacing: 0) {
            GeometryReader { window in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 30) {
                        SetupHeader(title: "New Game")

                        HStack(alignment: .top, spacing: 40) {
                            VStack(alignment: .leading, spacing: 26) {
                                startFromSection(prepared, custom: custom)
                                playAsSection(custom: custom, toMove: toMove, finished: finished)
                            }
                            .frame(maxWidth: .infinity, alignment: .topLeading)

                            VStack(alignment: .leading, spacing: 26) {
                                strengthSection
                                timeSection
                                optionsSection
                            }
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    }
                    .padding(.horizontal, 44).padding(.top, 36).padding(.bottom, 28)
                    .frame(maxWidth: 1000)
                    // Centred in a big window; scrolls only if the window is too small.
                    .frame(maxWidth: .infinity, minHeight: window.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            // Always visible, however small the window.
            actionBar(ready: ready)
        }
        .background(Theme.canvas)
        .animation(.easeOut(duration: 0.18), value: controller.settings.startFrom)
        // A loaded position already says whose turn it is: default to playing that side.
        .onChange(of: toMove, initial: true) { _, side in
            if let side { controller.settings.colour = side == .white ? .white : .black }
        }
        // A finished game with one of your names in it: review from your side.
        .onChange(of: finished.map { "\($0.tags["White"] ?? "")|\($0.tags["Black"] ?? "")" }, initial: true) { _, _ in
            guard let g = finished else { return }
            if let side = controller.mySide(in: g) {
                controller.settings.colour = side == .white ? .white : .black
            } else if controller.settings.colour != .black {
                controller.settings.colour = .white
            }
        }
    }

    // MARK: Game

    private func startFromSection(_ prepared: Result<Game, Error>, custom: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: "Start from")
            HStack(spacing: 10) {
                startTile(.standard, icon: "checkerboard.rectangle", title: "Standard")
                startTile(.custom, icon: "doc.text", title: "From Position")
                startTile(.endgame, icon: "flag.checkered", title: "Endgames")
            }
            if controller.settings.startFrom == .endgame { endgamePicker }
            if custom {
                pasteBox
                HStack {
                    status(prepared)
                    Spacer()
                    Button {
                        controller.settings.startText = NSPasteboard.general.string(forType: .string) ?? ""
                    } label: {
                        Label("Paste", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(PillButtonStyle(compact: true))
                }
            }
        }
    }

    private func playAsSection(custom: Bool, toMove: Side?, finished: Game?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: finished != nil ? "Review as" : custom ? "You play" : "Play as")
            HStack(spacing: 10) {
                ColourTile(controller: controller, side: .white, toMove: toMove == .white,
                           name: finished.flatMap { playerName($0, .white) })
                ColourTile(controller: controller, side: .black, toMove: toMove == .black,
                           name: finished.flatMap { playerName($0, .black) })
                if !custom {
                    ColourTile(controller: controller, choice: .random) {
                        ZStack {
                            PieceView(piece: Piece(.king, .white), size: 34, icon: true).offset(x: -9)
                            PieceView(piece: Piece(.king, .black), size: 34, icon: true).offset(x: 9)
                        }
                        .frame(height: 40)
                    }
                }
            }
            .disabled(custom && toMove == nil && finished == nil)
            .opacity(custom && toMove == nil && finished == nil ? 0.5 : 1)
        }
    }

    /// The basic endgames, two per row, with the chosen one's hint underneath.
    private var endgamePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(Endgame.allCases) { e in
                    ChoiceTile(selected: controller.settings.endgame == e, height: 50,
                               action: { controller.settings.endgame = e }) {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 5) {
                                    Text(e.title).font(.system(size: 13, weight: .semibold))
                                    if e.isHard {
                                        Text("hard")
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundStyle(Theme.accent)
                                            .padding(.horizontal, 5).padding(.vertical, 1)
                                            .background(Capsule().fill(Theme.accent.opacity(0.1)))
                                    }
                                }
                                Text(e.material).font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                    }
                }
            }
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private func startTile(_ option: StartFrom, icon: String, title: String) -> some View {
        let selected = controller.settings.startFrom == option
        return ChoiceTile(selected: selected, height: 72, action: {
            controller.settings.startFrom = option
            if controller.settings.colour == .sideToMove { controller.settings.colour = .white }
        }) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(selected ? Theme.accent : .secondary)
                    .frame(height: 24)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.horizontal, 8)
        }
    }

    private var pasteBox: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $controller.settings.startText)
                .font(.system(size: 12, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(8)
            if controller.settings.startText.isEmpty {
                Text("Paste FEN or PGN")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 13).padding(.vertical, 8)
                    .allowsHitTesting(false)
            }
        }
        .frame(height: 96)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    @ViewBuilder
    private func status(_ prepared: Result<Game, Error>) -> some View {
        switch prepared {
        case .success(let g) where g.result.isOver && !g.moves.isEmpty:
            StatusPill(text: "Game loaded · \(g.result.description)", icon: "checkmark.circle.fill", color: Color(hex: 0x2E9D5B))
        case .success(let g):
            let side = g.current.sideToMove == .white ? "White" : "Black"
            let what: String = {
                guard let san = g.sans.last, g.positions.count >= 2 else { return "Position loaded" }
                let before = g.positions[g.positions.count - 2]
                let label = "\(before.fullmoveNumber)\(before.sideToMove == .white ? "." : "...") \(san)"
                return "Game loaded after \(label)"
            }()
            StatusPill(text: "\(what) · \(side) to move", icon: "checkmark.circle.fill", color: Color(hex: 0x2E9D5B))
        case .failure(let e):
            if controller.settings.startText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                EmptyView()
            } else {
                StatusPill(text: e.localizedDescription, icon: "exclamationmark.triangle.fill", color: Theme.accent)
            }
        }
    }

    /// "PlayerOne · 908" from the PGN's White/Black and Elo tags.
    private func playerName(_ g: Game, _ side: Side) -> String? {
        let key = side == .white ? "White" : "Black"
        guard let name = g.tags[key], !name.isEmpty, name != "?" else { return nil }
        if let elo = g.tags[key + "Elo"], !elo.isEmpty, elo != "?" { return "\(name) · \(elo)" }
        return name
    }

    // MARK: Stockfish

    private var strengthSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            let level = controller.settings.skillLevel
            SectionLabel(title: "Strength")
            HStack(spacing: 14) {
                Slider(value: Binding(get: { Double(controller.settings.skillLevel) },
                                      set: { controller.settings.skillLevel = Int($0.rounded()) }),
                       in: 0...20, step: 1) {
                    EmptyView()
                }
                .tint(Theme.accent)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("Level \(level)")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text(SkillLevel.description(level))
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(level >= 20 ? Theme.accent : .secondary)
                }
                .frame(width: 92, alignment: .trailing)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
        }
    }

    private var timeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: "Time per move")
            HStack(spacing: 8) {
                ForEach(times, id: \.value) { t in
                    ChoiceTile(selected: controller.settings.thinkTimeMs == t.ms, height: 62,
                               action: { controller.settings.thinkTimeMs = t.ms }) {
                        VStack(spacing: 1) {
                            Text(t.value)
                                .font(.system(size: 21, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                            Text(t.unit)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
    }

    private var optionsSection: some View {
        let bookAvailable = OpeningBook.shared != nil
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: "Options")
            VStack(spacing: 6) {
                // The book only matters from the normal starting position.
                if controller.settings.startFrom == .standard {
                    optionRow(icon: "book.closed", title: "Opening book",
                              isOn: $controller.settings.useBook, enabled: bookAvailable)
                }
                optionRow(icon: "arrow.uturn.backward", title: "Allow take-backs",
                          isOn: $controller.settings.takeBackAllowed)
            }
        }
    }

    private func optionRow(icon: String, title: String,
                           isOn: Binding<Bool>, enabled: Bool = true) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 26)
            Text(title).font(.system(size: 13, weight: .medium))
            Spacer()
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .tint(Theme.accent)
                .labelsHidden()
                .disabled(!enabled)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
    }

    // MARK: Actions

    private func actionBar(ready: Bool) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                Spacer()
                if controller.hasGame {
                    Button {
                        controller.resumeGame()
                    } label: {
                        Label("Resume Game", systemImage: "arrow.uturn.forward")
                    }
                    .buttonStyle(PillButtonStyle())
                    .keyboardShortcut(.cancelAction)
                    .help("Back to the game in progress (Esc)")
                }
                Button {
                    controller.startNewGame()
                } label: {
                    if controller.settings.startFrom == .custom {
                        Label("Go to Board", systemImage: "arrow.right")
                    } else {
                        Label("Start Game", systemImage: "play.fill")
                    }
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
                .disabled(!ready)
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
        }
        .background {
            if colorScheme == .dark { Theme.darkBar } else { Rectangle().fill(.bar) }
        }
    }
}
