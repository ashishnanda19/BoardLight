import AppKit
import AVFoundation
import Capture
import Combine
import DesignSystem
import SwiftUI
import UI

/// Shows the 3-2-1 countdown, the floating recording HUD and the webcam bubble in AppKit panels.
///
/// The recorder leaves all of Boardlight's windows out of a display recording, except the webcam
/// bubble. `sharingType = .none` alone isn't enough: ScreenCaptureKit ignores it on macOS 15.
@MainActor
final class RecordingOverlayController {
    private let model: AppModel
    private var hud: NSPanel?
    private var countdown: NSPanel?
    private var cancellable: AnyCancellable?
    private var webcam: WebcamBubble?

    init(model: AppModel) {
        self.model = model
        cancellable = model.$phase
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] phase in self?.update(phase) }
        model.showWebcam = { [weak self] in await self?.showWebcam() }
    }

    /// Puts the bubble on the display being recorded and returns its window.
    private func showWebcam() async -> CGWindowID? {
        let displayID = model.currentSource?.id.split(separator: ":").last.flatMap { UInt32($0) }
        let screen = NSScreen.screens.first {
            $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID == displayID
        } ?? NSScreen.main
        webcam?.close()
        webcam = screen.flatMap { WebcamBubble(on: $0) }
        guard let webcam else {
            model.show("The webcam couldn't be started, so this class has no webcam bubble.", kind: .info)
            return nil
        }
        // Give the window server a moment to know about the new window.
        try? await Task.sleep(for: .milliseconds(250))
        return webcam.windowID
    }

    private func update(_ phase: RecordingPhase) {
        switch phase {
        case .idle, .saving:
            hideCountdown()
            hideHUD()
            webcam?.close()
            webcam = nil
        case .starting:
            hideCountdown()
        case .countdown(let n):
            showCountdown(n)
        case .recording, .paused:
            hideCountdown()
            showHUD()
        }
    }

    // MARK: HUD

    private func showHUD() {
        if hud == nil {
            let host = NSHostingView(rootView: HUDRoot().environmentObject(model))
            host.layoutSubtreeIfNeeded()
            let size = host.fittingSize
            let panel = NSPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.contentView = host
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = .floating
            panel.isMovableByWindowBackground = true
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.sharingType = .none
            if let screen = NSScreen.main {
                let frame = screen.visibleFrame
                panel.setFrameOrigin(CGPoint(x: frame.maxX - size.width - 24, y: frame.maxY - size.height - 16))
            }
            hud = panel
        }
        hud?.orderFrontRegardless()
    }

    private func hideHUD() {
        hud?.orderOut(nil)
        hud = nil
    }

    // MARK: Countdown

    private func showCountdown(_ n: Int) {
        if countdown == nil, let screen = NSScreen.main {
            let host = NSHostingView(rootView: CountdownRoot().environmentObject(model))
            let panel = KeyPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.contentView = host
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.sharingType = .none
            panel.setFrame(screen.frame, display: true)
            countdown = panel
        }
        countdown?.makeKeyAndOrderFront(nil)
    }

    private func hideCountdown() {
        countdown?.orderOut(nil)
        countdown = nil
    }
}

/// A small round, mirrored camera picture that can be dragged out of the way.
@MainActor
private final class WebcamBubble {
    private static let side: CGFloat = 180
    private let panel: NSPanel
    private let session = AVCaptureSession()

    var windowID: CGWindowID { CGWindowID(panel.windowNumber) }

    init?(on screen: NSScreen) {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
              let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return nil }
        session.addInput(input)

        let side = Self.side
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.frame = CGRect(x: 0, y: 0, width: side, height: side)
        preview.cornerRadius = side / 2
        preview.masksToBounds = true
        preview.borderWidth = 3
        preview.borderColor = NSColor(Palette.ink).cgColor
        if let connection = preview.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        let view = NSView(frame: preview.frame)
        view.layer = preview
        view.wantsLayer = true

        let visible = screen.visibleFrame
        panel = NSPanel(contentRect: CGRect(x: visible.maxX - side - 24, y: visible.minY + 24, width: side, height: side),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = view
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.orderFrontRegardless()

        let session = session
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
    }

    func close() {
        let session = session
        DispatchQueue.global(qos: .userInitiated).async { session.stopRunning() }
        panel.orderOut(nil)
    }
}

/// Borderless panels can't become key by default; the countdown needs key status for Esc.
private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private struct HUDRoot: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        RecordingHUD()
            .padding(Space.xs)
            .preferredColorScheme(.light)
    }
}

private struct CountdownRoot: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        if case .countdown(let n) = model.phase {
            CountdownOverlay(number: n) { model.cancelCountdown() }
                .preferredColorScheme(.light)
        }
    }
}
