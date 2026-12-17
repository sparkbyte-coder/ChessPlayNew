import SwiftUI

@main
struct ChessPlayApp: App {
    @StateObject private var controller = GameController()
    @AppStorage("lastMoveStyle") private var lastMoveStyle: LastMoveStyle = .highlight
    @AppStorage(Figurines.defaultsKey) private var figurines = true

    init() {
        // Needed when launched as a bare executable (swift run) rather than a .app bundle.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        Window("ChessPlay", id: "main") {
            ContentView(controller: controller)
                .frame(minWidth: 900, minHeight: 640)
                .onAppear {
                    NSApplication.shared.activate()
                    if let out = SelfTest.outputPath {
                        controller.showHome = false
                        Task { await SelfTest.run(controller, out: out) }
                    }
                }
        }
        .defaultSize(width: 1280, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Game…") { controller.openNewGame() }
                    .keyboardShortcut("n")
                Button("New Game from Position…") { controller.openPositionGame() }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Divider()
                Button("Home") { controller.goHome() }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                    .disabled(controller.showHome)
                Button("Resume Game") { controller.resumeGame() }
                    .disabled(!controller.showHome || !controller.hasGame)
            }
            CommandMenu("Moves") {
                // Disabled on Home so arrow keys still work in its FEN/PGN box.
                Button("Previous Move") { controller.stepBack() }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    .disabled(controller.showHome || controller.shownPly == 0)
                Button("Next Move") { controller.stepForward() }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .disabled(controller.showHome || !controller.isBrowsing)
                Divider()
                Button("Start Position") { controller.goToStart() }
                    .keyboardShortcut(.upArrow, modifiers: [])
                    .disabled(controller.showHome || controller.shownPly == 0)
                Button("Latest Move") { controller.goToEnd() }
                    .keyboardShortcut(.downArrow, modifiers: [])
                    .disabled(controller.showHome || !controller.isBrowsing)
            }
            CommandGroup(after: .pasteboard) {
                Divider()
                Button("Copy FEN") { controller.copyFEN() }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                Button("Copy PGN") { controller.copyPGN() }
                    .keyboardShortcut("c", modifiers: [.command, .option])
            }
            CommandMenu("Game") {
                Button("Retry Position") { controller.retryDrill() }
                    .keyboardShortcut("r")
                    .disabled(controller.showHome || controller.drill == nil)
                Button("New Position") { controller.newDrillPosition() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(controller.showHome || controller.drill == nil)
                Divider()
                Button("Flip Board") { controller.flipped.toggle() }
                    .keyboardShortcut("f")
                Button("Move Now") { controller.moveNow() }
                    .keyboardShortcut(".")
                    .disabled(!controller.thinking)
                Button("Resign") { controller.resign() }
                    .disabled(controller.result.isOver)
                Divider()
                Picker("Last Move", selection: $lastMoveStyle) {
                    ForEach(LastMoveStyle.allCases) { Text($0.rawValue).tag($0) }
                }
                Toggle("Piece Symbols in Moves", isOn: $figurines)
                    .disabled(!Figurines.available)
                Toggle("Show Engine Lines", isOn: Binding(get: { controller.analysisActive },
                                                          set: { controller.setAnalysis($0) }))
                    .keyboardShortcut("e")
            }
        }

        // ⌘, opens it (App menu → Settings…).
        Settings { SettingsView() }
    }
}

struct ContentView: View {
    @ObservedObject var controller: GameController

    var body: some View {
        if controller.showHome {
            HomeView(controller: controller)
        } else {
            HSplitView {
                BoardPanel(controller: controller)
                    .frame(minWidth: 560, idealWidth: 860)
                    .background(Color(nsColor: .textBackgroundColor))
                SidePanel(controller: controller)
                    .frame(minWidth: 260, idealWidth: 340, maxWidth: 520)
            }
        }
    }
}
