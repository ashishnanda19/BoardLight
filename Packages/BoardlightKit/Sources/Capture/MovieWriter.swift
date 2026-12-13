import AVFoundation
import EventLog

/// Writes picture and voice into one movie, following a pause-aware timeline.
///
/// The screen only sends a frame when something changes, so the latest frame is kept and written
/// again after a pause, at the end, and once in a while, so the picture never falls behind the voice.
/// Not thread safe: call everything from one queue.
public final class MovieWriter: @unchecked Sendable {
    public static let audioSampleRate = 48_000.0
    private static let timescale: CMTimeScale = 48_000

    public enum Failure: LocalizedError {
        case cannotWrite(String)
        case nothingRecorded

        public var errorDescription: String? {
            switch self {
            case .cannotWrite(let reason): "The video couldn't be saved. \(reason)"
            case .nothingRecorded: "No picture arrived, so nothing was saved."
            }
        }
    }

    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let audio: AVAssetWriterInput?

    public private(set) var timeline = RecordingTimeline()
    private var heldFrame: CVPixelBuffer?
    private var lastVideoTime = -1.0
    private var audioEnd = 0.0
    public private(set) var droppedFrames = 0

    public var failureReason: String? {
        writer.status == .failed ? (writer.error?.localizedDescription ?? "Unknown error.") : nil
    }

    public init(url: URL, width: Int, height: Int, includesAudio: Bool) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        // Written in pieces, so a crash keeps everything up to the last piece.
        writer.movieFragmentInterval = CMTime(seconds: 10, preferredTimescale: 600)

        let bitRate = max(2_000_000, Int(Double(width * height) * 30 * 0.04))
        video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitRate,
                AVVideoExpectedSourceFrameRateKey: 30,
                AVVideoMaxKeyFrameIntervalDurationKey: 2,
            ],
        ])
        video.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: nil)
        guard writer.canAdd(video) else { throw Failure.cannotWrite("This video size isn't supported.") }
        writer.add(video)

        if includesAudio {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: Self.audioSampleRate,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 96_000,
            ])
            input.expectsMediaDataInRealTime = true
            guard writer.canAdd(input) else { throw Failure.cannotWrite("Audio couldn't be added.") }
            writer.add(input)
            audio = input
        } else {
            audio = nil
        }

        guard writer.startWriting() else {
            throw Failure.cannotWrite(writer.error?.localizedDescription ?? "")
        }
        writer.startSession(atSourceTime: .zero)
    }

    /// The video starts with the first picture.
    public func appendVideo(_ pixelBuffer: CVPixelBuffer, hostTime: Double) {
        timeline.start(at: hostTime)
        heldFrame = pixelBuffer
        if let time = timeline.videoTime(atHost: hostTime) {
            write(pixelBuffer, at: time)
        }
    }

    public func appendAudio(_ sample: CMSampleBuffer, hostTime: Double) {
        guard let audio, writer.status == .writing, audio.isReadyForMoreMediaData,
              let videoTime = timeline.videoTime(atHost: hostTime) else { return }
        var timing = CMSampleTimingInfo()
        guard CMSampleBufferGetSampleTimingInfo(sample, at: 0, timingInfoOut: &timing) == noErr else { return }
        let start = max(videoTime, audioEnd)
        timing.presentationTimeStamp = CMTime(seconds: start, preferredTimescale: Self.timescale)
        timing.decodeTimeStamp = .invalid
        var retimed: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: sample, sampleTimingEntryCount: 1,
                                              sampleTimingArray: &timing, sampleBufferOut: &retimed)
        guard let retimed, audio.append(retimed) else { return }
        audioEnd = start + CMSampleBufferGetDuration(sample).seconds
    }

    /// Call about once a second: repeats the last picture while the screen is still.
    public func keepAlive(hostTime: Double) {
        guard let heldFrame, let time = timeline.videoTime(atHost: hostTime), time - lastVideoTime >= 1 else { return }
        write(heldFrame, at: time)
    }

    public func pause(hostTime: Double) {
        if let heldFrame, let time = timeline.videoTime(atHost: hostTime) { write(heldFrame, at: time) }
        timeline.pause(at: hostTime)
    }

    public func resume(hostTime: Double) {
        timeline.resume(at: hostTime)
        // The screen may have changed during the pause and then stayed still.
        if let heldFrame, let time = timeline.videoTime(atHost: hostTime) {
            write(heldFrame, at: max(time, lastVideoTime + 1.0 / 600))
        }
    }

    /// Closes the file. Returns the length of the video in seconds.
    public func finish(hostTime: Double) async throws -> Double {
        let duration = timeline.duration(atHost: hostTime)
        timeline.stop(at: hostTime)
        guard lastVideoTime >= 0 else {
            writer.cancelWriting()
            throw Failure.nothingRecorded
        }
        if let heldFrame, duration - 1.0 / 30 > lastVideoTime {
            write(heldFrame, at: duration - 1.0 / 30)
        }
        video.markAsFinished()
        audio?.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: max(duration, lastVideoTime), preferredTimescale: Self.timescale))
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw Failure.cannotWrite(writer.error?.localizedDescription ?? "")
        }
        return duration
    }

    private func write(_ pixelBuffer: CVPixelBuffer, at time: Double) {
        guard writer.status == .writing, time > lastVideoTime else { return }
        guard video.isReadyForMoreMediaData else {
            droppedFrames += 1
            return
        }
        if adaptor.append(pixelBuffer, withPresentationTime: CMTime(seconds: time, preferredTimescale: Self.timescale)) {
            lastVideoTime = time
        }
    }
}
