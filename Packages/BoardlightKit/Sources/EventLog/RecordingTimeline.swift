import Foundation

/// Maps the Mac's host clock to positions in the recorded video, leaving out paused stretches.
/// Picture, voice and input events all go through one timeline, so they stay in step.
public struct RecordingTimeline: Sendable {
    private struct Segment {
        let hostStart: Double
        var hostEnd: Double?
        /// Video time at which this segment begins.
        let videoStart: Double
    }

    private var segments: [Segment] = []
    private var stopped = false

    public init() {}

    public var hasStarted: Bool { !segments.isEmpty }
    public var isPaused: Bool { !stopped && segments.last?.hostEnd != nil }

    public mutating func start(at host: Double) {
        guard segments.isEmpty else { return }
        segments.append(Segment(hostStart: host, hostEnd: nil, videoStart: 0))
    }

    public mutating func pause(at host: Double) {
        guard !stopped, let last = segments.last, last.hostEnd == nil else { return }
        segments[segments.count - 1].hostEnd = max(host, last.hostStart)
    }

    public mutating func resume(at host: Double) {
        guard !stopped, let last = segments.last, let end = last.hostEnd else { return }
        segments.append(Segment(hostStart: max(host, end), hostEnd: nil, videoStart: last.videoStart + (end - last.hostStart)))
    }

    public mutating func stop(at host: Double) {
        pause(at: host)
        stopped = true
    }

    /// Video time for a host time, or nil before the start, during a pause or after the stop.
    public func videoTime(atHost host: Double) -> Double? {
        for segment in segments.reversed() where host >= segment.hostStart {
            if let end = segment.hostEnd, host > end { return nil }
            return segment.videoStart + (host - segment.hostStart)
        }
        return nil
    }

    /// Length of the video as of `host`.
    public func duration(atHost host: Double) -> Double {
        guard let last = segments.last else { return 0 }
        let end = min(last.hostEnd ?? host, host)
        return last.videoStart + max(0, end - last.hostStart)
    }
}
