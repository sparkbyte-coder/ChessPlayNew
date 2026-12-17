import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

/// How the last move is marked on the board.
enum LastMoveStyle: String, CaseIterable, Identifiable {
    case highlight = "Highlight Squares", arrow = "Arrow", both = "Both"
    var id: String { rawValue }
    var showsHighlight: Bool { self != .arrow }
    var showsArrow: Bool { self != .highlight }
}

/// The classic wooden board colours used by many open-source chess programs.
enum Theme {
    static let lightSquare = Color(hex: 0xF0D9B5)
    static let darkSquare = Color(hex: 0xB58863)
    static let arrowShaft = Color(hex: 0xE0B55F)
    static let arrowHead = Color(hex: 0xC8A150)
    static let evalBlack = Color(hex: 0x5C4A3A)
    static let evalWhite = Color(hex: 0xF0D9B5)
    static let accent = Color(hex: 0xC8102E)
    static let coordinate = Color(hex: 0x8C8C8C)
    /// Last-move / selection highlight: #FFFF33 at 50% over the square.
    static let moveHighlight = Color(hex: 0xFFFF33)
    static let moveHighlightOpacity = 0.5

    /// Board corner radius as a fraction of the board width (≈12 px on a 720 px board).
    static let cornerRadiusRatio: CGFloat = 12.0 / 720.0
}
