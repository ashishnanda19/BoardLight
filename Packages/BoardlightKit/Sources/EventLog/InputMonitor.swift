import CoreGraphics
import CoreMedia
import Foundation

/// A listen-only event tap for pointer, pen, scroll and "a key was pressed".
/// It needs the Input Monitoring permission and never changes or blocks an event.
public final class InputMonitor: @unchecked Sendable {
    private let handler: @Sendable (RawInput) -> Void
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?

    public init(handler: @escaping @Sendable (RawInput) -> Void) {
        self.handler = handler
    }

    /// Seconds on the host clock, the same clock the picture and voice are stamped with.
    public static func hostSeconds() -> Double {
        CMClockGetTime(CMClockGetHostTimeClock()).seconds
    }

    /// Returns false if macOS refused the tap (no Input Monitoring permission).
    public func start() -> Bool {
        let types: [CGEventType] = [
            .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
            .scrollWheel, .keyDown,
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let callback: CGEventTapCallBack = { _, type, event, context in
            let monitor = Unmanaged<InputMonitor>.fromOpaque(context!).takeUnretainedValue()
            monitor.receive(type, event)
            return Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                          eventsOfInterest: mask, callback: callback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        self.tap = tap

        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            guard let self, let tap = self.tap else { ready.signal(); return }
            self.runLoop = CFRunLoopGetCurrent()
            let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "app.boardlight.input"
        thread.start()
        ready.wait()
        return true
    }

    public func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoop { CFRunLoopStop(runLoop) }
        tap = nil
        runLoop = nil
    }

    private func receive(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        let now = Self.hostSeconds()
        let kind: InputEvent.Kind
        var button: InputEvent.Button?
        switch type {
        case .keyDown:
            // Deliberately nothing but the time: the key code and characters are never read.
            handler(RawInput(kind: .key, hostTime: now))
            return
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged: kind = .move
        case .leftMouseDown: (kind, button) = (.down, .left)
        case .leftMouseUp: (kind, button) = (.up, .left)
        case .rightMouseDown: (kind, button) = (.down, .right)
        case .rightMouseUp: (kind, button) = (.up, .right)
        case .otherMouseDown: (kind, button) = (.down, .other)
        case .otherMouseUp: (kind, button) = (.up, .other)
        case .scrollWheel: kind = .scroll
        default: return
        }
        // Pen tablets report as a mouse with the "tablet point" subtype.
        let isPen = event.getIntegerValueField(.mouseEventSubtype) == Int64(CGEventMouseSubtype.tabletPoint.rawValue)
        handler(RawInput(kind: kind, hostTime: now, location: event.location, isPen: isPen,
                         pressure: event.getDoubleValueField(.mouseEventPressure), button: button))
    }
}
