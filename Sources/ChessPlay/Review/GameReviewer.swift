import Foundation
import ChessCore

/// Reviews a whole game with its own Stockfish process: one search per position (depth 25,
/// at most 4 s), top two lines each, then ChessCore turns the evaluations into verdicts and
/// accuracy. A 33-move game (67 positions) takes at most about 4½ minutes.
@MainActor
final class GameReviewer: ObservableObject {
    /// How deep to search each position.
    struct Search {
        /// Target depth; nil searches for `maxMs` only.
        var depth: Int?
        /// Time cap per position: the search stops at the depth or at this time, whichever comes first.
        var maxMs: Int
        /// Positions reached by book moves are only checked briefly: book moves are never marked.
        var bookMs: Int
        /// The real review: depth 25, at most 4 s per position.
        static let full = Search(depth: 25, maxMs: 4_000, bookMs: 300)
        /// Quick 0.4 s per position, for the self-test.
        static let quick = Search(depth: nil, maxMs: 400, bookMs: 400)
        func goCommand(book: Bool) -> String {
            book ? "movetime \(bookMs)" : (depth.map { "depth \($0) " } ?? "") + "movetime \(maxMs)"
        }
    }
    var search = Search.full
    /// Two lines: the best move, and the second best to spot "only move" positions.
    /// (A third line costs depth and isn't used.)
    static let lineCount = 2

    /// Positions searched so far, and how many there are.
    @Published private(set) var done = 0
    @Published private(set) var total = 0
    /// Depth reached in the current search.
    @Published private(set) var currentDepth = 0
    /// When the review started, for the time-left estimate.
    @Published private(set) var startedAt = Date()
    /// Full searches done, the time they took, and the depth each reached.
    private var fullSearches = 0
    private var fullSearchTime: TimeInterval = 0
    private var depthsReached: [Int] = []
    private var bookCount = 0

    /// Estimated seconds left, once a few full searches are done.
    var secondsLeft: Double? {
        guard fullSearches >= 3, done < total else { return nil }
        let remaining = max(0, total - max(done, bookCount))
        return fullSearchTime / Double(fullSearches) * Double(remaining)
    }

    private var engine: UCIEngine?
    /// Latest exact info per line number for the search in progress.
    private var lines: [Int: EngineInfo] = [:]

    /// Reviews `game`. Throws `CancellationError` if the task is cancelled.
    func review(_ game: Game) async throws -> GameReview {
        let engine = try await startEngine()
        let positions = game.positions
        total = positions.count
        done = 0
        fullSearches = 0
        fullSearchTime = 0
        depthsReached = []
        startedAt = Date()
        let book = bookPlies(game)
        bookCount = book.count
        var evals: [PositionEval] = []

        for (i, pos) in positions.enumerated() {
            try Task.checkCancellation()
            // Position i comes before move i: if that's a book move, a short look is enough.
            evals.append(await evaluate(pos, ply: i, game: game, engine: engine, book: book.contains(i)))
            done = i + 1
        }
        // Record the typical depth reached (the self-test's timed searches record 0).
        let typical = depthsReached.isEmpty || search.depth == nil ? 0
            : depthsReached.sorted()[depthsReached.count / 2]
        return GameReview(game: game, evals: evals, bookPlies: book, engine: engine.name, depth: typical)
    }

    /// Ends the current search at once (its `bestmove` arrives, so the waiting review
    /// continues and sees it was cancelled). The engine stays running for the next review.
    func stopSearch() {
        engine?.stop()
    }

    private func startEngine() async throws -> UCIEngine {
        if let engine { return engine }
        guard let path = UCIEngine.findStockfish() else { throw EngineError.notFound }
        let e = try UCIEngine(path: path)
        e.onInfo = { [weak self] info in
            // Only exact scores with a line; bounds are mid-search guesses.
            guard let self else { return }
            if info.multipv == 1, let d = info.depth, d != self.currentDepth { self.currentDepth = d }
            guard !info.isBound, !info.pv.isEmpty, info.multipv <= Self.lineCount else { return }
            self.lines[info.multipv] = info
        }
        let cores = ProcessInfo.processInfo.activeProcessorCount
        // The game is over, so the review can use most of the Mac.
        await e.handshake(threads: max(1, cores - 1), hashMB: 512,
                          extraOptions: ["setoption name MultiPV value \(Self.lineCount)"])
        await e.newGame(skillLevel: 20)
        engine = e
        return e
    }

    private func evaluate(_ pos: Position, ply: Int, game: Game, engine: UCIEngine, book: Bool) async -> PositionEval {
        // Finished positions need no search.
        if pos.legalMoves().isEmpty {
            return PositionEval(score: EngineScore(finishedWith: pos.isInCheck ? pos.sideToMove.opposite : nil), lines: [])
        }
        if pos.hasInsufficientMaterial {
            return PositionEval(score: EngineScore(finishedWith: nil), lines: [])
        }
        lines = [:]
        currentDepth = 0
        let started = Date()
        let base = game.startPosition.fen == Position.startFEN ? "position startpos" : "position fen \(game.startPosition.fen)"
        let moves = game.moves.prefix(ply).map(\.uci).joined(separator: " ")
        _ = await engine.search(position: moves.isEmpty ? base : base + " moves " + moves,
                                go: search.goCommand(book: book))
        if !book {
            fullSearches += 1
            fullSearchTime += Date().timeIntervalSince(started)
            depthsReached.append(currentDepth)
        }

        // Scores come from the side to move's view; store them from White's.
        let sign = pos.sideToMove == .white ? 1 : -1
        let found: [EngineLine] = lines.keys.sorted().compactMap { k in
            let info = lines[k]!
            let score: EngineScore
            if let m = info.mateIn { score = EngineScore(mate: m * sign) }
            else if let cp = info.scoreCP { score = EngineScore(cp: cp * sign) }
            else { return nil }
            return EngineLine(score: score, uci: Array(info.pv.prefix(8)), from: pos)
        }
        return PositionEval(score: found.first?.score ?? EngineScore(cp: 0), lines: found)
    }

    /// Moves from the start that are in the opening book, up to the first that isn't.
    private func bookPlies(_ game: Game) -> Set<Int> {
        guard let book = OpeningBook.shared else { return [] }
        var out: Set<Int> = []
        for (i, m) in game.moves.enumerated() {
            guard book.entries(for: game.positions[i]).contains(where: { $0.move == m }) else { break }
            out.insert(i)
        }
        return out
    }
}
