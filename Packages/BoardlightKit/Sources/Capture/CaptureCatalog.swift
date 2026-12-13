import AppKit
import AVFoundation
import ScreenCaptureKit

/// A display or window that can be recorded.
public struct CaptureSourceInfo: Identifiable, Hashable, @unchecked Sendable {
    /// "display:1" or "window:4242".
    public let id: String
    public let name: String
    public let detail: String
    public let isWindow: Bool
    public let thumbnail: CGImage?

    public init(id: String, name: String, detail: String, isWindow: Bool, thumbnail: CGImage? = nil) {
        self.id = id
        self.name = name
        self.detail = detail
        self.isWindow = isWindow
        self.thumbnail = thumbnail
    }

    public static func displayID(_ id: CGDirectDisplayID) -> String { "display:\(id)" }
    public static func windowID(_ id: CGWindowID) -> String { "window:\(id)" }
}

public struct MicrophoneInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public enum CaptureCatalog {
    private static let systemOwners: Set<String> = [
        "com.apple.dock", "com.apple.WindowManager", "com.apple.controlcenter", "com.apple.notificationcenterui",
    ]

    public static func microphones() -> [MicrophoneInfo] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified)
            .devices
            .map { MicrophoneInfo(id: $0.uniqueID, name: $0.localizedName) }
    }

    public static var defaultMicrophoneID: String? { AVCaptureDevice.default(for: .audio)?.uniqueID }

    /// Displays first, then ordinary app windows. Needs Screen Recording permission.
    @MainActor
    public static func sources(excludingBundleID own: String?, maximumWindows: Int = 8) async throws -> [CaptureSourceInfo] {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        var result: [CaptureSourceInfo] = []

        let screenNames: [CGDirectDisplayID: String] = Dictionary(NSScreen.screens.compactMap { screen in
            (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID)
                .map { ($0, screen.localizedName) }
        }, uniquingKeysWith: { first, _ in first })

        let mainID = CGMainDisplayID()
        for display in content.displays.sorted(by: { ($0.displayID == mainID ? 0 : 1) < ($1.displayID == mainID ? 0 : 1) }) {
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let scale = CGFloat(filter.pointPixelScale)
            result.append(CaptureSourceInfo(
                id: CaptureSourceInfo.displayID(display.displayID),
                name: screenNames[display.displayID] ?? "Display",
                detail: "\(Int(filter.contentRect.width * scale)) × \(Int(filter.contentRect.height * scale))",
                isWindow: false,
                thumbnail: await thumbnail(filter)
            ))
        }

        let windows = content.windows.filter { window in
            guard let app = window.owningApplication, let title = window.title, !title.isEmpty else { return false }
            return window.windowLayer == 0 && window.frame.width >= 240 && window.frame.height >= 180
                && app.bundleIdentifier != own && !systemOwners.contains(app.bundleIdentifier)
        }
        for window in windows.prefix(maximumWindows) {
            let filter = SCContentFilter(desktopIndependentWindow: window)
            result.append(CaptureSourceInfo(
                id: CaptureSourceInfo.windowID(window.windowID),
                name: window.title ?? "Window",
                detail: "\(window.owningApplication?.applicationName ?? "App") window",
                isWindow: true,
                thumbnail: await thumbnail(filter)
            ))
        }
        return result
    }

    private static func thumbnail(_ filter: SCContentFilter) async -> CGImage? {
        let size = filter.contentRect.size
        guard size.width > 0, size.height > 0 else { return nil }
        let configuration = SCStreamConfiguration()
        let scale = 224 / size.width
        configuration.width = 224
        configuration.height = max(2, Int(size.height * scale))
        configuration.showsCursor = false
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }
}

/// Runs the microphone only to show how loud it is (menu bar panel).
public final class MicrophoneLevelMonitor: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.boardlight.level")
    private var session: AVCaptureSession?
    private var deviceID: String?
    private let lock = NSLock()
    private var latest = 0.0

    public var level: Double { lock.withLock { latest } }

    public func start(deviceID: String?) {
        queue.async { [self] in
            if session != nil, self.deviceID == deviceID { return }
            session?.stopRunning()
            session = nil
            guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
                  let device = deviceID.flatMap(AVCaptureDevice.init(uniqueID:)) ?? AVCaptureDevice.default(for: .audio),
                  let input = try? AVCaptureDeviceInput(device: device) else { return }
            let session = AVCaptureSession()
            let output = AVCaptureAudioDataOutput()
            output.setSampleBufferDelegate(self, queue: queue)
            guard session.canAddInput(input), session.canAddOutput(output) else { return }
            session.addInput(input)
            session.addOutput(output)
            session.startRunning()
            self.session = session
            self.deviceID = deviceID
        }
    }

    public func stop() {
        queue.async { [self] in
            session?.stopRunning()
            session = nil
            lock.withLock { latest = 0 }
        }
    }

    public func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let value = Self.level(of: connection)
        lock.withLock { latest = value }
    }

    /// Decibels (-50 and below is silence) as 0...1.
    static func level(of connection: AVCaptureConnection) -> Double {
        let power = connection.audioChannels.first?.averagePowerLevel ?? -160
        return Double(min(1, max(0, (power + 50) / 50)))
    }
}
