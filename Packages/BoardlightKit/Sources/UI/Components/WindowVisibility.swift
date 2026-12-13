import AppKit
import SwiftUI

/// Reports when the window holding a view opens and closes. The menu bar panel keeps its views
/// alive while closed, so `onDisappear` can't be used to stop the microphone.
struct WindowVisibility: NSViewRepresentable {
    let shown: () -> Void
    let hidden: () -> Void

    func makeNSView(context: Context) -> Watcher { Watcher(shown: shown, hidden: hidden) }
    func updateNSView(_ view: Watcher, context: Context) {}

    final class Watcher: NSView {
        private let opened: () -> Void
        private let closed: () -> Void
        private var observers: [NSObjectProtocol] = []

        init(shown: @escaping () -> Void, hidden: @escaping () -> Void) {
            opened = shown
            closed = hidden
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else {
                closed()
                return
            }
            let center = NotificationCenter.default
            observers = [
                center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.opened() }
                },
                center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.closed() }
                },
            ]
            if window.isKeyWindow { DispatchQueue.main.async { [opened] in opened() } }
        }
    }
}
