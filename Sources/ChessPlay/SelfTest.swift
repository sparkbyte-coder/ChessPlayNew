import SwiftUI
import ChessCore

/// `ChessPlay --selftest <out.png>`: plays random moves against the engine,
/// renders the board panel to a PNG, prints the PGN, and quits.
@MainActor
enum SelfTest {
    /// CHESSPLAY_SCHEME=dark renders the screens in dark mode.
    static let scheme: ColorScheme = ProcessInfo.processInfo.environment["CHESSPLAY_SCHEME"] == "dark" ? .dark : .light

    static var outputPath: String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--selftest") else { return nil }
        return i + 1 < args.count ? args[i + 1] : "/tmp/chessplay-selftest.png"
    }

    /// Renders 1.e4 e5 with 90 pt squares, for a close look at the board and pieces.
    static func renderReference(_ c: GameController, out: String, scale: CGFloat) async {
        var gs = GameSettings(colour: .white)
        gs.startFrom = .custom
        gs.startText = "1. e4 e5"
        c.settings = gs
        c.startNewGame()
        try? await Task.sleep(for: .milliseconds(400))
        let view = BoardPanel(controller: c)
            .frame(width: 830, height: 830)
            .background(Color.white)
            .environment(\.colorScheme, SelfTest.scheme)
            .environment(\.displayScale, scale)
        let r = ImageRenderer(content: view)
        r.scale = scale
        if let img = r.nsImage, let tiff = img.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: out))
            print("rendered \(out)")
        }
        exit(0)
    }

    /// Checks the local AI server (detect, models, a streamed test answer) and renders the
    /// Settings pane. Leaves the saved AI settings as they were.
    static func renderAISettings(dir: String) async {
        let d = UserDefaults.standard
        let saved = [AISettings.serverKey, AISettings.modelKey].map { ($0, d.object(forKey: $0)) }
        defer { for (k, v) in saved { d.set(v, forKey: k) } }

        let m = AISettingsModel()
        await m.refresh()
        print("status: \(m.status)")
        print("chosen model: \(m.chosenModel), loaded \(m.selected?.isLoaded ?? false), context \(m.selected?.loadedContext ?? 0)")
        m.runTest()
        while case .running = m.test { try? await Task.sleep(for: .milliseconds(100)) }
        print("test: \(m.test)")

        let host = NSHostingView(rootView: AISettingsPane(model: m).frame(width: 540).environment(\.colorScheme, SelfTest.scheme))
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 520), styleMask: [.borderless], backing: .buffered, defer: false)
        win.contentView = host
        host.frame = NSRect(x: 0, y: 0, width: 540, height: 520)
        for _ in 0..<6 { host.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(150)) }
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/ai-settings.png"))
        }
        // Not reachable: a port nothing listens on.
        m.server = "http://localhost:1"
        await m.refresh(detectIfNeeded: false)
        print("bad server: \(m.status)")
        for (k, v) in saved { d.set(v, forKey: k) }
        exit(0)
    }

    /// Reviews Morphy's Opera Game with Stockfish and renders the Review tab and the marked move list.
    static func renderReview(_ c: GameController, dir: String) async {
        c.settings = GameSettings(colour: .white, thinkTimeMs: 1000)
        c.settings.startFrom = .custom
        c.settings.startText = """
        [Event "Opera Game"]
        [White "Paul Morphy"]
        [Black "Duke Karl / Count Isouard"]
        [Result "1-0"]

        1. e4 e5 2. Nf3 d6 3. d4 Bg4 4. dxe5 Bxf3 5. Qxf3 dxe5 6. Bc4 Nf6 7. Qb3 Qe7
        8. Nc3 c6 9. Bg5 b5 10. Nxb5 cxb5 11. Bxb5+ Nbd7 12. O-O-O Rd8 13. Rxd7 Rxd7
        14. Rd1 Qe6 15. Bxd7+ Nxd7 16. Qb8+ Nxb8 17. Rd8# 1-0
        """
        // CHESSPLAY_PGN_FILE reviews another game; CHESSPLAY_REVIEW_MS sets the time per position.
        if let file = ProcessInfo.processInfo.environment["CHESSPLAY_PGN_FILE"],
           let text = try? String(contentsOfFile: file, encoding: .utf8) { c.settings.startText = text }
        c.startNewGame()
        c.reviewSide = .black
        let ms = ProcessInfo.processInfo.environment["CHESSPLAY_REVIEW_MS"]
        c.reviewer.search = ms == "full" ? .full
            : ms.flatMap(Int.init).map { GameReviewer.Search(depth: nil, maxMs: $0, bookMs: 300) } ?? .quick
        print("loaded: \(c.isLoadedGame), tags White=\(c.game.tags["White"] ?? "-"), result tag \(c.game.recordedResult ?? "-"), canReview \(c.canReview)")
        func snap<V: View>(_ v: V, _ name: String, _ w: CGFloat, _ h: CGFloat) async {
            let host = NSHostingView(rootView: v.environment(\.colorScheme, SelfTest.scheme))
            let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: h), styleMask: [.borderless], backing: .buffered, defer: false)
            win.contentView = host
            host.frame = NSRect(x: 0, y: 0, width: w, height: h)
            for _ in 0..<6 { host.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(150)) }
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
                print("rendered \(name)")
            }
        }
        await snap(ReviewTab(controller: c, reviewer: c.reviewer, writer: c.writer).background(Theme.surface), "review-setup", 340, 420)
        let t0 = Date()
        c.startReview()
        while c.reviewState == .running { try? await Task.sleep(for: .milliseconds(200)) }
        guard let r = c.currentReview else { print("review failed: \(c.reviewState)"); return }
        print(String(format: "review took %.1f s for %d positions", Date().timeIntervalSince(t0), r.positions.count))
        print(String(format: "accuracy White %.0f%%, Black %.0f%%", r.accuracy(for: .white) ?? 0, r.accuracy(for: .black) ?? 0))
        for m in r.moves where m.verdict >= .inaccuracy || m.flags.contains(.book) {
            print("  \(m.ply / 2 + 1)\(m.side == .white ? "." : "...")\(m.san)\(m.verdict.symbol)  \(m.verdict.title)  \(m.scoreBefore.text) → \(m.scoreAfter.text)  best \(m.best?.sans.first ?? "-")  flags \(m.flags.map(\.rawValue).sorted())")
        }
        for level in ReviewLevel.allCases {
            print("  key moments \(level.title): \(r.keyMoments(for: .black, level: level).map(\.san))")
        }
        print("saved review reloads: \(ReviewStore.load(for: c.game) == r)")
        if let out = ProcessInfo.processInfo.environment["CHESSPLAY_REVIEW_JSON"],
           let data = try? JSONEncoder().encode(r) { try? data.write(to: URL(fileURLWithPath: out)) }

        let savedLevel = UserDefaults.standard.string(forKey: "reviewLevel")
        // With CHESSPLAY_REVIEW_WALK=level, the local AI writes the move-by-move review of Black's game.
        if let raw = ProcessInfo.processInfo.environment["CHESSPLAY_REVIEW_WALK"], let level = ReviewLevel(rawValue: raw) {
            c.reviewLevel = level
            let key = ReviewStore.key(for: c.game)
            c.writer.select(key: key, side: .black, level: level)
            let chapters = ReviewPrompts.chapters(review: r, game: c.game, level: level)
            print("chapters: " + chapters.map { "\($0.title) [\($0.plies.count)]" }.joined(separator: " | "))
            // CHESSPLAY_REVIEW_WALK_ERROR=n: write only the in-depth note for your n-th error (1-based), quickly.
            if let n = ProcessInfo.processInfo.environment["CHESSPLAY_REVIEW_WALK_ERROR"].flatMap(Int.init),
               let m = r.moves.filter({ $0.side == c.reviewSide && $0.verdict.isError })[safe: n - 1] {
                let ec = ReviewPrompts.errorCard(m, review: r, game: c.game, side: c.reviewSide, level: level)
                print("--- error card ---\n\(ec.text)\n---")
                let t = Date()
                var text = ""
                if let (client, model) = try? await ReviewWriter.server() {
                    do {
                        for try await e in client.chat(model: model, system: ReviewPrompts.walkSystem(level: level), user: ec.text,
                                                        maxTokens: ReviewPrompts.errorMaxTokens(level, turning: ReviewPrompts.isTurningPoint(m)), thinking: false,
                                                        schema: ReviewPrompts.errorSchema(board: ReviewPrompts.isTurningPoint(m))) {
                            if case .text(let piece) = e { text += piece }
                        }
                    } catch { print("AI error: \(error)") }
                }
                print(String(format: "--- raw answer (%.0f s) ---\n%@", Date().timeIntervalSince(t), text))
                let a = ReviewPrompts.parseErrorJSON(text, move: m, game: c.game, level: level)
                print("board: \(a?.board.map { "\($0.show) arrows \($0.arrows.map { Square.name($0.from) + Square.name($0.to) }) marks \($0.highlights.map(Square.name))" } ?? "none")")
                let u = ReviewPrompts.unknownMoves(in: a?.comment ?? "", allowed: ec.moves)
                if !u.isEmpty { print("⚠ \(u)") }
                var w = AIWalkthrough(side: c.reviewSide, level: level, model: "test")
                w.notes[String(m.ply)] = a?.comment
                w.boards[String(m.ply)] = a?.board
                w.opening = nil
                c.writer.showForSelfTest(w)
                c.goTo(ply: m.ply + 1)
                print("opening: \(OpeningNames.classify(c.game).map { "\($0.opening.eco) \($0.opening.name) at ply \($0.ply)" } ?? "-")")
                await snap(ReviewTab(controller: c, reviewer: c.reviewer, writer: c.writer).background(Theme.surface), "walk-error-card", 340, 1250)
                if let b = a?.board, let line = b.line(for: m, game: c.game, plies: ReviewPrompts.walkLinePlies(level)) {
                    c.showLine(LineViewState(line: line, board: b, index: 0, title: "Line", ply: m.ply))
                    await snap(ContentView(controller: c), "walk-error-main", 1200, 800)
                    c.stepForward(); c.stepForward()
                    await snap(ContentView(controller: c), "walk-error-main-2", 1200, 800)
                }
                ReviewStore.deleteReview(key: key)
                exit(0)
            }
            if let ch = chapters.dropFirst().first {
                print("--- chapter card ---\n\(ReviewPrompts.chapterCard(ch, review: r, game: c.game, side: .black, level: level).text)\n---")
            }
            let t = Date()
            c.writer.walk(review: r, game: c.game, side: .black, level: level, fresh: true)
            var shown = -1
            // CHESSPLAY_REVIEW_WALK_PEEK=1: snap the window while a comment streams in, then stop.
            if ProcessInfo.processInfo.environment["CHESSPLAY_REVIEW_WALK_PEEK"] != nil {
                let until = Int(ProcessInfo.processInfo.environment["CHESSPLAY_REVIEW_WALK_PEEK"] ?? "") ?? 4
                while c.writer.isWriting, (c.writer.writingPly ?? 0) < until { try? await Task.sleep(for: .milliseconds(100)) }
                try? await Task.sleep(for: .milliseconds(1200))
                print("writing ply \(c.writer.writingPly ?? -1), board shows ply \(c.shownPly)")
                if let w = c.writer.walkthrough {
                    print("opening (AI): \(w.opening ?? "-") | overview: \(w.overview(0) ?? "-")")
                    for (k, n) in w.notes.sorted(by: { Int($0.key)! < Int($1.key)! }) {
                        let b = w.board(Int(k)!).map { " [board \($0.show) \($0.arrows.map { Square.name($0.from) + Square.name($0.to) }) \($0.highlights.map(Square.name))]" } ?? ""
                        print("  \(ReviewPrompts.label(Int(k)!, c.game)): \(n)\(b)")
                    }
                }
                await snap(ContentView(controller: c), "review-walk-peek", 1200, 800)
                await snap(ReviewTab(controller: c, reviewer: c.reviewer, writer: c.writer).background(Theme.surface), "review-walk-card", 340, 900)
                c.writer.stop()
                ReviewStore.deleteExplanations(key: key)
                ReviewStore.deleteReview(key: key)
                exit(0)
            }
            while c.writer.isWriting {
                if case .writingChapter(let i, _, _) = c.writer.state, i != shown {
                    shown = i; print(String(format: "  part %d started at %.0f s", i + 1, Date().timeIntervalSince(t)))
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
            print(String(format: "walkthrough took %.1f s, state %@", Date().timeIntervalSince(t), "\(c.writer.state)"))
            let w = c.writer.walkthrough
            for ch in chapters {
                print("== \(ch.title): \(w?.overview(ch.index) ?? "-")")
                for ply in ch.plies { print("  \(ReviewPrompts.label(ply, c.game))\(r.moves[ply].verdict.symbol): \(w?.note(ply) ?? "MISSING")") }
            }
            c.writer.objectWillChange.send()
            await snap(ReviewTab(controller: c, reviewer: c.reviewer, writer: c.writer).background(Theme.surface), "review-walk-\(level.rawValue)", 340, 2400)
            ReviewStore.deleteExplanations(key: key)
            ReviewStore.deleteReview(key: key)
            exit(0)
        }

        // With CHESSPLAY_REVIEW_AI=level, the local AI explains Black's moments at that level.
        if let raw = ProcessInfo.processInfo.environment["CHESSPLAY_REVIEW_AI"], let level = ReviewLevel(rawValue: raw) {
            c.reviewLevel = level
            let key = ReviewStore.key(for: c.game)
            c.writer.select(key: key, side: .black, level: level)
            let moments = r.keyMoments(for: .black, level: level)
            if let first = moments.first {
                print("--- fact card for \(first.san) ---\n\(ReviewPrompts.card(for: first, game: c.game, level: level).text)\n---")
            }
            print("--- summary prompt ---\n\(ReviewPrompts.summary(review: r, game: c.game, side: .black, level: level, moments: moments))\n---")
            let t = Date()
            c.writer.explain(review: r, game: c.game, side: .black, level: level, fresh: true)
            while c.writer.isWriting { try? await Task.sleep(for: .milliseconds(200)) }
            print(String(format: "AI took %.1f s, state %@", Date().timeIntervalSince(t), "\(c.writer.state)"))
            for m in moments {
                let note = c.writer.explanation?.note(m.ply) ?? "-"
                let unknown = ReviewPrompts.unknownMoves(in: note, allowed: ReviewPrompts.card(for: m, game: c.game, level: level).moves)
                print("[\(m.san)\(m.verdict.symbol)] \(note)" + (unknown.isEmpty ? "" : "  ⚠ \(unknown)"))
            }
            print("[summary] \(c.writer.explanation?.summary ?? "-")")
            print("--- markdown ---\n" + ReviewWriter.markdown(review: r, game: c.game, side: .black, level: level, explanation: c.writer.explanation))
            await snap(ReviewTab(controller: c, reviewer: c.reviewer, writer: c.writer).background(Theme.surface), "review-ai-\(level.rawValue)", 340, 1100)
            ReviewStore.deleteExplanations(key: key)
            ReviewStore.deleteReview(key: key)
            exit(0)
        }

        for level in [ReviewLevel.beginner, .advanced] {
            c.reviewLevel = level
            // Show Black's worst move on the board, so the move card and board badge appear.
            if let worst = r.moves.filter({ $0.side == .black }).max(by: { $0.drop < $1.drop }) { c.goTo(ply: worst.ply + 1) }
            await snap(ReviewTab(controller: c, reviewer: c.reviewer, writer: c.writer).background(Theme.surface), "review-\(level.rawValue)", 340, 1300)
        }
        // Reviewing White: Black's worst move is the opponent's error, worded as your chance.
        c.reviewSide = .white
        if let worst = r.moves.filter({ $0.side == .black }).max(by: { $0.drop < $1.drop }) { c.goTo(ply: worst.ply + 1) }
        await snap(ReviewTab(controller: c, reviewer: c.reviewer, writer: c.writer).background(Theme.surface), "review-opponent", 340, 760)
        c.reviewSide = .black
        c.goTo(ply: 31)   // after 16.Qb8+!!
        await snap(ContentView(controller: c), "review-window", 1200, 800)
        await snap(MoveList(controller: c).background(Theme.surface), "review-movelist", 340, 300)
        // Leave the user's saved level as it was.
        if let savedLevel { UserDefaults.standard.set(savedLevel, forKey: "reviewLevel") }
        else { UserDefaults.standard.removeObject(forKey: "reviewLevel") }
        exit(0)
    }

    /// Renders the New Game sheet (both states) and the control bar for visual checks.
    static func renderUI(_ c: GameController, dir: String) async {
        try? await Task.sleep(for: .milliseconds(600))   // engine name arrives after handshake
        func save<V: View>(_ v: V, _ name: String) {
            let r = ImageRenderer(content: v.environment(\.colorScheme, SelfTest.scheme).environment(\.displayScale, 2))
            r.scale = 2
            if let img = r.nsImage, let t = img.tiffRepresentation,
               let png = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: "\(dir)/\(name).png")); print("rendered \(name)")
            }
        }
        /// Renders Home through a real window of the given size, so live layout runs and AppKit controls draw.
        func snap(_ name: String, width: CGFloat = 1100, height: CGFloat = 760, dark: Bool = false) async {
            let host = NSHostingView(rootView: HomeView(controller: c).environment(\.colorScheme, dark ? .dark : .light))
            host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                               styleMask: [.borderless], backing: .buffered, defer: false)
            win.contentView = host
            host.frame = NSRect(x: 0, y: 0, width: width, height: height)
            for _ in 0..<5 { host.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(100)) }
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
                print("rendered \(name)")
            }
        }
        c.settings = GameSettings(colour: .white, thinkTimeMs: 5000)
        await snap("home-standard")
        await snap("home-standard-min-window", width: 900, height: 640)
        await snap("home-standard-dark", dark: true)
        var gs = GameSettings(colour: .white, thinkTimeMs: nil)
        gs.startFrom = .custom
        c.settings = gs
        await snap("home-position-empty")
        c.settings.startText = "1. e4 e5 2. Nf3"
        await snap("home-position-black-to-move")
        await snap("home-position-min-window", width: 900, height: 640)
        c.settings.startText = "1. e4 Ke3"
        await snap("home-position-error")
        // A finished game from a site PGN: "Review as", player names, the result, Go to Board.
        c.settings.startText = ProcessInfo.processInfo.environment["CHESSPLAY_PGN_FILE"]
            .flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? """
            [White "PlayerOne"]
            [Black "PlayerTwo"]
            [WhiteElo "1210"]
            [BlackElo "1185"]
            [Result "1-0"]
            [Termination "PlayerOne won on time"]

            1. e4 {[%clk 0:09:48.1]} 1... e5 {[%clk 0:09:52.4]} 2. Nf3 Nc6 3. Bc4 Bc5 1-0
            """
        await snap("home-position-finished")
        let savedNames = UserDefaults.standard.object(forKey: "myPlayerNames")
        c.startNewGame()
        UserDefaults.standard.set(savedNames, forKey: "myPlayerNames")
        print("finished game: \(c.statusText), human \(c.humanSide), canReview \(c.canReview)")
        // Endgame drills: Home with the picker, then a real drill with Stockfish defending.
        c.settings = GameSettings(colour: .white, thinkTimeMs: 1000)
        c.settings.startFrom = .endgame
        c.settings.endgame = .bishopKnight
        await snap("home-endgame")
        await snap("home-endgame-min-window", width: 900, height: 640)
        c.settings.endgame = .queen
        c.startNewGame()
        let drillStart = c.game.startPosition.fen
        print("drill \(c.drill?.title ?? "-"): \(drillStart), you play \(c.humanSide)")
        // Play a few of our moves; Stockfish replies each time.
        for _ in 0..<3 {
            for _ in 0..<60 where !c.isHumanTurn { try? await Task.sleep(for: .milliseconds(100)) }
            guard c.isHumanTurn, let m = c.position.legalMoves().randomElement() else { break }
            _ = c.humanMove(m)
        }
        for _ in 0..<60 where !c.isHumanTurn { try? await Task.sleep(for: .milliseconds(100)) }
        print("drill moves: \(c.game.sans.joined(separator: " "))")
        do {
            let w: CGFloat = 1200, h: CGFloat = 800
            let host = NSHostingView(rootView: ContentView(controller: c).environment(\.colorScheme, SelfTest.scheme))
            let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: h),
                               styleMask: [.borderless], backing: .buffered, defer: false)
            win.contentView = host
            host.frame = NSRect(x: 0, y: 0, width: w, height: h)
            for _ in 0..<6 { host.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(150)) }
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: "\(dir)/drill-game.png"))
                print("rendered drill-game")
            }
        }
        c.retryDrill()
        print("retry: back to start \(c.game.startPosition.fen == drillStart && c.game.moves.isEmpty)")
        c.newDrillPosition()
        print("new position: different \(c.game.startPosition.fen != drillStart), still \(c.drill?.title ?? "-")")
        // Move list: a long game wraps many moves per line; a Black-first game starts "1… e5".
        func snapMoves(_ name: String, pgn: String, ply: Int? = nil) async {
            c.settings = GameSettings(colour: .white, thinkTimeMs: 1000)
            c.settings.startFrom = .custom
            c.settings.startText = pgn
            c.startNewGame()
            if let ply { c.goTo(ply: ply) }
            let host = NSHostingView(rootView: SidePanel(controller: c).environment(\.colorScheme, SelfTest.scheme))
            let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 640),
                               styleMask: [.borderless], backing: .buffered, defer: false)
            win.contentView = host
            host.frame = NSRect(x: 0, y: 0, width: 340, height: 640)
            for _ in 0..<6 { host.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(150)) }
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
                print("rendered \(name)")
            }
        }
        await snapMoves("moves-long", pgn: "1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 4. Ba4 Nf6 5. O-O Be7 6. Re1 b5 7. Bb3 d6 8. c3 O-O 9. h3 Nb8 10. d4 Nbd7 11. c4 c6 12. cxb5 axb5 13. Nc3 Bb7 14. Bg5 b4 15. Nb1 h6 16. Bh4 c5 17. dxe5 Nxe4 18. Bxe7 Qxe7 19. exd6 Qf6 20. Nbd2 Nxd6 21. Nc4 Nxc4 22. Bxc4 Nb6 23. Ne5 Rae8 24. Bxf7+ Rxf7 25. Nxf7 Rxe1+ 26. Qxe1 Kxf7 27. Qe3 Qg5 28. Qxg5 hxg5 29. b3 Ke6 30. a3 Kd6", ply: 23)
        // Same game with letters instead of piece symbols, for comparison.
        let figs = UserDefaults.standard.object(forKey: Figurines.defaultsKey)
        UserDefaults.standard.set(false, forKey: Figurines.defaultsKey)
        await snapMoves("moves-long-letters", pgn: "1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 4. Ba4 Nf6 5. O-O Be7 6. Re1 b5 7. Bb3 d6 8. c3 O-O 9. h3 Nb8 10. d4 Nbd7 11. c4 c6 12. cxb5 axb5 13. Nc3 Bb7 14. Bg5 b4 15. Nb1 h6 16. Bh4 c5 17. dxe5 Nxe4 18. Bxe7 Qxe7 19. exd6 Qf6 20. Nbd2 Nxd6 21. Nc4 Nxc4 22. Bxc4 Nb6 23. Ne5 Rae8 24. Bxf7+ Rxf7 25. Nxf7 Rxe1+ 26. Qxe1 Kxf7 27. Qe3 Qg5 28. Qxg5 hxg5 29. b3 Ke6 30. a3 Kd6", ply: 23)
        UserDefaults.standard.set(figs, forKey: Figurines.defaultsKey)
        do {   // Close-up at 3×: figurines vs letters.
            let sample = "12. cxb5 axb5 13. Nc3 Bb7 14. Bg5 b4 26. Qxe1 Kxf7 27. Rae8 Bxf7+"
            let v = VStack(alignment: .leading, spacing: 10) {
                Figurines.text(sample, size: 14, enabled: true)
                Figurines.text(sample, size: 14, enabled: false)
                Figurines.text("Nc3 Bb7", size: 14, bold: true, enabled: true)
            }.padding(10).background(Color.white).environment(\.colorScheme, SelfTest.scheme)
            let r = ImageRenderer(content: v); r.scale = 3
            if let img = r.nsImage, let t = img.tiffRepresentation,
               let png = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: "\(dir)/figurines-closeup.png")); print("rendered figurines-closeup")
            }
        }
        await snapMoves("moves-black-first", pgn: "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1")

        c.settings = GameSettings(colour: .white, thinkTimeMs: 1000)
        c.settings.startFrom = .custom
        c.settings.startText = "1. e4 e5 2. Nf3 Nc6 3. Bb5"
        c.startNewGame()
        try? await Task.sleep(for: .milliseconds(300))
        c.goTo(ply: 2)
        save(ControlBar(controller: c).frame(width: 900).background(Color.white), "controlbar")
        exit(0)
    }

    /// Renders the last-move arrow for a straight, a diagonal and a knight move.
    static func renderArrows(_ c: GameController, dir: String, tag: String) async {
        // (name, PGN, square to show selected or nil)
        let cases: [(String, String, Int?)] = [("straight", "1. e4", nil),
                                               ("selected", "1. e4 d5 2. Nc3 Nf6", 28),   // e4 pawn: d5 capture + e5 push
                                               ("knight", "1. e4 e5 2. Nf3", nil)]
        var images: [CGImage] = []
        for (_, pgn, sel) in cases {
            c.settings = GameSettings(colour: .white, thinkTimeMs: 1000)
            c.settings.startFrom = .custom
            c.settings.startText = pgn
            c.startNewGame()
            c.goTo(ply: c.game.moves.count)
            try? await Task.sleep(for: .milliseconds(300))
            let r = ImageRenderer(content: BoardView(controller: c, previewSelected: sel).frame(width: 480, height: 480).padding(12).background(Color.white)
                .environment(\.displayScale, 2))
            r.scale = 2
            if let cg = r.cgImage { images.append(cg) }
        }
        let w = images.reduce(0) { $0 + $1.width }, h = images.map(\.height).max() ?? 0
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var x = 0
        for img in images { ctx.draw(img, in: CGRect(x: x, y: 0, width: img.width, height: img.height)); x += img.width }
        let path = "\(dir)/arrows-\(tag).png"
        try? NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
        print("rendered \(path)")
        exit(0)
    }

    /// Turns engine lines on, renders the side panel live and while browsing back, prints the lines.
    static func renderAnalysis(_ c: GameController, dir: String) async {
        func dump(_ tag: String) {
            print("[\(tag)] ply \(c.shownPly), \(c.analyzer.lines.count) lines")
            for l in c.analyzer.lines { print("  \(l.scoreText)  d\(l.depth)  \(l.text(from: c.analyzer.position!))") }
            let r = ImageRenderer(content: SidePanel(controller: c).frame(width: 340, height: 560)
                .environment(\.colorScheme, SelfTest.scheme).environment(\.displayScale, 2))
            r.scale = 2
            if let img = r.nsImage, let t = img.tiffRepresentation,
               let png = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: "\(dir)/analysis-\(tag).png"))
            }
        }
        let saved = c.analysisActive
        c.settings = GameSettings(colour: .white, thinkTimeMs: 1000)
        c.settings.startFrom = .custom
        c.settings.startText = "1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 4. Ba4 Nf6"
        c.startNewGame()
        c.setAnalysis(true)
        try? await Task.sleep(for: .seconds(3))
        dump("live")
        c.goTo(ply: 3)
        try? await Task.sleep(for: .milliseconds(150))
        print("[switch] lines cleared on move change: \(c.analyzer.lines.isEmpty)")
        try? await Task.sleep(for: .seconds(2))
        dump("browse")
        c.setAnalysis(false)
        try? await Task.sleep(for: .milliseconds(300))
        dump("off")
        c.settings.startText = "1. f3 e5 2. g4 Qh4#"
        c.startNewGame()
        c.setAnalysis(true)
        try? await Task.sleep(for: .milliseconds(500))
        dump("mate")
        c.setAnalysis(saved)
        exit(0)
    }

    /// Renders the board after a checkmate (both orientations) and after a resignation.
    static func renderResults(_ c: GameController, dir: String) async {
        ResultBadge.animatesIn = false
        var images: [CGImage] = []
        // (PGN, play as, resign afterwards)
        let cases: [(String, ColourChoice, Bool)] = [
            ("1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7#", .white, false),
            ("1. f3 e5 2. g4 Qh4#", .white, false),
            ("1. e4 e5 2. Nf3 Nc6 3. Bb5 a6", .white, true),
        ]
        for (pgn, colour, resign) in cases {
            c.settings = GameSettings(colour: colour, thinkTimeMs: 1000)
            c.settings.startFrom = .custom
            c.settings.startText = pgn
            c.startNewGame()
            if resign { c.resign() }
            try? await Task.sleep(for: .milliseconds(300))
            print("result: \(c.result.description)")
            let r = ImageRenderer(content: BoardView(controller: c).frame(width: 480, height: 480).padding(12)
                .background(Color.white).environment(\.displayScale, 2))
            r.scale = 2
            if let cg = r.cgImage { images.append(cg) }
        }
        let w = images.reduce(0) { $0 + $1.width }, h = images.map(\.height).max() ?? 0
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var x = 0
        for img in images { ctx.draw(img, in: CGRect(x: x, y: 0, width: img.width, height: img.height)); x += img.width }
        try? NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
            .write(to: URL(fileURLWithPath: "\(dir)/results.png"))
        // While browsing an earlier move the badges must be gone.
        c.goTo(ply: 2)
        print("browsing hides badges: \(c.isBrowsing)")
        exit(0)
    }

    static func run(_ c: GameController, out: String) async {
        NSApp.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        if let dir = ProcessInfo.processInfo.environment["CHESSPLAY_ARROWS_DIR"] {
            await renderArrows(c, dir: dir, tag: ProcessInfo.processInfo.environment["CHESSPLAY_ARROWS_TAG"] ?? "x")
            return
        }
        if let dir = ProcessInfo.processInfo.environment["CHESSPLAY_RESULT_DIR"] {
            await renderResults(c, dir: dir)
            return
        }
        if let dir = ProcessInfo.processInfo.environment["CHESSPLAY_ANALYSIS_DIR"] {
            await renderAnalysis(c, dir: dir)
            return
        }
        if let dir = ProcessInfo.processInfo.environment["CHESSPLAY_AI_DIR"] {
            await renderAISettings(dir: dir)
            return
        }
        if let dir = ProcessInfo.processInfo.environment["CHESSPLAY_REVIEW_DIR"] {
            await renderReview(c, dir: dir)
            return
        }
        if let dir = ProcessInfo.processInfo.environment["CHESSPLAY_UI_DIR"] {
            await renderUI(c, dir: dir)
            return
        }
        if let s = ProcessInfo.processInfo.environment["CHESSPLAY_REFERENCE"] {
            await renderReference(c, out: out, scale: CGFloat(Double(s) ?? 1))
            return
        }
        let unlimited = ProcessInfo.processInfo.environment["CHESSPLAY_UNLIMITED"] != nil
        var gs = GameSettings(colour: .sideToMove, thinkTimeMs: unlimited ? nil : 3000)
        gs.startFrom = .custom
        if let l = ProcessInfo.processInfo.environment["CHESSPLAY_SKILL"].flatMap(Int.init) { gs.skillLevel = l }
        gs.startText = "[Event \"Loaded\"]\n\n1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 4. Ba4 Nf6 5. O-O {main line} Be7 *"
        c.settings = gs
        try? await Task.sleep(for: .milliseconds(500))
        c.startNewGame()
        // Human plays e4, then random legal moves.
        var plies = 0
        let deadline = Date().addingTimeInterval(60)
        while plies < 8 && !c.result.isOver && Date() < deadline {
            if c.isHumanTurn {
                let moves = c.position.legalMoves()
                let m = moves.randomElement()!
                c.humanMove(m)
                plies += 1
            }
            if unlimited && c.thinking {
                // Simulate pressing "Move now" after 1 s of thinking.
                try? await Task.sleep(for: .seconds(1))
                c.moveNow()
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        while c.thinking { try? await Task.sleep(for: .milliseconds(100)) }
        try? await Task.sleep(for: .milliseconds(600))

        let view = HStack(spacing: 0) {
            BoardPanel(controller: c).frame(width: 900, height: 860)
            SidePanel(controller: c).frame(width: 340, height: 860)
        }
        .background(Color.white)
        .environment(\.colorScheme, SelfTest.scheme)
        .environment(\.displayScale, 2)
        let r = ImageRenderer(content: view)
        r.scale = 2
        if let img = r.nsImage, let tiff = img.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: out))
            print("rendered \(out)")
        }
        print("pieces loaded: \(GameAssets.shared.hasPieces)")
        print("engine: \(c.engineName), eval cp \(c.evalCP), status: \(c.statusText)")
        print("human side: \(c.humanSide), flipped: \(c.flipped)")
        // Navigation checks.
        let total = c.game.moves.count
        c.goTo(ply: 3)
        print("nav goTo(3): shown=\(c.shownPly) fenMatches=\(c.shownPosition.fen == c.game.positions[3].fen) browsing=\(c.isBrowsing) canMove=\(c.isHumanTurn) status=\(c.statusText)")
        let anyMove = c.position.legalMoves().first!
        print("nav move while browsing accepted? \(c.humanMove(anyMove))")
        c.stepBack(); print("nav back: shown=\(c.shownPly) lastMove=\(c.shownLastMove?.uci ?? "-")")
        c.goToStart(); print("nav start: shown=\(c.shownPly) pieces=\(c.pieces.count)")
        c.stepBack(); print("nav back at start stays: shown=\(c.shownPly)")
        for _ in 0..<total { c.stepForward() }
        print("nav forward x\(total): shown=\(c.shownPly) browsing=\(c.isBrowsing) total=\(total)")
        c.goTo(ply: 5)
        if let browsePath = ProcessInfo.processInfo.environment["CHESSPLAY_BROWSE_PNG"] {
            let r = ImageRenderer(content: HStack(spacing: 0) {
                BoardPanel(controller: c).frame(width: 900, height: 860)
                SidePanel(controller: c).frame(width: 340, height: 860)
            }.background(Color.white).environment(\.colorScheme, SelfTest.scheme))
            if let img = r.nsImage, let t = img.tiffRepresentation, let png = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: browsePath))
            }
        }
        c.goToEnd()
        c.copyFEN()
        print("clipboard FEN: \(NSPasteboard.general.string(forType: .string) ?? "-")")
        c.copyPGN()
        print("clipboard PGN:\n\(NSPasteboard.general.string(forType: .string) ?? "-")")
        // Round-trip: the copied PGN must load back to the same position.
        let back = try? Game.load(NSPasteboard.general.string(forType: .string) ?? "")
        print("round-trip ok: \(back?.current.fen == c.position.fen)")
        await takeBackChecks(c)
        exit(0)
    }

    /// Plays a short game with take-back on, then goes back and plays different moves.
    /// Saved preferences (take-back, book) are restored afterwards.
    private static func takeBackChecks(_ c: GameController) async {
        func settle() async {
            try? await Task.sleep(for: .milliseconds(150))
            while c.thinking { try? await Task.sleep(for: .milliseconds(50)) }
            try? await Task.sleep(for: .milliseconds(150))
        }
        let saved = c.settings
        c.settings.takeBackAllowed = true
        c.settings.useBook = false
        c.settings.startFrom = .standard
        c.settings.colour = .white
        c.settings.thinkTimeMs = 400
        c.startNewGame()
        c.settings.takeBackAllowed = saved.takeBackAllowed
        c.settings.useBook = saved.useBook
        await settle()
        for _ in 0..<3 {
            c.humanMove(c.position.legalMoves().randomElement()!)
            await settle()
        }
        let line = c.game.sans.joined(separator: " ")
        print("tb game: \(line) (\(c.game.moves.count) plies)")
        c.goTo(ply: 1)
        print("tb engine-to-move position refused: \(!c.isHumanTurn)")
        c.goTo(ply: 2)
        let old = c.game.moves[2]
        let alt = c.shownPosition.legalMoves().first { $0 != old }!
        let accepted = c.humanMove(alt)
        print("tb move at ply 2 accepted: \(accepted), plies now \(c.game.moves.count), live: \(!c.isBrowsing), new move: \(c.game.sans.last ?? "-")")
        await settle()
        print("tb engine replied: \(c.game.moves.count == 4) → \(c.game.sans.joined(separator: " "))")
        // Take back while the engine is thinking.
        c.humanMove(c.position.legalMoves().randomElement()!)
        try? await Task.sleep(for: .milliseconds(50))
        let wasThinking = c.thinking
        c.goTo(ply: 0)
        let ok0 = c.humanMove(c.shownPosition.legalMoves().randomElement()!)
        await settle()
        print("tb back to start mid-think (thinking=\(wasThinking)): accepted \(ok0), plies \(c.game.moves.count) → \(c.game.sans.joined(separator: " "))")
        // Take back after resigning.
        c.resign()
        print("tb resigned: \(c.statusText)")
        c.goTo(ply: 0)
        let ok1 = c.humanMove(c.shownPosition.legalMoves().first!)
        await settle()
        print("tb move after resign accepted: \(ok1), over: \(c.result.isOver), plies \(c.game.moves.count)")
    }
}
