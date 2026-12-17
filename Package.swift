// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ChessPlay",
    platforms: [.macOS(.v15)],
    targets: [
        .target(
            name: "ChessCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "ChessPlay",
            dependencies: ["ChessCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Builds Resources/book.bin from the CC0 lichess opening list in data/openings.
        .executableTarget(
            name: "MakeBook",
            dependencies: ["ChessCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "ChessCoreTests",
            dependencies: ["ChessCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
