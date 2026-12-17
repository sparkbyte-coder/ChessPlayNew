import Foundation
import ChessCore

/// The opening names shipped in the app (Resources/openings.tsv, made by MakeBook from the
/// lichess list), read once.
enum OpeningNames {
    static let all: Openings = {
        guard let url = Bundle.main.url(forResource: "openings", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return Openings() }
        return Openings(positionsTSV: text)
    }()

    /// The game's opening, if it's in the list.
    static func classify(_ game: Game) -> (opening: Openings.Opening, ply: Int)? { all.classify(game) }
}
