import AppKit
import Combine
import DesignSystem
import SwiftUI
import UI

/// Shows the 3-2-1 countdown and the floating recording HUD in AppKit panels.
/// Both panels use `sharingType = .none`, so ScreenCaptureKit leaves them out of the recording.
@MainActor
final class RecordingOverlayController {
    private let model: AppModel
    private var hud: NSPanel?
    private var countdown: NSPanel?
    private var cancellable: AnyCancellable?

    init(model: AppModel) {
        self.model = model
        cancellable = model.$phase
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] phase in self?.update(phase) }
    }

    private func update(_ phase: RecordingPhase) {
        switch phase {
        case .idle:
            hideCountdown()
            hideHUD()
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

/// Borderless panels can't become key by default; the countdown needs key status for Esc.
private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private struct HUDRoot: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        RecordingHUD()
            .padding(Space.xs)
            .preferredColorScheme(model.appearance.colorScheme)
    }
}

private struct CountdownRoot: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        if case .countdown(let n) = model.phase {
            CountdownOverlay(number: n) { model.cancelCountdown() }
                .preferredColorScheme(model.appearance.colorScheme)
        }
    }
}
