import SwiftUI
import ChessCore

// Small pieces used by the Home screen.

struct SetupHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(LinearGradient(colors: [Theme.lightSquare, Theme.darkSquare], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 48, height: 48)
                .overlay(PieceView(piece: Piece(.knight, .white), size: 40))
                .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 22, weight: .bold))
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

/// A White / Black / Random choice tile. `toMove` tags the side to move in a loaded position.
struct ColourTile<Icon: View>: View {
    @ObservedObject var controller: GameController
    let choice: ColourChoice
    var toMove = false
    @ViewBuilder var icon: Icon

    var body: some View {
        ChoiceTile(selected: controller.settings.colour == choice, height: 88,
                   action: { controller.settings.colour = choice }) {
            VStack(spacing: 6) {
                icon
                Text(choice.rawValue).font(.system(size: 12.5, weight: .medium))
            }
        }
        .overlay(alignment: .topLeading) {
            if toMove {
                Text("to move")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
    }
}

extension ColourTile where Icon == PieceView {
    init(controller: GameController, side: Side, toMove: Bool = false) {
        self.init(controller: controller, choice: side == .white ? .white : .black, toMove: toMove) {
            PieceView(piece: Piece(.king, side), size: 40)
        }
    }
}

struct StatusPill: View {
    let text: String
    let icon: String
    let color: Color

    var body: some View {
        Label(text, systemImage: icon)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(color.opacity(0.1)))
    }
}

extension GameController {
    var opponentLine: String {
        "vs \(engineName) · \(settings.skillLevel >= 20 ? "full strength" : "level \(settings.skillLevel)")"
    }
}
