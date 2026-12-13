import AVFoundation
import CoreGraphics
import EventLog
import ScreenCaptureKit

public struct RecordingRequest: Sendable {
    /// A `CaptureSourceInfo.id`.
    public var sourceID: String
    /// nil records no voice.
    public var microphoneID: String?
    /// The class folder; `original.mov` and `events.json` are written there.
    public var folder: URL
    /// Left out of the picture (Boardlight itself).
    public var excludedBundleID: String?
    /// Own windows that should be recorded anyway (the webcam bubble).
    public var includedWindowIDs: [CGWindowID]
    /// Leave the system pointer out of the picture, to draw a steadier one afterwards.
    public var hidesPointer: Bool

    public init(sourceID: String, microphoneID: String?, folder: URL, excludedBundleID: String?, includedWindowIDs: [CGWindowID] = [],
                hidesPointer: Bool = false) {
        self.sourceID = sourceID
        self.microphoneID = microphoneID
        self.folder = folder
        self.excludedBundleID = excludedBundleID
        self.includedWindowIDs = includedWindowIDs
        self.hidesPointer = hidesPointer
    }

    public var movieURL: URL { folder.appending(path: "original.mov") }
    public var eventsURL: URL { folder.appending(path: "events.json") }
}

public enum RecordingError: LocalizedError {
    case screenPermission, sourceMissing, microphoneMissing, diskFull

    public var errorDescription: String? {
        switch self {
        case .screenPermission: "Boardlight needs Screen Recording permission first."
        case .sourceMissing: "That screen or window isn't available any more. Choose another one."
        case .microphoneMissing: "That microphone isn't available. Choose another one."
        case .diskFull: "There's less than 1 GB free. Free some space, then record."
        }
    }
}

/// ScreenCaptureKit for the picture, AVCaptureSession for the voice, one `MovieWriter` for both.
final class ScreenRecorder: NSObject, SCStreamOutput, SCStreamDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    static let maximumSide = 2560.0

    /// Everything that touches the writer runs here.
    private let queue = DispatchQueue(label: "app.boardlight.recorder", qos: .userInitiated)
    private var stream: SCStream?
    private var session: AVCaptureSession?
    private var writer: MovieWriter?
    private let lock = NSLock()
    private var latestLevel = 0.0

    var onStreamStopped: (@Sendable (String) -> Void)?

    private(set) var pixelWidth = 0
    private(set) var pixelHeight = 0
    /// The captured area in global points, origin top left.
    private(set) var area = CGRect.zero
    private(set) var windowID: CGWindowID?

    var level: Double { lock.withLock { latestLevel } }

    func start(_ request: RecordingRequest) async throws {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        } catch {
            throw RecordingError.screenPermission
        }

        let filter = try makeFilter(request, content)
        let scale = Double(filter.pointPixelScale)
        let size = filter.contentRect.size
        let shrink = min(1, Self.maximumSide / (max(size.width, size.height) * scale))
        // Video encoders want even dimensions.
        pixelWidth = max(2, Int(size.width * scale * shrink) / 2 * 2)
        pixelHeight = max(2, Int(size.height * scale * shrink) / 2 * 2)

        let writer = try MovieWriter(url: request.movieURL, width: pixelWidth, height: pixelHeight,
                                     includesAudio: request.microphoneID != nil)
        queue.sync { self.writer = writer }

        if let microphoneID = request.microphoneID {
            try startMicrophone(microphoneID)
        }

        let configuration = SCStreamConfiguration()
        configuration.width = pixelWidth
        configuration.height = pixelHeight
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        configuration.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        configuration.colorSpaceName = CGColorSpace.sRGB
        configuration.showsCursor = !request.hidesPointer
        configuration.queueDepth = 6

        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        do {
            try await stream.startCapture()
        } catch {
            session?.stopRunning()
            throw error
        }
        self.stream = stream
    }

    private func makeFilter(_ request: RecordingRequest, _ content: SCShareableContent) throws -> SCContentFilter {
        let parts = request.sourceID.split(separator: ":")
        guard parts.count == 2, let number = UInt32(parts[1]) else { throw RecordingError.sourceMissing }
        if parts[0] == "window" {
            guard let window = content.windows.first(where: { $0.windowID == number }) else { throw RecordingError.sourceMissing }
            windowID = number
            area = window.frame
            return SCContentFilter(desktopIndependentWindow: window)
        }
        guard let display = content.displays.first(where: { $0.displayID == number }) else { throw RecordingError.sourceMissing }
        area = CGDisplayBounds(display.displayID)
        if let own = content.applications.first(where: { $0.bundleIdentifier == request.excludedBundleID }) {
            let included = content.windows.filter { request.includedWindowIDs.contains($0.windowID) }
            return SCContentFilter(display: display, excludingApplications: [own], exceptingWindows: included)
        }
        return SCContentFilter(display: display, excludingWindows: [])
    }

    private func startMicrophone(_ id: String) throws {
        guard let device = AVCaptureDevice(uniqueID: id), let input = try? AVCaptureDeviceInput(device: device) else {
            throw RecordingError.microphoneMissing
        }
        let session = AVCaptureSession()
        let output = AVCaptureAudioDataOutput()
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: MovieWriter.audioSampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddInput(input), session.canAddOutput(output) else { throw RecordingError.microphoneMissing }
        session.addInput(input)
        session.addOutput(output)
        session.startRunning()
        self.session = session
    }

    func pause(hostTime: Double) { queue.sync { writer?.pause(hostTime: hostTime) } }
    func resume(hostTime: Double) { queue.sync { writer?.resume(hostTime: hostTime) } }
    func keepAlive(hostTime: Double) { queue.async { self.writer?.keepAlive(hostTime: hostTime) } }
    var timeline: RecordingTimeline { queue.sync { writer?.timeline ?? RecordingTimeline() } }
    var writerFailure: String? { queue.sync { writer?.failureReason } }

    func stop() async throws -> (duration: Double, timeline: RecordingTimeline) {
        let end = InputMonitor.hostSeconds()
        try? await stream?.stopCapture()
        stream = nil
        session?.stopRunning()
        session = nil
        guard let writer = queue.sync(execute: { self.writer }) else { throw MovieWriter.Failure.nothingRecorded }
        queue.sync { self.writer = nil }
        // Nothing else reaches the writer now that it has been taken off the queue.
        let timeline = writer.timeline
        let duration = try await writer.finish(hostTime: end)
        var closed = timeline
        closed.stop(at: end)
        return (duration, closed)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let pixelBuffer = sampleBuffer.imageBuffer else { return }
        writer?.appendVideo(pixelBuffer, hostTime: sampleBuffer.presentationTimeStamp.seconds)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onStreamStopped?(error.localizedDescription)
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let level = MicrophoneLevelMonitor.level(of: connection)
        lock.withLock { latestLevel = level }
        // The microphone has its own clock; convert to the host clock the picture uses.
        var time = sampleBuffer.presentationTimeStamp
        if let clock = session?.synchronizationClock {
            time = CMSyncConvertTime(time, from: clock, to: CMClockGetHostTimeClock())
        }
        writer?.appendAudio(sampleBuffer, hostTime: time.seconds)
    }
}
