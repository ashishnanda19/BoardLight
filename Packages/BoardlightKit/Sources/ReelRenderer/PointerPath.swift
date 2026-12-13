import CoreGraphics
import EventLog
import Foundation

/// The pointer as it is drawn: smoothed, and gone while it rests (SPEC 4.5).
public struct PointerPath: Sendable {
    private struct Sample: Sendable {
        var time: TimeInterval
        var x, y: Double
    }

    private let samples: [Sample]
    private let strokes: [Stroke]
    static let restBeforeHiding: TimeInterval = 1.5

    public init(events: [InputEvent]) {
        samples = events.compactMap { event in
            guard let x = event.x, let y = event.y, event.type != .scroll, event.type != .key else { return nil }
            return Sample(time: event.t, x: x, y: y)
        }.sorted { $0.time < $1.time }
        strokes = EventLogDocument(capture: .init(width: 1, height: 1), events: events).strokes
    }

    /// The index of the first sample after `time`.
    private func index(after time: TimeInterval) -> Int {
        var low = 0, high = samples.count
        while low < high {
            let middle = (low + high) / 2
            if samples[middle].time <= time { low = middle + 1 } else { high = middle }
        }
        return low
    }

    private func raw(at time: TimeInterval) -> CGPoint? {
        let after = index(after: time)
        guard after > 0 else { return nil }
        let a = samples[after - 1]
        // Glide between close samples; a long gap means the pointer sat still.
        if after < samples.count, samples[after].time - a.time < 0.25 {
            let b = samples[after]
            let p = (time - a.time) / max(b.time - a.time, 0.0001)
            return CGPoint(x: a.x + (b.x - a.x) * p, y: a.y + (b.y - a.y) * p)
        }
        return CGPoint(x: a.x, y: a.y)
    }

    /// Where to draw the pointer at `time`, or nil if it should not be seen.
    public func position(at time: TimeInterval) -> CGPoint? {
        guard let centre = raw(at: time) else { return nil }
        let drawing = strokes.contains { time >= $0.start && time <= $0.end }
        if !drawing {
            let recent = samples[index(after: time - Self.restBeforeHiding)..<index(after: time)]
            guard let first = recent.first, recent.contains(where: { abs($0.x - first.x) > 0.003 || abs($0.y - first.y) > 0.003 }) else {
                return nil
            }
        }
        let around = [-0.08, -0.04, 0, 0.04, 0.08].map { raw(at: time + $0) ?? centre }
        return CGPoint(x: around.map(\.x).reduce(0, +) / Double(around.count), y: around.map(\.y).reduce(0, +) / Double(around.count))
    }

    public func isDown(at time: TimeInterval) -> Bool {
        strokes.contains { time >= $0.start && time <= $0.end }
    }
}
