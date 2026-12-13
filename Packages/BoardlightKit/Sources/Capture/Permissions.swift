import AVFoundation
import CoreGraphics
import Foundation

public enum CapturePermission: String, CaseIterable, Sendable {
    case screenRecording, microphone, inputMonitoring, camera
}

public enum PermissionState: Sendable, Equatable {
    case granted, notGranted, notAsked
}

public enum Permissions {
    public static func state(_ permission: CapturePermission) -> PermissionState {
        switch permission {
        case .screenRecording:
            // macOS only says yes or no, so remember whether we have asked.
            CGPreflightScreenCaptureAccess() ? .granted : (hasAsked(permission) ? .notGranted : .notAsked)
        case .inputMonitoring:
            CGPreflightListenEventAccess() ? .granted : (hasAsked(permission) ? .notGranted : .notAsked)
        case .microphone: state(of: .audio)
        case .camera: state(of: .video)
        }
    }

    /// Shows the system prompt if macOS still allows one. Returns whether access is granted now.
    @discardableResult
    public static func request(_ permission: CapturePermission) async -> Bool {
        UserDefaults.standard.set(true, forKey: askedKey(permission))
        switch permission {
        case .screenRecording: return CGRequestScreenCaptureAccess()
        case .inputMonitoring: return CGRequestListenEventAccess()
        case .microphone: return await AVCaptureDevice.requestAccess(for: .audio)
        case .camera: return await AVCaptureDevice.requestAccess(for: .video)
        }
    }

    /// The pane of System Settings where this permission is switched on.
    public static func settingsURL(_ permission: CapturePermission) -> URL {
        let anchor = switch permission {
        case .screenRecording: "Privacy_ScreenCapture"
        case .microphone: "Privacy_Microphone"
        case .inputMonitoring: "Privacy_ListenEvent"
        case .camera: "Privacy_Camera"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }

    private static func askedKey(_ permission: CapturePermission) -> String { "asked.\(permission.rawValue)" }
    private static func hasAsked(_ permission: CapturePermission) -> Bool {
        UserDefaults.standard.bool(forKey: askedKey(permission))
    }

    private static func state(of media: AVMediaType) -> PermissionState {
        switch AVCaptureDevice.authorizationStatus(for: media) {
        case .authorized: .granted
        case .notDetermined: .notAsked
        default: .notGranted
        }
    }
}
