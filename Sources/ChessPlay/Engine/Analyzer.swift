import Foundation
import ChessCore

/// One of the engine's best lines for the analysed position.
struct AnalysisLine: Identifiable, Equatable {
    /// 1-based rank (1 = best).
    let id: Int
    /// Score from White's point of view.
    let cp: Int
    let mate: Int?
    let depth: Int
    /// The line in SAN, starting with the move from the analysed position.
    let sans: [String]
}

/// A second Stockfish process that analyses whatever position is on the board,
/// separate from the one playing so the hints never change how it plays.
@MainActor
final class Analyzer: ObservableObject {
    static let lineCount = 3

    /// Best lines, best first (up to `lineCount`).
    @Published private(set) var lines: [AnalysisLine] = []
    /// The position the lines belong to.
    @Published private(set) var position: Position?
    @Published private(set) var errorMessage: String?

    private var engine: UCIEngine?
    private var ready = false
    private var searching = false
    /// A `stop` was sent; info lines until `bestmove` belong to the old search.
    private var stopping = false
    private var pending: (command: String, position: Position)?
    /// Collected info, published at most every 120 ms so the panel doesn't redraw per line.
    private var buffer: [Int: AnalysisLine] = [:]
    private var flushScheduled = false

    /// Analyses `position` (reached by the UCI `command`) until told otherwise.
    func analyze(command: String, position: Position) {
        if self.position?.fen == position.fen, searching || pending != nil { return }
        pending = (command, position)
        self.position = position
        lines = []
        buffer = [:]
        guard let engine = startEngineIfNeeded(), ready else { return }
        if searching {
            if !stopping { stopping = true; engine.stop() }
        } else {
            startPending()
        }
    }

    /// Stops analysing and clears the lines.
    func stop() {
        pending = nil
        position = nil
        lines = []
        buffer = [:]
        if searching && !stopping { stopping = true; engine?.stop() }
    }

    private func startEngineIfNeeded() -> UCIEngine? {
        if let engine { return engine }
        guard let path = UCIEngine.findStockfish() else {
            errorMessage = EngineError.notFound.errorDescription
            return nil
        }
        do {
            let e = try UCIEngine(path: path)
            e.onInfo = { [weak self] info in self?.receive(info) }
            e.onLine = { [weak self] line in
                if line.hasPrefix("bestmove") { self?.searchEnded() }
            }
            engine = e
            Task {
                // A small share of the CPU: the playing engine keeps most of it.
                let cores = ProcessInfo.processInfo.activeProcessorCount
                await e.handshake(threads: max(1, cores / 4), hashMB: 128,
                                  extraOptions: ["setoption name MultiPV value \(Self.lineCount)"])
                ready = true
                startPending()
            }
            return e
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    private func searchEnded() {
        searching = false
        stopping = false
        startPending()
    }

    private func startPending() {
        guard ready, !searching, let p = pending, let engine else { return }
        pending = nil
        // Nothing to analyse in checkmate or stalemate.
        guard !p.position.legalMoves().isEmpty else { return }
        engine.send(p.command)
        engine.send("go infinite")
        searching = true
    }

    private func receive(_ info: EngineInfo) {
        guard searching, !stopping, !info.isBound, let pos = position, !info.pv.isEmpty,
              info.multipv <= Self.lineCount else { return }
        // Convert the UCI line to SAN by playing it out.
        var p = pos
        var sans: [String] = []
        for uci in info.pv.prefix(12) {
            guard let m = p.move(uci: uci) else { break }
            sans.append(p.san(m))
            p = p.applying(m)
        }
        guard !sans.isEmpty else { return }
        let sign = pos.sideToMove == .white ? 1 : -1
        buffer[info.multipv] = AnalysisLine(id: info.multipv,
                                            cp: (info.scoreCP ?? 0) * sign,
                                            mate: info.mateIn.map { $0 * sign },
                                            depth: info.depth ?? 0,
                                            sans: sans)
        scheduleFlush()
    }

    private func scheduleFlush() {
        guard !flushScheduled else { return }
        flushScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(120)) { [weak self] in
            guard let self else { return }
            flushScheduled = false
            // Lines come in per depth: drop any that fell behind the best line's depth by more than one.
            let top = buffer[1]?.depth ?? 0
            lines = buffer.values
                .filter { $0.depth >= top - 1 }
                .sorted { $0.id < $1.id }
        }
    }
}

extension AnalysisLine {
    /// "+0.42", "−1.30", "M3", "−M5" (White's point of view).
    var scoreText: String {
        if let mate { return (mate > 0 ? "M" : "−M") + "\(abs(mate))" }
        let v = Double(abs(cp)) / 100
        return (cp > 0 ? "+" : cp < 0 ? "−" : "") + String(format: "%.2f", v)
    }

    var whiteBetter: Bool { mate.map { $0 > 0 } ?? (cp >= 0) }

    /// The line with move numbers, e.g. "12... Nc6 13. d4 exd4".
    func text(from position: Position) -> String {
        var number = position.fullmoveNumber
        var white = position.sideToMove == .white
        var parts: [String] = []
        for (i, san) in sans.enumerated() {
            if white { parts.append("\(number). \(san)") }
            else if i == 0 { parts.append("\(number)... \(san)") }
            else { parts.append(san) }
            if !white { number += 1 }
            white.toggle()
        }
        return parts.joined(separator: " ")
    }
}
