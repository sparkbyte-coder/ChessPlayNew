import Foundation
import CryptoKit
import ChessCore

/// Saves game reviews in ~/Library/Application Support/ChessPlay/Reviews, one JSON file per game,
/// so reopening a game shows its review without running Stockfish again.
enum ReviewStore {
    private static var folder: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let dir = base.appendingPathComponent("ChessPlay/Reviews", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Same start position and same moves give the same key.
    static func key(for game: Game) -> String {
        let text = game.startPosition.fen + "|" + game.moves.map(\.uci).joined(separator: " ")
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func load(for game: Game) -> GameReview? {
        guard let url = folder?.appendingPathComponent(key(for: game) + ".json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(GameReview.self, from: data)
    }

    /// The AI's text for one side and level of a reviewed game.
    static func loadExplanation(key: String, side: Side, level: ReviewLevel) -> AIExplanation? {
        guard let url = folder?.appendingPathComponent(explanationName(key, side, level)),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(AIExplanation.self, from: data)
    }

    static func saveExplanation(_ e: AIExplanation, key: String) {
        guard let url = folder?.appendingPathComponent(explanationName(key, e.side, e.level)),
              let data = try? JSONEncoder().encode(e) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func deleteReview(key: String) {
        guard let url = folder?.appendingPathComponent(key + ".json") else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// The AI's move-by-move review for one side and level.
    static func loadWalkthrough(key: String, side: Side, level: ReviewLevel) -> AIWalkthrough? {
        guard let url = folder?.appendingPathComponent(walkthroughName(key, side, level)),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(AIWalkthrough.self, from: data)
    }

    static func saveWalkthrough(_ w: AIWalkthrough, key: String) {
        guard let url = folder?.appendingPathComponent(walkthroughName(key, w.side, w.level)),
              let data = try? JSONEncoder().encode(w) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private static func walkthroughName(_ key: String, _ side: Side, _ level: ReviewLevel) -> String {
        "\(key)-ai-walk-\(side == .white ? "white" : "black")-\(level.rawValue).json"
    }

    /// Removes the AI texts of a game (its Stockfish review was redone, so they may not fit).
    static func deleteExplanations(key: String) {
        guard let dir = folder, let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
        for f in files where f.hasPrefix(key + "-ai-") {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(f))
        }
    }

    private static func explanationName(_ key: String, _ side: Side, _ level: ReviewLevel) -> String {
        "\(key)-ai-\(side == .white ? "white" : "black")-\(level.rawValue).json"
    }

    static func save(_ review: GameReview, for game: Game) {
        guard let url = folder?.appendingPathComponent(key(for: game) + ".json"),
              let data = try? JSONEncoder().encode(review) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
