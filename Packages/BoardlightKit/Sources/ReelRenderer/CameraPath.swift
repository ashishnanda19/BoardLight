import CoreGraphics
import EventLog
import Foundation

/// What part of the recording is shown at each moment, eased from one view to the next.
/// Times are the recording's. Positions are shares of the picture, from its top left.
public struct CameraPath: Equatable, Sendable {
    public struct View: Equatable, Sendable {
        /// Centre.
        public var x: Double
        public var y: Double
        /// Share of the picture's width and height that is shown.
        public var width: Double
        public var height: Double

        /// A view of the given size centred as near to `x`, `y` as the picture's edges allow.
        static func at(_ x: Double, _ y: Double, width: Double, height: Double) -> View {
            View(x: min(max(x, width / 2), 1 - width / 2), y: min(max(y, height / 2), 1 - height / 2), width: width, height: height)
        }

        public var rect: CGRect { CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height) }

        static let whole = View(x: 0.5, y: 0.5, width: 1, height: 1)
    }

    public struct Move: Equatable, Sendable {
        public var time: TimeInterval
        public var view: View
    }

    public var start: View
    public var moves: [Move]
    /// How long a move takes.
    public var ease: TimeInterval

    public init(start: View, moves: [Move] = [], ease: TimeInterval = 0.6) {
        self.start = start
        self.moves = moves
        self.ease = ease
    }

    public static let whole = CameraPath(start: .whole)

    public func view(at time: TimeInterval) -> View {
        // Moves are in time order: find the last one that has begun.
        var low = 0, high = moves.count
        while low < high {
            let middle = (low + high) / 2
            if moves[middle].time <= time { low = middle + 1 } else { high = middle }
        }
        guard low > 0 else { return start }
        let move = moves[low - 1]
        let from = low > 1 ? moves[low - 2].view : start
        let t = min(1, max(0, (time - move.time) / ease))
        let p = t * t * (3 - 2 * t)
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * p }
        return View(x: mix(from.x, move.view.x), y: mix(from.y, move.view.y),
                    width: mix(from.width, move.view.width), height: mix(from.height, move.view.height))
    }
}

// MARK: - Zoom where the pen writes (SPEC 4.5)

extension CameraPath {
    static let zoomRange = 1.6...2.2
    /// The pen may rest this long before the picture zooms back out.
    static let zoomIdle: TimeInterval = 4
    /// Never change the zoom more often than this.
    static let zoomSpacing: TimeInterval = 2

    private struct Burst {
        var start, end: TimeInterval
        var box: CGRect
    }

    /// Strokes near each other in time and place, small enough to be shown zoomed in.
    private static func bursts(_ events: [InputEvent], _ strokes: [Stroke], maximumSpan: Double) -> [Burst] {
        let points = events.filter { $0.x != nil && $0.y != nil && ($0.type == .down || $0.type == .move || $0.type == .up) }
        var next = 0
        var result: [Burst] = []
        for stroke in strokes.sorted(by: { $0.start < $1.start }) {
            while next < points.count, points[next].t < stroke.start - 0.001 { next += 1 }
            var i = next
            var box: CGRect?
            while i < points.count, points[i].t <= stroke.end + 0.001 {
                let point = CGRect(x: min(max(points[i].x!, 0), 1), y: min(max(points[i].y!, 0), 1), width: 0, height: 0)
                box = box?.union(point) ?? point
                i += 1
            }
            guard let box else { continue }
            if let last = result.last, stroke.start - last.end <= zoomIdle {
                let joined = last.box.union(box)
                if max(joined.width, joined.height) <= maximumSpan {
                    result[result.count - 1] = Burst(start: last.start, end: max(last.end, stroke.end), box: joined)
                    continue
                }
            }
            result.append(Burst(start: stroke.start, end: stroke.end, box: box))
        }
        return result
    }

    /// Zooms in on writing, holds while it goes on, and zooms out when the pen rests or wanders off.
    public static func zoomingOnWriting(events: [InputEvent], strokes: [Stroke]) -> CameraPath {
        // A single click is not writing.
        let writing = bursts(events, strokes, maximumSpan: 0.5).filter { $0.end - $0.start >= 1 }
        let moving = events.filter { $0.type == .move && $0.x != nil }
        var wanted: [Move] = []
        for (i, burst) in writing.enumerated() {
            let zoom = min(zoomRange.upperBound, max(zoomRange.lowerBound, 1 / (max(burst.box.width, burst.box.height) + 0.12)))
            let view = View.at(burst.box.midX, burst.box.midY, width: 1 / zoom, height: 1 / zoom)
            wanted.append(Move(time: max(0, burst.start - 0.3), view: view))

            var out = burst.end + zoomIdle
            // Pointing somewhere off screen ends the close-up early.
            let near = view.rect.insetBy(dx: -0.05, dy: -0.05)
            if let away = moving.first(where: { $0.t > burst.end + 0.5 && $0.t < out && !near.contains(CGPoint(x: $0.x!, y: $0.y!)) }) {
                out = away.t
            }
            // If the next writing starts before there is time to zoom out, pan straight to it.
            if i + 1 == writing.count || writing[i + 1].start - 0.3 >= out + zoomSpacing {
                wanted.append(Move(time: out, view: .whole))
            }
        }

        var moves: [Move] = []
        for (i, move) in wanted.enumerated() {
            var move = move
            if let last = moves.last {
                if move.view == last.view { continue }
                move.time = max(move.time, last.time + zoomSpacing)
                // Too late to be worth it: the move after this one is already due.
                if i + 1 < wanted.count, wanted[i + 1].time <= move.time { continue }
            } else if move.view == .whole {
                continue
            }
            moves.append(move)
        }
        return CameraPath(start: .whole, moves: moves)
    }
}

// MARK: - The upright window of a reel (SPEC 4.4)

extension CameraPath {
    static let reframeSpacing: TimeInterval = 1.5

    /// A full-height window that follows the pen and pointer sideways during `range`.
    /// `aspect` is the recording's width over its height.
    public static func following(events: [InputEvent], strokes: [Stroke], range: ClosedRange<TimeInterval>,
                                 aspect: Double) -> CameraPath {
        // Clicks, such as picking a colour, are not writing and shouldn't move the window.
        let strokes = strokes.filter { $0.end - $0.start >= 0.4 }
        // An upright 9:16 window as tall as the recording, widened if lines of writing need it.
        let upright = min(1, 9.0 / 16.0 / aspect)
        let widest = bursts(events, strokes, maximumSpan: 0.65)
            .filter { $0.end >= range.lowerBound && $0.start <= range.upperBound }
            .map { Double($0.box.width) }.max() ?? 0
        let width = min(1, max(upright, min(widest + 0.08, 0.65)))

        let inside = events.filter { $0.x != nil && $0.type == .move && range.contains($0.t) }
        // With no pen or pointer to follow, a narrow window would cut the writing off: show it all.
        if inside.isEmpty { return .whole }
        let written = inside.filter { event in strokes.contains { event.t >= $0.start && event.t <= $0.end } }
        /// Where the action is just after `time`: the pen if it is writing, else the pointer.
        func action(after time: TimeInterval) -> Double? {
            func median(_ list: [InputEvent]) -> Double? {
                let xs = list.filter { $0.t >= time && $0.t <= time + reframeSpacing }.compactMap(\.x).sorted()
                // A few points at least: a single event says nothing about where the lesson is.
                return xs.count < 4 ? nil : xs[xs.count / 2]
            }
            return median(written) ?? median(inside)
        }
        func view(_ x: Double) -> View { View.at(x, 0.5, width: width, height: 1) }

        let first = (written.first ?? inside.first)?.t
        var current = view(first.flatMap(action) ?? 0.5)
        var path = CameraPath(start: current, ease: 0.7)
        var last = -Double.infinity
        var time = range.lowerBound
        while time <= range.upperBound {
            // Only move once the action leaves the middle half of the window.
            if time - last >= reframeSpacing, let x = action(after: time), abs(x - current.x) > width * 0.25 {
                let next = view(x)
                if abs(next.x - current.x) > 0.02 {
                    current = next
                    path.moves.append(Move(time: time, view: next))
                    last = time
                }
            }
            time += 0.25
        }
        return path
    }
}
