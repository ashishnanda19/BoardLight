import CoreGraphics
import Foundation
import ImageIO
import Library
import ReelRenderer
import UniformTypeIdentifiers

public enum ReelError: LocalizedError {
    case tooShort, noSpeech, nothingMore

    public var errorDescription: String? {
        switch self {
        case .tooShort: "This class is under a minute, too short for reels."
        case .noSpeech: "Reels are cut around what is said, and no speech was heard in this class."
        case .nothingMore: "No more stretches of this class are long enough for a reel."
        }
    }
}

/// Chooses a class's reels and saves them with a still for each.
public struct ReelMaker: ReelService {
    /// The Boardlight server, when someone is signed in. Without it the Mac chooses.
    let server: @Sendable () -> ServerAccess?

    public init(server: @escaping @Sendable () -> ServerAccess? = { nil }) {
        self.server = server
    }

    public func pickReels(folder: URL, meta: LectureMeta, transcript: Transcript,
                          progress: @escaping @Sendable (Double) -> Void) async throws -> ReelsDocument {
        var document = ReelsDocument.read(from: folder) ?? ReelsDocument(clips: [])
        var material = ClassMaterial(folder: folder, meta: meta)
        material.transcript = transcript
        let count = ReelChooser.wanted(forDuration: meta.duration)
        guard count > 0 else { throw ReelError.tooShort }
        let sentences = Sentence.split(material.spoken)
        guard !sentences.isEmpty else { throw ReelError.noSpeech }

        progress(0.1)
        let taken = document.clips.map { $0.start...max($0.start, $0.end) }
        var choices: [Choice] = []
        if let access = server() {
            do {
                // Claude is asked for spares, since some answers may repeat what is already picked.
                let answer = try await ServerReelPicker(access: access, lecture: meta.id)
                    .choose(sentences, title: meta.title, script: meta.script, count: min(8, count + taken.count))
                choices = ServerReelPicker.usable(answer, in: sentences, count: count, avoiding: taken)
            } catch {
                try Task.checkCancellation()
            }
        }
        if choices.count < min(count, 3) {
            let spans = taken + choices.map { sentences[$0.first].start...sentences[$0.last].end }
            choices += ReelChooser.pick(sentences, strokes: material.events?.strokes ?? [], count: count - choices.count,
                                        avoiding: spans)
        }
        guard !choices.isEmpty else { throw ReelError.nothingMore }

        for (number, choice) in choices.sorted(by: { $0.first < $1.first }).enumerated() {
            try Task.checkCancellation()
            // A moment either side, so the first and last sounds are whole.
            let start = max(0, sentences[choice.first].start - 0.2)
            let end = min(meta.duration, sentences[choice.last].end + 0.4)
            let title = choice.title.flatMap { $0.isEmpty ? nil : String($0.prefix(60)) } ?? ReelChooser.title(sentences, choice)
            var clip = ReelClip(title: title, start: start, end: end, duration: end - start)
            var plan = material.reel(start...end, title: nil, script: meta.script)
            clip.duration = plan.timeline.duration
            plan.captions = nil
            plan.size = CGSize(width: 432, height: 768)
            if let still = try? await VideoRenderer.still(movie: material.movie, plan: plan, at: clip.duration * 0.75) {
                let path = "\(ReelsDocument.folderName)/\(clip.id.uuidString).jpg"
                try FileManager.default.createDirectory(at: folder.appending(path: ReelsDocument.folderName),
                                                        withIntermediateDirectories: true)
                if Self.write(still, to: folder.appending(path: path)) { clip.picture = path }
            }
            document.clips.append(clip)
            progress(0.1 + 0.9 * Double(number + 1) / Double(choices.count))
        }
        document.clips.sort { $0.start < $1.start }
        try document.write(to: folder)
        return document
    }

    private static func write(_ image: CGImage, to url: URL) -> Bool {
        guard let target = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(target)
    }
}
