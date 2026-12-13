import AppKit
import DesignSystem
import UI

/// Entry point. `--screenshots <dir>` renders every screen to PNG and exits;
/// otherwise the normal SwiftUI app starts.
@main
enum Main {
    static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--screenshots") {
            let dir = args.indices.contains(i + 1) ? args[i + 1] : FileManager.default.currentDirectoryPath + "/screenshots"
            let filter = args.firstIndex(of: "--only").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            let count = MainActor.assumeIsolated {
                ScreenshotRenderer.run(outputDirectory: URL(fileURLWithPath: dir), only: filter)
            }
            print("Rendered \(count) screenshots to \(dir)")
            exit(0)
        }
        if let i = args.firstIndex(of: "--icon") {
            let dir = args.indices.contains(i + 1) ? args[i + 1] : "AppIcon.appiconset"
            _ = NSApplication.shared
            MainActor.assumeIsolated { AppIconRenderer.writeIconSet(to: URL(fileURLWithPath: dir)) }
            exit(0)
        }
        FontRegistry.registerAll()
        BoardlightApp.main()
    }
}
