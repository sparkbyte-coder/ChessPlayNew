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

/// Soft grey-blue board colours.
enum Theme {
    static let lightSquare = Color(hex: 0xE8E4DD)
    static let darkSquare = Color(hex: 0x949EA9)
    static let arrowShaft = Color(hex: 0xE0B55F)
    static let arrowHead = Color(hex: 0xC8A150)
    static let evalBlack = Color(hex: 0x79818B)
    static let evalWhite = Color(hex: 0xE8E4DD)
    static let accent = Color(hex: 0xC8102E)
    static let coordinate = Color(hex: 0x8C8C8C)
    /// Last-move / selection highlight: #FFFF33 at 50% over the square.
    static let moveHighlight = Color(hex: 0xFFFF33)
    static let moveHighlightOpacity = 0.5

    /// Board corner radius as a fraction of the board width (≈12 px on a 720 px board).
    static let cornerRadiusRatio: CGFloat = 12.0 / 720.0
}

/// Light, dark, or whatever macOS is set to (the default).
enum AppAppearance: String, CaseIterable, Identifiable {
    case system = "System", light = "Light", dark = "Dark"
    var id: String { rawValue }
    static let defaultsKey = "appearance"

    /// Applies to every window, the Settings window included.
    func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

/// Backgrounds: the macOS colours in light mode; in dark mode a softer charcoal than the
/// near-black macOS defaults.
extension Theme {
    /// Behind everything (window, side panel, Home).
    static let canvas = adaptive(light: .windowBackgroundColor, dark: 0x2E3035)
    /// Panels on the canvas (board area, move list, engine lines).
    static let surface = adaptive(light: .textBackgroundColor, dark: 0x34363B)
    /// Cards inside panels (review cards, table).
    static let card = adaptive(light: .controlBackgroundColor, dark: 0x3C3F45)
    /// Home's bottom bar in dark mode (light mode keeps the system bar material).
    static let darkBar = Color(hex: 0x282A2E)

    private static func adaptive(light: NSColor, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            guard appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua else { return light }
            return NSColor(srgbRed: CGFloat((dark >> 16) & 0xFF) / 255, green: CGFloat((dark >> 8) & 0xFF) / 255,
                           blue: CGFloat(dark & 0xFF) / 255, alpha: 1)
        })
    }
}
