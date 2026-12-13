import CoreText
import Foundation

/// Registers the bundled fonts for this process. Call once at launch (and in previews).
public enum FontRegistry {
    private static var registered = false
    private static let lock = NSLock()

    @discardableResult
    public static func registerAll() -> [String] {
        lock.lock(); defer { lock.unlock() }
        guard !registered else { return [] }
        registered = true
        var failures: [String] = []
        for face in FontFace.allCases {
            guard let url = Bundle.module.url(forResource: face.rawValue, withExtension: "ttf", subdirectory: "Fonts") else {
                failures.append("\(face.rawValue): missing from bundle")
                continue
            }
            var error: Unmanaged<CFError>?
            if !CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
                let message = error?.takeRetainedValue().localizedDescription ?? "unknown error"
                // Already registered is fine (previews register more than once).
                if !message.contains("already") { failures.append("\(face.rawValue): \(message)") }
            }
        }
        return failures
    }

    /// URLs of the bundled OFL licence files, shown in Settings > About.
    public static var licenseURLs: [URL] {
        Bundle.module.urls(forResourcesWithExtension: "txt", subdirectory: "Fonts/Licenses") ?? []
    }
}
