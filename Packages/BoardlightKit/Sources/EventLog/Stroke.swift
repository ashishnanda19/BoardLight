import Foundation

/// A moment the pen or mouse button was held down.
public struct Stroke: Equatable, Sendable {
    public var start: TimeInterval
    public var end: TimeInterval
    public init(start: TimeInterval, end: TimeInterval) {
        self.start = start
        self.end = end
    }
}

extension EventLogDocument {
    /// The times a mouse button or the pen was held down.
    public var strokes: [Stroke] {
        var result: [Stroke] = []
        var down: TimeInterval?
        var last: TimeInterval = 0
        for event in events {
            switch event.type {
            case .down:
                if down == nil { down = event.t }
                last = event.t
            case .move where down != nil:
                last = event.t
            case .up:
                if let start = down { result.append(Stroke(start: start, end: event.t)) }
                down = nil
            default:
                break
            }
        }
        // An "up" lost to a pause or the end of the recording.
        if let start = down { result.append(Stroke(start: start, end: last)) }
        return result
    }
}
