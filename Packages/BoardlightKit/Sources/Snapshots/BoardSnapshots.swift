import AVFoundation
import Accelerate
import CoreImage
import EventLog
import Foundation

/// A board picture saved in the class folder.
public struct BoardSnapshot: Sendable {
    public var time: TimeInterval
    /// Path inside the class folder.
    public var file: String
    /// The small grey copy, used to tell whether a later picture replaces this one.
    public var frame: GrayFrame
}

public enum SnapshotError: LocalizedError {
    case noVideo, unreadable

    public var errorDescription: String? {
        switch self {
        case .noVideo: "This recording has no picture to take board snapshots from."
        case .unreadable: "The video couldn't be read."
        }
    }
}

public enum BoardSnapshots {
    static let analysisWidth = 320
    static let savedWidth: CGFloat = 1600

    /// The times a mouse button or the pen was held down, from the input log.
    public static func strokes(in log: EventLogDocument) -> [Stroke] {
        var result: [Stroke] = []
        var down: TimeInterval?
        var last: TimeInterval = 0
        for event in log.events {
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

    /// Looks through the movie and saves the board pictures into `folder`/`subfolder`.
    public static func extract(movie: URL, strokes: [Stroke], folder: URL, subfolder: String,
                               progress: @escaping @Sendable (Double) -> Void) async throws -> [BoardSnapshot] {
        var mask = MotionMask()
        var size = (width: 0, height: 0)
        try await forEachTick(of: movie) { frame in
            size = (frame.width, frame.height)
            mask.add(frame)
        } progress: { progress($0 * 0.45) }

        let ignored = mask.ignored(width: size.width, height: size.height)
        var detector = SnapshotDetector(strokes: strokes, ignored: ignored)
        var wanted: [Int: GrayFrame] = [:]
        var frames: [GrayFrame] = [] // only the last few are kept
        var index = 0
        try await forEachTick(of: movie) { frame in
            frames.append(frame)
            if frames.count > 2 { frames.removeFirst() }
            let before = detector.count
            detector.add(frame)
            // A new pick is either this frame or the one before it. Older ones are already stored.
            for pick in detector.picks(from: before) where wanted[pick.frameIndex] == nil {
                wanted[pick.frameIndex] = pick.frameIndex == index ? frame : frames.first
            }
            index += 1
        } progress: { progress(0.45 + $0 * 0.45) }

        let picks = detector.finish()
        for pick in picks where wanted[pick.frameIndex] == nil { wanted[pick.frameIndex] = frames.last }
        wanted = wanted.mapValues { SnapshotDetector.blanked($0, ignored) }
        return try await save(picks, frames: wanted, movie: movie, folder: folder, subfolder: subfolder)
    }

    private static func save(_ picks: [SnapshotDetector.Pick], frames: [Int: GrayFrame], movie: URL,
                             folder: URL, subfolder: String) async throws -> [BoardSnapshot] {
        let directory = folder.appending(path: subfolder, directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: directory)
        guard !picks.isEmpty else { return [] }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: movie))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: savedWidth, height: savedWidth)
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 10)
        generator.requestedTimeToleranceAfter = .zero

        let context = CIContext()
        var result: [BoardSnapshot] = []
        for (number, pick) in picks.enumerated() {
            try Task.checkCancellation()
            let image = try await generator.image(at: CMTime(seconds: pick.time, preferredTimescale: 600)).image
            let name = String(format: "%03d.jpg", number + 1)
            try context.writeJPEGRepresentation(
                of: CIImage(cgImage: image), to: directory.appending(path: name),
                colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.85])
            if let frame = frames[pick.frameIndex] {
                result.append(BoardSnapshot(time: pick.time, file: "\(subfolder)/\(name)", frame: frame))
            }
        }
        return result
    }

    /// Calls `body` with what the screen showed every half second. A recording only has new
    /// frames when something changed, so the latest one is repeated in between.
    static func forEachTick(of movie: URL, body: (GrayFrame) -> Void, progress: (Double) -> Void) async throws {
        let asset = AVURLAsset(url: movie)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw SnapshotError.noVideo }
        let size = try await track.load(.naturalSize)
        let duration = try await asset.load(.duration).seconds
        guard size.width > 0, size.height > 0, duration > 0 else { throw SnapshotError.noVideo }

        let width = analysisWidth
        let height = max(2, Int((CGFloat(width) * size.height / size.width / 2).rounded()) * 2)
        let reader = try AVAssetReader(asset: asset)
        // The video's own colour format: asking the reader to convert or resize every frame makes
        // decoding several times slower, and only two frames a second are ever looked at.
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw SnapshotError.unreadable }
        defer { reader.cancelReading() }

        var latest: CVPixelBuffer?
        var shrunk: GrayFrame? // `latest`, made small when a tick first needs it
        var tick = 0
        var lastReport = 0.0
        func emit(upTo time: Double) {
            while let buffer = latest, Double(tick) * SnapshotDetector.tick < time {
                if shrunk == nil { shrunk = gray(buffer, width: width, height: height) }
                if let shrunk { body(shrunk) }
                tick += 1
            }
        }
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            // Ticks before this frame still show the previous one.
            emit(upTo: time)
            latest = buffer
            shrunk = nil
            if time - lastReport >= 5 {
                lastReport = time
                progress(min(1, time / duration))
            }
        }
        if reader.status == .failed { throw SnapshotError.unreadable }
        emit(upTo: duration)
    }

    /// The brightness plane, averaged down to `width` × `height`.
    private static func gray(_ buffer: CVPixelBuffer, width: Int, height: Int) -> GrayFrame? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return nil }
        var source = vImage_Buffer(
            data: base, height: vImagePixelCount(CVPixelBufferGetHeightOfPlane(buffer, 0)),
            width: vImagePixelCount(CVPixelBufferGetWidthOfPlane(buffer, 0)),
            rowBytes: CVPixelBufferGetBytesPerRowOfPlane(buffer, 0))
        var pixels = [UInt8](repeating: 0, count: width * height)
        let error = pixels.withUnsafeMutableBytes { bytes in
            var target = vImage_Buffer(data: bytes.baseAddress, height: vImagePixelCount(height),
                                       width: vImagePixelCount(width), rowBytes: width)
            return vImageScale_Planar8(&source, &target, nil, vImage_Flags(kvImageNoFlags))
        }
        return error == kvImageNoError ? GrayFrame(width: width, height: height, pixels: pixels) : nil
    }
}
