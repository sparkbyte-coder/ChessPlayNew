import SwiftUI
import Combine
import ChessCore

enum ColourChoice: String, CaseIterable, Identifiable {
    case white = "White", black = "Black", random = "Random", sideToMove = "Side to move"
    var id: String { rawValue }
}

enum StartFrom: String, CaseIterable, Identifiable {
    case standard = "Standard position", custom = "FEN or PGN", endgame = "Endgame"
    var id: String { rawValue }
}

struct GameSettings {
    var colour: ColourChoice = .white
    var startFrom: StartFrom = .standard
    var startText = ""
    /// Which basic endgame to practise when starting from `.endgame`.
    var endgame: Endgame = .queen
    /// Engine thinking time per move; nil = unlimited (until "Move now").
    var thinkTimeMs: Int? = 2000
    /// Play from the opening book while the game is in it.
    var useBook = UserDefaults.standard.object(forKey: "useBook") as? Bool ?? true {
        didSet { UserDefaults.standard.set(useBook, forKey: "useBook") }
    }
    /// Stockfish Skill Level 0–20 (20 = full strength).
    var skillLevel = UserDefaults.standard.object(forKey: "skillLevel") as? Int ?? 20 {
        didSet { UserDefaults.standard.set(skillLevel, forKey: "skillLevel") }
    }
    /// Lets you step back to any earlier position and play a different move from there.
    var takeBackAllowed = UserDefaults.standard.bool(forKey: "takeBackAllowed") {
        didSet { UserDefaults.standard.set(takeBackAllowed, forKey: "takeBackAllowed") }
    }
}

/// A piece on the board with a stable identity, so moves animate.
struct BoardPiece: Identifiable, Equatable {
    let id: Int
    let piece: Piece
    let square: Int
}

@MainActor
final class GameController: ObservableObject {
    @Published private(set) var game = Game()
    @Published private(set) var humanSide: Side = .white
    @Published private(set) var thinking = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var engineName = "Stockfish"
    /// Evaluation in centipawns from White's point of view.
    @Published private(set) var evalCP: Int = 0
    @Published private(set) var evalMate: Int?
    @Published var flipped = false
    @Published var settings = GameSettings()
    /// The Home screen (game setup) is showing instead of the board.
    @Published var showHome = true
    /// A game has been started, so Home can offer to resume it.
    @Published private(set) var hasGame = false

    private var engine: UCIEngine?
    private var generation = 0
    private var searchingSide: Side = .white
    /// Piece identities per ply, parallel to `game.positions`.
    private var idSnapshots: [[Int?]] = []
    /// Once the engine finds no book move, it stops looking for the rest of the game.
    private var outOfBook = false

    /// The live (latest) position of the game.
    var position: Position { game.current }
    var result: GameResult { game.result }
    /// Take-back setting of the game in progress (fixed when the game starts).
    @Published private(set) var takeBackActive = false
    /// Skill level of the game in progress (fixed when the game starts).
    @Published private(set) var activeSkillLevel = 20
    /// Whether Stockfish's evaluation and best lines are shown. Toggled from the side panel
    /// at any time; remembered between games and launches.
    @Published private(set) var analysisActive = UserDefaults.standard.bool(forKey: "showEvaluation")
    let analyzer = Analyzer()

    /// Whether you can move on the position shown. Normally only the live position;
    /// with take-back on, also any earlier position where it's your move.
    var isHumanTurn: Bool {
        if isBrowsing {
            return takeBackActive && shownPosition.sideToMove == humanSide && !shownPosition.legalMoves().isEmpty
        }
        return !thinking && !result.isOver && position.sideToMove == humanSide
    }

    // MARK: Browsing history (view-only)

    /// Ply being viewed when browsing back through the game; nil = live position.
    @Published private(set) var viewPly: Int? {
        didSet { if viewPly != oldValue { refreshAnalysis() } }
    }
    var isBrowsing: Bool { viewPly != nil }
    /// Number of moves played to reach the position on the board.
    var shownPly: Int { viewPly ?? game.moves.count }
    var shownPosition: Position { game.positions[shownPly] }
    var shownLastMove: Move? { shownPly > 0 ? game.moves[shownPly - 1] : nil }

    var pieces: [BoardPiece] {
        guard idSnapshots.indices.contains(shownPly) else { return [] }
        let ids = idSnapshots[shownPly], pos = shownPosition
        return (0..<64).compactMap { sq in
            guard let p = pos[sq], let id = ids[sq] else { return nil }
            return BoardPiece(id: id, piece: p, square: sq)
        }
    }

    func goTo(ply: Int) {
        lineView = nil
        let target = min(max(0, ply), game.moves.count)
        guard target != shownPly else { return }
        viewPly = target == game.moves.count ? nil : target
    }
    func stepBack() {
        if let lv = lineView { lineView?.index = max(0, lv.index - 1); return }
        goTo(ply: shownPly - 1)
    }
    func stepForward() {
        if let lv = lineView { lineView?.index = min(lv.line.moves.count, lv.index + 1); return }
        goTo(ply: shownPly + 1)
    }

    // MARK: Lines from the review

    /// A line from the AI review, shown on the main board in place of the game.
    @Published var lineView: LineViewState?
    func showLine(_ v: LineViewState) { lineView = v }
    func closeLine() { lineView = nil }
    func goToStart() { goTo(ply: 0) }
    func goToEnd() { goTo(ply: game.moves.count) }

    // MARK: Analysis

    func setAnalysis(_ on: Bool) {
        analysisActive = on
        UserDefaults.standard.set(on, forKey: "showEvaluation")
        refreshAnalysis()
    }

    /// Points the analysis engine at the position on the board.
    private func refreshAnalysis() {
        guard analysisActive else { analyzer.stop(); return }
        let base = game.startPosition.fen == Position.startFEN ? "position startpos" : "position fen \(game.startPosition.fen)"
        let moves = game.moves.prefix(shownPly).map(\.uci)
        let cmd = moves.isEmpty ? base : base + " moves " + moves.joined(separator: " ")
        analyzer.analyze(command: cmd, position: shownPosition)
    }

    /// "2 s per move" / "No time limit".
    var thinkTimeLabel: String {
        guard let ms = settings.thinkTimeMs else { return "No time limit" }
        let t = ms % 1000 == 0 ? "\(ms / 1000) s" : String(format: "%.1f s", Double(ms) / 1000)
        return "\(t) per move"
    }

    var engineLabel: String {
        let name = engineName
        let t = settings.thinkTimeMs.map { $0 % 1000 == 0 ? "\($0 / 1000) s" : String(format: "%.1f s", Double($0) / 1000) } ?? "unlimited"
        return settings.thinkTimeMs == nil ? "\(name) · unlimited" : "\(name) · up to \(t)/move"
    }

    /// Text under the move list: only the game result (or an engine error).
    var statusText: String {
        if let errorMessage { return errorMessage }
        return result.isOver ? result.description : ""
    }

    init() {
        // Read the opening names in the background, so the first review doesn't wait for them.
        Task.detached(priority: .utility) { _ = OpeningNames.all.count }
        writerSubscription = writer.$writingPly.sink { [weak self] ply in self?.writerMoved(to: ply) }
        resetIDs()
        startEngine()
    }

    private func startEngine() {
        guard let path = UCIEngine.findStockfish() else {
            errorMessage = EngineError.notFound.errorDescription
            return
        }
        do {
            let e = try UCIEngine(path: path)
            e.onInfo = { [weak self] info in self?.receive(info) }
            engine = e
            Task {
                await e.handshake()
                self.engineName = e.name.components(separatedBy: " ").prefix(2).joined(separator: " ")
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func receive(_ info: EngineInfo) {
        guard thinking else { return }
        let sign = searchingSide == .white ? 1 : -1
        if let m = info.mateIn { evalMate = m * sign }
        else if let cp = info.scoreCP { evalCP = cp * sign; evalMate = nil }
    }

    // MARK: Game flow

    /// The game a new-game request would start from, or the reason it can't.
    func preparedStart() -> Result<Game, Error> {
        switch settings.startFrom {
        case .standard, .endgame: return .success(Game())   // endgame positions are made at start
        case .custom:
            do { return .success(try Game.load(settings.startText)) } catch { return .failure(error) }
        }
    }

    /// The endgame being practised, if this game is an endgame drill.
    @Published private(set) var drill: Endgame?
    /// Where the current drill started, for Retry.
    private var drillStart: Position?

    func startNewGame() {
        guard case .success(let loaded) = preparedStart() else { return }
        var human: Side
        switch settings.colour {
        case .white: human = .white
        case .black: human = .black
        case .random: human = Bool.random() ? .white : .black
        case .sideToMove: human = loaded.current.sideToMove
        }
        if settings.startFrom == .endgame {
            // You have the pieces and the move; a fresh random position every time.
            if settings.colour == .sideToMove { human = .white }
            let start = settings.endgame.randomPosition(attacker: human)
            drill = settings.endgame
            drillStart = start
            begin(Game(start: start), human: human)
        } else {
            drill = nil
            drillStart = nil
            if settings.startFrom == .custom, loaded.result.isOver { rememberMyName(in: loaded, side: human) }
            begin(loaded, human: human, loaded: settings.startFrom == .custom)
        }
    }

    // MARK: Your names in loaded games

    private static let myNamesKey = "myPlayerNames"

    /// The side you played in a loaded game, if one of its players has a name you chose before.
    func mySide(in game: Game) -> Side? {
        let names = Set((UserDefaults.standard.stringArray(forKey: Self.myNamesKey) ?? []).map { $0.lowercased() })
        if let w = game.tags["White"]?.lowercased(), names.contains(w) { return .white }
        if let b = game.tags["Black"]?.lowercased(), names.contains(b) { return .black }
        return nil
    }

    /// Remembers the name you reviewed a game as, so the next game of yours picks your side.
    private func rememberMyName(in game: Game, side: Side) {
        guard let name = game.tags[side == .white ? "White" : "Black"], !name.isEmpty, name != "?" else { return }
        var names = UserDefaults.standard.stringArray(forKey: Self.myNamesKey) ?? []
        names.removeAll { $0.caseInsensitiveCompare(name) == .orderedSame }
        names.insert(name, at: 0)
        UserDefaults.standard.set(Array(names.prefix(5)), forKey: Self.myNamesKey)
    }

    // MARK: Review

    enum ReviewState: Equatable { case idle, running, failed(String) }

    /// The game came from a pasted FEN/PGN (it can be reviewed even if it isn't over).
    @Published private(set) var isLoadedGame = false
    @Published private(set) var reviewState: ReviewState = .idle
    /// The finished review, if it still matches the game (see `currentReview`).
    @Published private(set) var review: GameReview?
    /// Whose moves the review explains.
    @Published var reviewSide: Side = .white
    @Published var reviewLevel: ReviewLevel =
        ReviewLevel(rawValue: UserDefaults.standard.string(forKey: "reviewLevel") ?? "") ?? .beginner {
        didSet { UserDefaults.standard.set(reviewLevel.rawValue, forKey: "reviewLevel") }
    }
    let reviewer = GameReviewer()
    /// Writes the AI's explanation of the review.
    let writer = ReviewWriter()
    /// Keeps the board on the move the AI is writing about.
    private var writerSubscription: AnyCancellable?
    /// The move the board last followed the AI to. The board keeps following while it's still
    /// shown there; once you go to another move, it stays where you are.
    private var followedPly: Int?
    /// The board is on the move the AI is writing about.
    var isFollowingWriter: Bool {
        guard let p = writer.writingPly else { return false }
        return lineView == nil && shownPly == p + 1
    }

    private func writerMoved(to ply: Int?) {
        guard let ply else { followedPly = nil; return }
        let stillThere = followedPly.map { shownPly == $0 + 1 && lineView == nil } ?? true
        if stillThere { followedPly = ply; goTo(ply: ply + 1) }
    }

    /// Back to the move the AI is writing about, and keep following it.
    func followWriter() {
        guard let p = writer.writingPly else { return }
        followedPly = p
        goTo(ply: p + 1)
    }
    private var reviewTask: Task<Void, Never>?

    /// The review, only while it belongs to the game on the board (a take-back changes the game).
    var currentReview: GameReview? {
        guard let review, review.moves.count == game.moves.count,
              zip(review.moves, game.sans).allSatisfy({ $0.san == $1 }) else { return nil }
        return review
    }

    /// Finished games, and any loaded game with moves.
    var canReview: Bool {
        !game.moves.isEmpty && (result.isOver || isLoadedGame) && reviewState != .running
    }

    private var reviewGeneration = 0

    func startReview() {
        guard canReview else { return }
        cancelReview()
        reviewGeneration += 1
        let gen = reviewGeneration
        let g = game
        reviewState = .running
        reviewTask = Task { [weak self] in
            guard let self else { return }
            do {
                let r = try await reviewer.review(g)
                guard gen == reviewGeneration else { return }
                ReviewStore.save(r, for: g)
                ReviewStore.deleteExplanations(key: ReviewStore.key(for: g))
                writer.reset()
                review = r
                reviewState = .idle
            } catch {
                guard gen == reviewGeneration else { return }   // a newer review owns the state
                reviewState = error is CancellationError ? .idle : .failed(error.localizedDescription)
            }
            reviewTask = nil
        }
    }

    func cancelReview() {
        writer.stop()
        guard let task = reviewTask else { return }
        reviewGeneration += 1
        task.cancel()
        reviewer.stopSearch()
        reviewTask = nil
        reviewState = .idle
    }

    /// Plays the same endgame position again from the start.
    func retryDrill() {
        guard drill != nil, let start = drillStart else { return }
        begin(Game(start: start), human: humanSide)
    }

    /// A new random position for the same endgame.
    func newDrillPosition() {
        guard let drill else { return }
        let start = drill.randomPosition(attacker: humanSide)
        drillStart = start
        begin(Game(start: start), human: humanSide)
    }

    private func begin(_ start: Game, human: Side, loaded: Bool = false) {
        cancelSearch()
        cancelReview()
        isLoadedGame = loaded
        reviewSide = human
        review = ReviewStore.load(for: start)
        game = start
        viewPly = nil
        resetIDs()
        outOfBook = drill != nil   // no opening book in endgames
        takeBackActive = settings.takeBackAllowed
        activeSkillLevel = settings.skillLevel
        refreshAnalysis()
        evalCP = 0; evalMate = nil
        humanSide = human
        flipped = humanSide == .black
        showHome = false
        hasGame = true
        let gen = generation
        Task {
            await engine?.newGame(skillLevel: activeSkillLevel)
            guard gen == generation else { return }
            if !result.isOver && position.sideToMove != humanSide { requestEngineMove() }
        }
    }

    // MARK: Clipboard

    func copyFEN() {
        copy(shownPosition.fen, note: "FEN copied")
    }

    func copyPGN() {
        let engine = activeSkillLevel >= 20 ? engineLabel : "\(engineLabel) · Skill Level \(activeSkillLevel)"
        let pgn = game.pgn(white: humanSide == .white ? "You" : engine,
                           black: humanSide == .black ? "You" : engine)
        copy(pgn, note: "PGN copied")
    }

    /// Goes to Home. The current game stays and can be resumed.
    func goHome() { showHome = true }

    /// Home, set to start from the normal position.
    func openNewGame() {
        settings.startFrom = .standard
        if settings.colour == .sideToMove { settings.colour = .white }
        showHome = true
    }

    /// Home, set to start from a FEN/PGN. If the clipboard holds a readable one, it is filled in.
    func openPositionGame() {
        settings.startFrom = .custom
        if let clip = NSPasteboard.general.string(forType: .string), (try? Game.load(clip)) != nil {
            settings.startText = clip
        }
        showHome = true
    }

    /// Back to the game in progress.
    func resumeGame() { if hasGame { showHome = false } }

    private func copy(_ text: String, note: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Plays a human move; returns false if it is not legal now.
    @discardableResult
    func humanMove(_ m: Move) -> Bool {
        guard isHumanTurn, shownPosition.legalMoves().contains(m) else { return false }
        if isBrowsing { takeBack(to: shownPly) }
        apply(m)
        if !result.isOver { requestEngineMove() }
        return true
    }

    /// Makes the engine play its current best move immediately.
    func moveNow() {
        guard thinking else { return }
        engine?.stop()
    }

    func resign() {
        guard !result.isOver else { return }
        cancelSearch()
        game.resignation = humanSide
        objectWillChange.send()
    }

    /// Drops every move after `ply` so play continues from that position.
    private func takeBack(to ply: Int) {
        cancelSearch()
        game.truncate(toPly: ply)
        idSnapshots.removeSubrange((ply + 1)...)
        viewPly = nil
        refreshAnalysis()
        outOfBook = false   // the book may have moves again from here
        evalCP = 0; evalMate = nil
    }

    private func cancelSearch() {
        generation += 1
        if thinking { engine?.stop() }
        thinking = false
    }

    private func requestEngineMove() {
        guard let engine else { return }
        generation += 1
        let gen = generation
        thinking = true
        searchingSide = position.sideToMove
        let cmd = game.uciPositionCommand
        let ms = settings.thinkTimeMs
        let legal = position.legalMoves()
        let bookMove = settings.useBook && !outOfBook ? OpeningBook.shared?.pick(for: position) : nil
        if settings.useBook && bookMove == nil { outOfBook = true }
        Task {
            if let bookMove {
                try? await Task.sleep(for: .milliseconds(400))
                guard gen == generation else { return }
                thinking = false
                OpeningBook.shared?.recordPlayed(bookMove, in: position)
                apply(bookMove)
                return
            }
            // Only one legal move: play it straight away, like chess GUIs do.
            if legal.count == 1 {
                try? await Task.sleep(for: .milliseconds(350))
                guard gen == generation else { return }
                thinking = false
                apply(legal[0])
                return
            }
            let best = await engine.bestMove(position: cmd, maxMs: ms)
            guard gen == generation else { return }
            thinking = false
            if let best, let m = position.move(uci: best) { apply(m) }
        }
    }

    private static func ids(after m: Move, in before: Position, from old: [Int?]) -> [Int?] {
        var ids = old
        if before.isEnPassant(m) { ids[m.to + (before.sideToMove == .white ? -8 : 8)] = nil }
        if before.isCastling(m) {
            let (rf, rt) = m.to > m.from ? (m.from + 3, m.from + 1) : (m.from - 4, m.from - 1)
            ids[rt] = ids[rf]; ids[rf] = nil
        }
        ids[m.to] = ids[m.from]
        ids[m.from] = nil
        return ids
    }

    private func apply(_ m: Move) {
        let before = position
        let ids = Self.ids(after: m, in: before, from: idSnapshots.last!)
        game.play(m)
        idSnapshots.append(ids)
        viewPly = nil   // a new move always returns the board to the live position
        refreshAnalysis()
    }

    /// Rebuilds piece identities for every ply of `game` (it may come from a PGN).
    private func resetIDs() {
        var ids = [Int?](repeating: nil, count: 64)
        var next = 0
        for sq in 0..<64 where game.startPosition[sq] != nil { ids[sq] = next; next += 1 }
        idSnapshots = [ids]
        for (i, m) in game.moves.enumerated() {
            idSnapshots.append(Self.ids(after: m, in: game.positions[i], from: idSnapshots.last!))
        }
    }
}

/// Stockfish Skill Levels in plain words.
enum SkillLevel {
    static func description(_ level: Int) -> String {
        switch level {
        case ..<3: "Beginner"
        case 3...5: "Casual"
        case 6...9: "Club"
        case 10...13: "Strong"
        case 14...17: "Expert"
        case 18...19: "Master"
        default: "Maximum"
        }
    }
}
