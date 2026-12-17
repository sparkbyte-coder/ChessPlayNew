import Foundation

/// Finds files from the project's `Resources` folder: inside the .app when built with
/// scripts/build_app.sh, or in the source tree when run with `swift run`.
enum AppResources {
    static func url(_ relativePath: String) -> URL? {
        let fm = FileManager.default
        if let base = Bundle.main.resourceURL {
            let url = base.appendingPathComponent(relativePath)
            if fm.fileExists(atPath: url.path) { return url }
        }
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources").appendingPathComponent(relativePath)
        return fm.fileExists(atPath: url.path) ? url : nil
    }
}
