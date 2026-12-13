import AppKit
import EventLog

public struct RecordingResult: Sendable {
    public let duration: TimeInterval
    /// False when Input Monitoring wasn't allowed, so there is no pen or pointer log.
    public let loggedInput: Bool
    /// The system pointer was left out of the video.
    public let pointerHidden: Bool

    public init(duration: TimeInterval, loggedInput: Bool, pointerHidden: Bool = false) {
        self.duration = duration
        self.loggedInput = loggedInput
        self.pointerHidden = pointerHidden
    }
}

/// What the app needs from a recorder.
@MainActor
public protocol RecordingEngine: AnyObject {
    /// Called if recording has to end on its own, with a plain-language reason.
    var onUnexpectedStop: ((String) -> Void)? { get set }
    var elapsed: TimeInterval { get }
    var level: Double { get }
    var isPenActive: Bool { get }
    func start(_ request: RecordingRequest) async throws
    func pause()
    func resume()
    func stop() async throws -> RecordingResult
}

@MainActor
public final class LiveRecordingEngine: RecordingEngine {
    public static let minimumFreeBytes: Int64 = 1_000_000_000
    private static let stopBelowFreeBytes: Int64 = 500_000_000

    public var onUnexpectedStop: ((String) -> Void)?

    private var recorder: ScreenRecorder?
    private var request: RecordingRequest?
    private var monitor: InputMonitor?
    private var collector: EventCollector?
    private var timer: Timer?
    private var activity: NSObjectProtocol?
    private var ticks = 0
    private var reportedProblem = false
    private var pointerHidden = false

    public init() {}

    public var elapsed: TimeInterval {
        recorder?.timeline.duration(atHost: InputMonitor.hostSeconds()) ?? 0
    }
    public var level: Double { recorder?.level ?? 0 }
    public var isPenActive: Bool {
        collector?.penWasActive(since: InputMonitor.hostSeconds() - 0.3) ?? false
    }

    public static func freeBytes(at url: URL) -> Int64? {
        // The folder may not exist yet; ask its nearest existing parent.
        var probe = url
        while !FileManager.default.fileExists(atPath: probe.path), probe.pathComponents.count > 1 {
            probe.deleteLastPathComponent()
        }
        return (try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage
    }

    public func start(_ request: RecordingRequest) async throws {
        if let free = Self.freeBytes(at: request.folder), free < Self.minimumFreeBytes {
            throw RecordingError.diskFull
        }
        let recorder = ScreenRecorder()
        recorder.onStreamStopped = { [weak self] reason in
            Task { @MainActor in self?.report("The screen or window you were recording went away. \(reason)") }
        }
        // Input is watched first: the pointer may only be left out if it can be drawn back later.
        let collector = EventCollector(area: .zero)
        let monitor = InputMonitor { collector.add($0) }
        let watching = monitor.start()
        var request = request
        request.hidesPointer = request.hidesPointer && watching
        do {
            try await recorder.start(request)
        } catch {
            monitor.stop()
            throw error
        }
        collector.setArea(recorder.area)
        pointerHidden = request.hidesPointer
        self.recorder = recorder
        self.request = request
        reportedProblem = false
        ticks = 0

        if watching {
            self.monitor = monitor
            self.collector = collector
        }

        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Recording a class")
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    public func pause() { recorder?.pause(hostTime: InputMonitor.hostSeconds()) }
    public func resume() { recorder?.resume(hostTime: InputMonitor.hostSeconds()) }

    public func stop() async throws -> RecordingResult {
        timer?.invalidate()
        timer = nil
        monitor?.stop()
        monitor = nil
        defer {
            if let activity { ProcessInfo.processInfo.endActivity(activity) }
            activity = nil
            recorder = nil
            collector = nil
        }
        guard let recorder, let request else { throw MovieWriter.Failure.nothingRecorded }
        let width = recorder.pixelWidth, height = recorder.pixelHeight
        let finished = try await recorder.stop()
        // The video is saved by now, so a failure here only loses the pen log.
        var logged = false
        if let collector {
            let document = EventLogDocument(capture: .init(width: width, height: height),
                                            events: collector.events(on: finished.timeline))
            do {
                try document.write(to: request.eventsURL)
                logged = Permissions.state(.inputMonitoring) == .granted
            } catch {
                NSLog("Boardlight: couldn't write the event log: %@", error.localizedDescription)
            }
        }
        return RecordingResult(duration: finished.duration, loggedInput: logged, pointerHidden: pointerHidden)
    }

    private func tick() {
        guard let recorder, let request else { return }
        ticks += 1
        recorder.keepAlive(hostTime: InputMonitor.hostSeconds())

        // A recorded window can be moved while recording.
        if let windowID = recorder.windowID, let collector,
           let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, windowID) as? [[String: Any]],
           let bounds = list.first?[kCGWindowBounds as String] as? NSDictionary,
           let rect = CGRect(dictionaryRepresentation: bounds) {
            collector.setArea(rect)
        }
        // Save the event log as we go, in case of a crash.
        if ticks % 60 == 0, let collector {
            let document = EventLogDocument(capture: .init(width: recorder.pixelWidth, height: recorder.pixelHeight),
                                            events: collector.events(on: recorder.timeline))
            let url = request.eventsURL
            Task.detached(priority: .utility) { try? document.write(to: url) }
        }
        if ticks % 10 == 0, let free = Self.freeBytes(at: request.folder), free < Self.stopBelowFreeBytes {
            report("Your Mac is almost out of space.")
        }
        if let failure = recorder.writerFailure {
            report("The video couldn't be written. \(failure)")
        }
    }

    private func report(_ reason: String) {
        guard !reportedProblem, recorder != nil else { return }
        reportedProblem = true
        onUnexpectedStop?(reason)
    }
}
