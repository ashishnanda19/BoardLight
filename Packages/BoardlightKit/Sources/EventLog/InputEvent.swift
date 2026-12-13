import CoreGraphics
import Foundation

/// One entry in events.json. A key event carries only its time: which key was pressed is never read.
public struct InputEvent: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case move, down, up, scroll, key }
    public enum Source: String, Codable, Sendable { case pen, mouse }
    public enum Button: String, Codable, Sendable { case left, right, other }

    /// Seconds on the video's timeline.
    public var t: Double
    public var type: Kind
    /// Position relative to the captured area: (0, 0) top left, (1, 1) bottom right.
    public var x: Double?
    public var y: Double?
    public var source: Source?
    /// Pen pressure, 0...1.
    public var pressure: Double?
    public var button: Button?

    public init(t: Double, type: Kind, x: Double? = nil, y: Double? = nil, source: Source? = nil, pressure: Double? = nil, button: Button? = nil) {
        self.t = t
        self.type = type
        self.x = x
        self.y = y
        self.source = source
        self.pressure = pressure
        self.button = button
    }
}

public struct EventLogDocument: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public struct Capture: Codable, Equatable, Sendable {
        public var width: Int
        public var height: Int
        public init(width: Int, height: Int) {
            self.width = width
            self.height = height
        }
    }

    public var version: Int
    public var capture: Capture
    public var events: [InputEvent]

    public init(capture: Capture, events: [InputEvent]) {
        self.version = Self.currentVersion
        self.capture = capture
        self.events = events
    }

    public func write(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    public static func read(from url: URL) throws -> EventLogDocument {
        try JSONDecoder().decode(EventLogDocument.self, from: Data(contentsOf: url))
    }
}

/// An input event as it arrives, before it is placed on the video timeline.
public struct RawInput: Sendable {
    public var kind: InputEvent.Kind
    public var hostTime: Double
    /// Global display coordinates in points, origin at the top left of the main display.
    public var location: CGPoint
    public var isPen: Bool
    public var pressure: Double
    public var button: InputEvent.Button?

    public init(kind: InputEvent.Kind, hostTime: Double, location: CGPoint = .zero, isPen: Bool = false, pressure: Double = 0, button: InputEvent.Button? = nil) {
        self.kind = kind
        self.hostTime = hostTime
        self.location = location
        self.isPen = isPen
        self.pressure = pressure
        self.button = button
    }
}

/// Collects input during a recording. Thread safe.
public final class EventCollector: @unchecked Sendable {
    /// Pointer moves closer together than this are dropped (pens report about 200 times a second).
    public static let minimumMoveInterval = 1.0 / 60

    private let lock = NSLock()
    private var area: CGRect
    /// Events with `t` still in host time.
    private var pending: [InputEvent] = []
    private var lastMove = -Double.infinity
    private var lastPen = -Double.infinity

    public init(area: CGRect) {
        self.area = area
    }

    /// The captured area in global points. A recorded window can move, so this is updated.
    public func setArea(_ rect: CGRect) {
        lock.withLock { area = rect }
    }

    public func add(_ raw: RawInput) {
        lock.withLock {
            if raw.kind == .key {
                pending.append(InputEvent(t: raw.hostTime, type: .key))
                return
            }
            if raw.isPen { lastPen = raw.hostTime }
            if raw.kind == .move {
                guard raw.hostTime - lastMove >= Self.minimumMoveInterval else { return }
                lastMove = raw.hostTime
            }
            guard area.width > 0, area.height > 0 else { return }
            func rounded(_ value: Double) -> Double { (value * 10_000).rounded() / 10_000 }
            pending.append(InputEvent(
                t: raw.hostTime,
                type: raw.kind,
                x: rounded((raw.location.x - area.minX) / area.width),
                y: rounded((raw.location.y - area.minY) / area.height),
                source: raw.isPen ? .pen : .mouse,
                pressure: raw.isPen ? rounded(raw.pressure) : nil,
                button: raw.button
            ))
        }
    }

    public func penWasActive(since hostTime: Double) -> Bool {
        lock.withLock { lastPen >= hostTime }
    }

    /// Events placed on the video timeline. Anything during a pause is left out.
    public func events(on timeline: RecordingTimeline) -> [InputEvent] {
        let snapshot = lock.withLock { pending }
        return snapshot.compactMap { event in
            guard let t = timeline.videoTime(atHost: event.t) else { return nil }
            var placed = event
            placed.t = (t * 1000).rounded() / 1000
            return placed
        }
    }
}
