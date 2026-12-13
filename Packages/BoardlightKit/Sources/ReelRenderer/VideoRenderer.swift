import AVFoundation
import CoreImage
import DesignSystem
import Library

/// Everything that turns the recording into one finished video.
public struct RenderPlan: Sendable {
    public var timeline: EditTimeline
    /// The finished picture's size. nil keeps the recording's.
    public var size: CGSize?
    public var camera: CameraPath
    public var pointer: PointerPath?
    public var captions: CaptionTrack?
    /// 1 is the normal caption size.
    public var captionScale: Double
    /// Shown for the first two seconds.
    public var title: String?
    public var watermark: Bool

    public init(timeline: EditTimeline, size: CGSize? = nil, camera: CameraPath = .whole, pointer: PointerPath? = nil,
                captions: CaptionTrack? = nil, captionScale: Double = 1, title: String? = nil, watermark: Bool = false) {
        self.timeline = timeline
        self.size = size
        self.camera = camera
        self.pointer = pointer
        self.captions = captions
        self.captionScale = captionScale
        self.title = title
        self.watermark = watermark
    }

    public static let reelSize = CGSize(width: 1080, height: 1920)
    /// Free-plan reels (SPEC 4.6).
    public static let smallReelSize = CGSize(width: 720, height: 1280)
    static let titleSeconds: TimeInterval = 2
}

public enum RenderError: LocalizedError {
    case noVideo, nothingLeft, exportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .noVideo: "This recording has no picture."
        case .nothingLeft: "There is nothing left to show after the cuts."
        case .exportFailed(let reason): "The video couldn't be saved. \(reason)"
        }
    }
}

/// Preview and export both use this, so an exported file matches what was played.
public enum VideoRenderer {
    public struct Prepared {
        public var composition: AVMutableComposition
        public var video: AVMutableVideoComposition
    }

    public static func prepare(movie: URL, plan: RenderPlan) async throws -> Prepared {
        let asset = AVURLAsset(url: movie)
        guard let picture = try await asset.loadTracks(withMediaType: .video).first else { throw RenderError.noVideo }
        let sound = try await asset.loadTracks(withMediaType: .audio).first
        let pictureRange = try await picture.load(.timeRange)
        let soundRange = try await sound?.load(.timeRange)
        let natural = try await picture.load(.naturalSize)

        let composition = AVMutableComposition()
        let video = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
        let audio = sound == nil ? nil : composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)

        var cursor = CMTime.zero
        for segment in plan.timeline.segments {
            let wanted = CMTimeRange(start: CMTime(seconds: segment.start, preferredTimescale: 600),
                                     end: CMTime(seconds: segment.end, preferredTimescale: 600))
            let range = wanted.intersection(pictureRange)
            guard range.duration > .zero else { continue }
            try video.insertTimeRange(range, of: picture, at: cursor)
            if let sound, let soundRange, let audio {
                let heard = range.intersection(soundRange)
                if heard.duration > .zero { try audio.insertTimeRange(heard, of: sound, at: cursor + (heard.start - range.start)) }
            }
            var length = range.duration
            if segment.speed != 1 {
                let faster = CMTimeMultiplyByFloat64(length, multiplier: 1 / segment.speed)
                composition.scaleTimeRange(CMTimeRange(start: cursor, duration: length), toDuration: faster)
                length = faster
            }
            cursor = cursor + length
        }
        guard cursor > .zero else { throw RenderError.nothingLeft }

        let size = plan.size ?? natural
        let overlays = Overlays()
        let videoComposition = try await AVMutableVideoComposition.videoComposition(with: composition) { request in
            let frame = draw(request.sourceImage, at: request.compositionTime.seconds, plan: plan, size: size, overlays: overlays)
            request.finish(with: frame, context: nil)
        }
        videoComposition.renderSize = size
        // Screen recordings only hold a frame when something changes, and by default the output
        // follows the source frames. Zooms and captions need every step.
        videoComposition.sourceTrackIDForFrameTiming = kCMPersistentTrackID_Invalid
        videoComposition.frameDuration = CMTime(value: 1, timescale: 30)
        return Prepared(composition: composition, video: videoComposition)
    }

    /// One finished frame: `time` is in the edit.
    static func draw(_ source: CIImage, at time: TimeInterval, plan: RenderPlan, size: CGSize, overlays: Overlays) -> CIImage {
        let recorded = plan.timeline.sourceTime(at: time)
        let extent = source.extent
        var picture = source.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
        let width = extent.width, height = extent.height

        let view = plan.camera.view(at: recorded).rect
        let crop = CGRect(x: view.minX * width, y: (1 - view.maxY) * height, width: view.width * width, height: view.height * height)
        let scale = min(size.width / crop.width, size.height / crop.height)
        if let pointer = plan.pointer, let point = pointer.position(at: recorded) {
            // Sized for the finished picture, so it doesn't grow as the camera zooms in.
            let tall = (max(size.width, size.height) * 0.025 / scale).rounded()
            let arrow = overlays.pointer(size: max(8, tall), down: pointer.isDown(at: recorded))
            // Positions are from the top left; Core Image counts from the bottom.
            picture = arrow.transformed(by: CGAffineTransform(translationX: point.x * width, y: (1 - point.y) * height - arrow.extent.height))
                .composited(over: picture)
                .cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let shown = CGSize(width: crop.width * scale, height: crop.height * scale)
        // Spare room (when the window had to be wider than 9:16) goes mostly below, for the captions.
        let origin = CGPoint(x: (size.width - shown.width) / 2, y: (size.height - shown.height) * 0.6)
        picture = picture.cropped(to: crop)
            .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
            .clampedToExtent()
            .cropped(to: CGRect(origin: .zero, size: crop.size))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .transformed(by: CGAffineTransform(translationX: origin.x, y: origin.y))

        let paper = ColorToken.background.light
        let canvas = CGRect(origin: .zero, size: size)
        var frame = picture.composited(over: CIImage(color: CIColor(red: paper.red, green: paper.green, blue: paper.blue,
                                                                     colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!).cropped(to: canvas))

        /// Puts an overlay centred on `x`, `y` (shares of the frame, from the bottom left).
        func place(_ image: CIImage, x: Double, y: Double) {
            frame = image.transformed(by: CGAffineTransform(translationX: (size.width * x - image.extent.width / 2).rounded(),
                                                            y: (size.height * y - image.extent.height / 2).rounded()))
                .composited(over: frame)
        }
        let upright = size.height > size.width
        /// Sizes are chosen for a 1080-wide reel or a 1920-wide class.
        let unit = size.width / (upright ? 1080 : 1920)

        if let captions = plan.captions, let now = captions.line(at: time) {
            let words = captions.lines[now.index].words.map(\.text)
            let image = overlays.caption(words, current: now.current, size: (upright ? 78 : 56) * unit * plan.captionScale,
                                         maximumWidth: size.width * 0.9)
            place(image, x: 0.5, y: upright ? 0.24 : 0.1)
        }
        if let title = plan.title?.trimmingCharacters(in: .whitespaces), !title.isEmpty, time < RenderPlan.titleSeconds {
            place(overlays.card(title, size: 76 * unit, fill: .highlight, maximumWidth: size.width * 0.84), x: 0.5, y: upright ? 0.82 : 0.85)
        }
        if let segment = plan.timeline.segment(at: time), segment.speed != 1 {
            let label = segment.speed.formatted(.number.precision(.fractionLength(0...1))) + "x"
            place(overlays.card(label, size: 44 * unit, fill: .highlight, maximumWidth: size.width), x: upright ? 0.86 : 0.93, y: 0.93)
        }
        if plan.watermark {
            place(overlays.card("Made with Boardlight", size: 30 * unit, fill: .surface, maximumWidth: size.width), x: 0.5, y: 0.05)
        }
        return frame.cropped(to: canvas)
    }

    public static func playerItem(movie: URL, plan: RenderPlan) async throws -> AVPlayerItem {
        let prepared = try await prepare(movie: movie, plan: plan)
        let item = AVPlayerItem(asset: prepared.composition)
        item.videoComposition = prepared.video
        item.audioTimePitchAlgorithm = .spectral
        return item
    }

    public static func export(movie: URL, plan: RenderPlan, to url: URL,
                              progress: (@Sendable (Double) -> Void)? = nil) async throws {
        let prepared = try await prepare(movie: movie, plan: plan)
        guard let session = AVAssetExportSession(asset: prepared.composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw RenderError.exportFailed("This Mac can't encode it.")
        }
        // Written aside, so a cancelled or failed export leaves any earlier file alone.
        let partial = url.deletingLastPathComponent().appending(path: ".\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: partial) }
        session.outputURL = partial
        session.outputFileType = .mp4
        session.videoComposition = prepared.video
        session.audioTimePitchAlgorithm = .spectral
        session.shouldOptimizeForNetworkUse = true

        nonisolated(unsafe) let exporting = session
        let report = Task {
            while !Task.isCancelled {
                progress?(Double(exporting.progress))
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        defer { report.cancel() }
        await withTaskCancellationHandler {
            await exporting.export()
        } onCancel: {
            exporting.cancelExport()
        }
        try Task.checkCancellation()
        guard session.status == .completed else {
            throw RenderError.exportFailed(session.error?.localizedDescription ?? "")
        }
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: partial)
        } else {
            try FileManager.default.moveItem(at: partial, to: url)
        }
        progress?(1)
    }

    /// A still of the finished video, for a reel's thumbnail.
    public static func still(movie: URL, plan: RenderPlan, at time: TimeInterval) async throws -> CGImage {
        let prepared = try await prepare(movie: movie, plan: plan)
        let generator = AVAssetImageGenerator(asset: prepared.composition)
        generator.videoComposition = prepared.video
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        return try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
    }
}
