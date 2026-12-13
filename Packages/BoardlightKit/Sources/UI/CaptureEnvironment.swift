import AppKit
import Capture

/// What the app asks macOS about before and between recordings. Tests replace it.
public struct CaptureEnvironment {
    public var permission: (CapturePermission) -> PermissionState
    public var request: @MainActor (CapturePermission) async -> Bool
    public var sources: @MainActor () async -> [CaptureSourceInfo]
    public var microphones: () -> [MicrophoneInfo]
    public var defaultMicrophoneID: () -> String?

    public init(permission: @escaping (CapturePermission) -> PermissionState,
                request: @escaping @MainActor (CapturePermission) async -> Bool,
                sources: @escaping @MainActor () async -> [CaptureSourceInfo],
                microphones: @escaping () -> [MicrophoneInfo],
                defaultMicrophoneID: @escaping () -> String?) {
        self.permission = permission
        self.request = request
        self.sources = sources
        self.microphones = microphones
        self.defaultMicrophoneID = defaultMicrophoneID
    }

    public static var live: CaptureEnvironment {
        CaptureEnvironment(
            permission: Permissions.state,
            request: { await Permissions.request($0) },
            sources: { (try? await CaptureCatalog.sources(excludingBundleID: Bundle.main.bundleIdentifier)) ?? [] },
            microphones: CaptureCatalog.microphones,
            defaultMicrophoneID: { CaptureCatalog.defaultMicrophoneID }
        )
    }

    // Shown by screenshots and previews.
    static let sampleSources = [
        CaptureSourceInfo(id: "sample:0", name: "Built-in Retina Display", detail: "3024 × 1964", isWindow: false),
        CaptureSourceInfo(id: "sample:1", name: "LG UltraFine", detail: "3840 × 2160", isWindow: false),
        CaptureSourceInfo(id: "sample:2", name: "Excalidraw", detail: "Safari window", isWindow: true),
    ]
    static let sampleMicrophones = ["MacBook Pro Microphone", "Boya BY-M1 (USB)", "AirPods Pro"]
        .map { MicrophoneInfo(id: $0, name: $0) }
    static let samplePermissions: [CapturePermission: PermissionState] = [
        .screenRecording: .granted, .microphone: .granted, .inputMonitoring: .notAsked, .camera: .notAsked,
    ]
}
