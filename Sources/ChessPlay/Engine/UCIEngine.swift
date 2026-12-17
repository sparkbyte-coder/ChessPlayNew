import Foundation

/// One `info` line from the engine. Score is from the side to move's point of view.
struct EngineInfo {
    var depth: Int?
    var scoreCP: Int?
    var mateIn: Int?
    /// 1-based line number when the engine runs with MultiPV > 1.
    var multipv = 1
    /// True for aspiration-window results (`lowerbound` / `upperbound`), which aren't exact.
    var isBound = false
    var pv: [String] = []

    init?(line: String) {
        guard line.hasPrefix("info "), line.contains(" score ") else { return nil }
        let t = line.split(separator: " ").map(String.init)
        var i = 1
        while i < t.count {
            switch t[i] {
            case "depth": depth = Int(t[safe: i + 1] ?? ""); i += 2
            case "score":
                if t[safe: i + 1] == "cp" { scoreCP = Int(t[safe: i + 2] ?? "") }
                if t[safe: i + 1] == "mate" { mateIn = Int(t[safe: i + 2] ?? "") }
                i += 3
            case "multipv": multipv = Int(t[safe: i + 1] ?? "") ?? 1; i += 2
            case "lowerbound", "upperbound": isBound = true; i += 1
            case "pv": pv = Array(t[(i + 1)...]); i = t.count
            default: i += 1
            }
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

enum EngineError: LocalizedError {
    case notFound
    case failedToStart(String)
    var errorDescription: String? {
        switch self {
        case .notFound: return "Stockfish was not found. Run scripts/copy_stockfish.sh and rebuild, or install it with: brew install stockfish"
        case .failedToStart(let s): return "Could not start the engine: \(s)"
        }
    }
}

/// Talks to a UCI engine running as a child process.
/// All callbacks are delivered on the main queue.
final class UCIEngine {
    /// The copy bundled with the app (Resources/Engines) comes first; Homebrew is a fallback.
    static var searchPaths: [String] {
        [AppResources.url("Engines/stockfish")?.path].compactMap { $0 }
            + ["/opt/homebrew/bin/stockfish", "/usr/local/bin/stockfish"]
    }

    static func findStockfish() -> String? {
        searchPaths.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private var buffer = Data()
    private var waiters: [(prefix: String, resume: (String) -> Void)] = []

    private(set) var name = "Engine"
    /// Set CHESSPLAY_ENGINE_LOG=/path/to/file to record all engine traffic.
    private let log: FileHandle? = {
        guard let path = ProcessInfo.processInfo.environment["CHESSPLAY_ENGINE_LOG"] else { return nil }
        FileManager.default.createFile(atPath: path, contents: nil)
        return FileHandle(forWritingAtPath: path)
    }()

    private func record(_ s: String) {
        let t = String(format: "%9.3f ", Date().timeIntervalSince(Self.started))
        if let log, let d = (t + s + "\n").data(using: .utf8) { try? log.write(contentsOf: d) }
    }
    var onInfo: ((EngineInfo) -> Void)?
    /// Every line the engine prints (after `onInfo`).
    var onLine: ((String) -> Void)?

    init(path: String) throws {
        guard FileManager.default.isExecutableFile(atPath: path) else { throw EngineError.notFound }
        process.executableURL = URL(fileURLWithPath: path)
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            DispatchQueue.main.async { self?.receive(data) }
        }
        do { try process.run() } catch { throw EngineError.failedToStart(error.localizedDescription) }
    }

    deinit { quit() }

    func send(_ cmd: String) {
        guard process.isRunning, let d = (cmd + "\n").data(using: .utf8) else { return }
        record(">> " + cmd)
        try? input.fileHandleForWriting.write(contentsOf: d)
    }

    func quit() {
        output.fileHandleForReading.readabilityHandler = nil
        if process.isRunning {
            send("quit")
            let p = process
            DispatchQueue.global().asyncAfter(deadline: .now() + 1) { if p.isRunning { p.terminate() } }
        }
    }

    private func receive(_ data: Data) {
        buffer.append(data)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let line = String(data: lineData, encoding: .utf8)?.trimmingCharacters(in: .whitespaces) else { continue }
            handle(line)
        }
    }

    private func handle(_ line: String) {
        record("<< " + line)
        if line.hasPrefix("id name ") { name = String(line.dropFirst(8)) }
        if let info = EngineInfo(line: line) { onInfo?(info) }
        onLine?(line)
        if let i = waiters.firstIndex(where: { line.hasPrefix($0.prefix) }) {
            let w = waiters.remove(at: i)
            w.resume(line)
        }
    }

    /// Sends `cmd` (if any) and waits for the next line starting with `prefix`.
    @MainActor
    private func waitFor(_ prefix: String, after cmd: String?) async -> String {
        await withCheckedContinuation { cont in
            waiters.append((prefix, { cont.resume(returning: $0) }))
            if let cmd { send(cmd) }
        }
    }

    @MainActor
    func handshake(threads: Int = max(1, ProcessInfo.processInfo.activeProcessorCount / 2),
                   hashMB: Int = 256, extraOptions: [String] = []) async {
        _ = await waitFor("uciok", after: "uci")
        send("setoption name Threads value \(threads)")
        send("setoption name Hash value \(hashMB)")
        extraOptions.forEach(send)
        _ = await waitFor("readyok", after: "isready")
    }

    /// Starts a new game at the given Skill Level (0–20; 20 = full strength).
    @MainActor
    func newGame(skillLevel: Int = 20) async {
        send("setoption name UCI_LimitStrength value false")
        send("setoption name Skill Level value \(min(20, max(0, skillLevel)))")
        send("ucinewgame")
        _ = await waitFor("readyok", after: "isready")
    }

    private var searchID = 0
    private static let started = Date()

    /// Searches the given position and returns the best move in UCI notation.
    ///
    /// `maxMs` is an upper limit, not a fixed time: Stockfish gets a private clock
    /// (2× the limit plus a fifth of it per move) so its own time management decides
    /// how long to think — quick on easy moves, longer on critical ones — and a hard
    /// stop at `maxMs` guarantees it never goes over. Calibrated on Stockfish 19:
    /// quiet positions use ~25–40% of the limit, complex ones hit the cap.
    /// `maxMs == nil` searches until `stop()` is called.
    @MainActor
    func bestMove(position: String, maxMs: Int?) async -> String? {
        searchID += 1
        let id = searchID
        send(position)
        let go: String
        if let maxMs {
            let bank = 2 * maxMs, inc = maxMs / 5
            go = "go wtime \(bank) btime \(bank) winc \(inc) binc \(inc)"
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(maxMs)) { [weak self] in
                guard let self, self.searchID == id else { return }
                self.stop()
            }
        } else {
            go = "go infinite"
        }
        let line = await waitFor("bestmove", after: go)
        if searchID == id { searchID += 1 }   // disarm the hard stop
        let parts = line.split(separator: " ")
        guard parts.count >= 2, parts[1] != "(none)" else { return nil }
        return String(parts[1])
    }

    /// Searches `position` with the given `go` arguments (e.g. "depth 24 movetime 30000") and
    /// returns when the engine answers `bestmove`. The `info` lines arrive through `onInfo` meanwhile.
    @MainActor
    func search(position: String, go: String) async -> String {
        send(position)
        return await waitFor("bestmove", after: "go \(go)")
    }

    /// Ends the current search early; the pending `bestMove` call still returns.
    func stop() { send("stop") }
}
