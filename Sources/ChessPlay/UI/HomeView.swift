import SwiftUI
import ChessCore

/// The Home screen: fills the window and holds every choice for a new game.
/// Left column: the game (start position, side). Right column: Stockfish (strength, time, options).
struct HomeView: View {
    @ObservedObject var controller: GameController

    private let times: [(value: String, unit: String, ms: Int?)] = [
        ("1", "sec", 1000), ("2", "sec", 2000), ("5", "sec", 5000),
        ("10", "sec", 10000), ("30", "sec", 30000), ("∞", "no limit", nil),
    ]

    var body: some View {
        let prepared = controller.preparedStart()
        let custom = controller.settings.startFrom == .custom
        let toMove: Side? = {
            guard custom, case .success(let g) = prepared else { return nil }
            return g.current.sideToMove
        }()
        let ready: Bool = { if case .success = prepared { return true }; return false }()

        GeometryReader { window in
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 28) {
                SetupHeader(title: "New Game", subtitle: controller.opponentLine)

                HStack(alignment: .top, spacing: 36) {
                    VStack(alignment: .leading, spacing: 24) {
                        startFromSection(prepared, custom: custom)
                        playAsSection(custom: custom, toMove: toMove)
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                    VStack(alignment: .leading, spacing: 24) {
                        strengthSection
                        timeSection
                        optionsSection
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }

                actionBar(ready: ready)
            }
            .padding(.horizontal, 44).padding(.vertical, 36)
            .frame(maxWidth: 1000)
            // Centred in a big window; scrolls only if the window is too small.
            .frame(maxWidth: .infinity, minHeight: window.size.height)
        }
        .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .animation(.easeOut(duration: 0.18), value: controller.settings.startFrom)
        // A loaded position already says whose turn it is: default to playing that side.
        .onChange(of: toMove, initial: true) { _, side in
            if let side { controller.settings.colour = side == .white ? .white : .black }
        }
    }

    // MARK: Game

    private func startFromSection(_ prepared: Result<Game, Error>, custom: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: "Start from")
            HStack(spacing: 10) {
                startTile(.standard, icon: "checkerboard.rectangle", title: "Standard", subtitle: "Normal start")
                startTile(.custom, icon: "doc.text", title: "FEN / PGN", subtitle: "Paste a game")
                startTile(.endgame, icon: "flag.checkered", title: "Endgame", subtitle: "Basic mates")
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

    private func playAsSection(custom: Bool, toMove: Side?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: custom ? "You play" : "Play as")
            HStack(spacing: 10) {
                ColourTile(controller: controller, side: .white, toMove: toMove == .white)
                ColourTile(controller: controller, side: .black, toMove: toMove == .black)
                if !custom {
                    ColourTile(controller: controller, choice: .random) {
                        ZStack {
                            PieceView(piece: Piece(.king, .white), size: 34).offset(x: -9)
                            PieceView(piece: Piece(.king, .black), size: 34).offset(x: 9)
                        }
                        .frame(height: 40)
                    }
                }
            }
            .disabled(custom && toMove == nil)
            .opacity(custom && toMove == nil ? 0.5 : 1)
            if controller.settings.startFrom == .endgame {
                Label("You have the pieces and the first move. A new position every game",
                      systemImage: "info.circle")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            if custom {
                Label(hint(toMove), systemImage: "info.circle")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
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
            Label(controller.settings.endgame.hint, systemImage: "lightbulb")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private func startTile(_ option: StartFrom, icon: String, title: String, subtitle: String) -> some View {
        ChoiceTile(selected: controller.settings.startFrom == option, height: 58, action: {
            controller.settings.startFrom = option
            if controller.settings.colour == .sideToMove { controller.settings.colour = .white }
        }) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(controller.settings.startFrom == option ? Theme.accent : .secondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
        }
    }

    private var pasteBox: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $controller.settings.startText)
                .font(.system(size: 12, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(8)
            if controller.settings.startText.isEmpty {
                Text("Paste a FEN like  rnbqkbnr/pppppppp/8/…  or a PGN like  1. e4 e5 2. Nf3 …")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 13).padding(.vertical, 8)
                    .allowsHitTesting(false)
            }
        }
        .frame(height: 96)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    @ViewBuilder
    private func status(_ prepared: Result<Game, Error>) -> some View {
        switch prepared {
        case .success(let g):
            let side = g.current.sideToMove == .white ? "White" : "Black"
            let what = g.moves.isEmpty ? "Position" : "\(g.moves.count) half-moves"
            StatusPill(text: "\(what) · \(side) to move", icon: "checkmark.circle.fill", color: Color(hex: 0x2E9D5B))
        case .failure(let e):
            if controller.settings.startText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                StatusPill(text: "Waiting for a FEN or PGN", icon: "circle.dashed", color: .secondary)
            } else {
                StatusPill(text: e.localizedDescription, icon: "exclamationmark.triangle.fill", color: Theme.accent)
            }
        }
    }

    private func hint(_ toMove: Side?) -> String {
        guard let toMove else { return "Paste a position to choose your side" }
        let name = toMove == .white ? "White" : "Black"
        let you: Side = controller.settings.colour == .black ? .black : .white
        return you == toMove ? "\(name) to move in this position, so you move first"
                             : "\(name) to move in this position, so Stockfish moves first"
    }

    // MARK: Stockfish

    private var strengthSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            let level = controller.settings.skillLevel
            SectionLabel(title: "Strength", trailing: "Stockfish Skill Level")
            HStack(spacing: 14) {
                Slider(value: Binding(get: { Double(controller.settings.skillLevel) },
                                      set: { controller.settings.skillLevel = Int($0.rounded()) }),
                       in: 0...20, step: 1) {
                    EmptyView()
                } minimumValueLabel: {
                    Text("0").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                } maximumValueLabel: {
                    Text("20").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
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
            Label("Elo on the engine rating list (CCRL Blitz), not a human rating", systemImage: "info.circle")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
    }

    private var timeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: "Stockfish thinks up to", trailing: "per move")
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
            Label(controller.settings.thinkTimeMs == nil
                  ? "Thinks until you press Move now (⌘.)"
                  : "Moves quickly when it's easy, uses the full time when it's critical",
                  systemImage: "info.circle")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
    }

    private var optionsSection: some View {
        let bookAvailable = OpeningBook.shared != nil
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: "Options")
            VStack(spacing: 6) {
                optionRow(icon: "book.closed", title: "Opening book",
                          subtitle: bookAvailable
                            ? "Varies Stockfish's openings from game to game"
                            : "No book found (Resources/book.bin)",
                          isOn: $controller.settings.useBook, enabled: bookAvailable)
                optionRow(icon: "arrow.uturn.backward", title: "Take back allowed",
                          subtitle: "Go back to any move and play a different one from there",
                          isOn: $controller.settings.takeBackAllowed)
            }
        }
    }

    private func optionRow(icon: String, title: String, subtitle: String,
                           isOn: Binding<Bool>, enabled: Bool = true) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .disabled(!enabled)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
    }

    // MARK: Actions

    private func actionBar(ready: Bool) -> some View {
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
                Label("Start Game", systemImage: "play.fill")
            }
            .buttonStyle(PillButtonStyle(prominent: true))
            .keyboardShortcut(.defaultAction)
            .disabled(!ready)
        }
    }
}
