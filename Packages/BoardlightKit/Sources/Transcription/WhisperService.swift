import Foundation
import Library
import WhisperKit

public enum WhisperServiceError: LocalizedError {
    case noSound

    public var errorDescription: String? {
        "This recording has no sound, so there is nothing to transcribe."
    }
}

/// On-device transcription with WhisperKit.
public struct WhisperService: TranscriptionService {
    /// Whisper large-v3 turbo can't translate, so English uses the small model.
    public let translationModel = "openai_whisper-small"

    public init() {}

    private static var repository: URL {
        WhisperTranscriber.modelsDirectory.appending(path: "models/argmaxinc/whisperkit-coreml", directoryHint: .isDirectory)
    }

    public func isDownloaded(model: String) -> Bool {
        let folder = Self.repository.appending(path: model, directoryHint: .isDirectory)
        // Look for the weights: an interrupted download leaves the folders but not all the files.
        return ["AudioEncoder", "TextDecoder", "MelSpectrogram"].allSatisfy {
            FileManager.default.fileExists(atPath: folder.appending(path: "\($0).mlmodelc/weights/weight.bin").path)
        }
    }

    public func transcribe(movie: URL, model: String, progress: @escaping @Sendable (TranscriptionStage) -> Void) async throws -> Transcript {
        let audio = try Self.audio(movie)
        let heard = try await words(audio, model: model, task: .transcribe, language: nil, progress: progress)
        let hinglish = heard.map { Self.retext($0, CaptionScripts.hinglish($0.text)) }
        let hindi = heard.map { Self.retext($0, CaptionScripts.hindi($0.text)) }
        // Both scripts share their words, so a filler is the same word in each.
        let marked = CutCandidates.markFillers(heard)
        func flagged(_ words: [TranscriptWord]) -> [TranscriptWord] {
            zip(words, marked).map { word, mark in
                var word = word
                word.isFiller = mark.isFiller
                return word
            }
        }
        return Transcript(model: model,
                          words: [.hinglish: flagged(hinglish), .hindi: flagged(hindi)],
                          pauses: CutCandidates.pauses(samples: audio, sampleRate: Double(WhisperKit.sampleRate)))
    }

    public func translate(movie: URL, progress: @escaping @Sendable (TranscriptionStage) -> Void) async throws -> [TranscriptWord] {
        let audio = try Self.audio(movie)
        let heard = try await words(audio, model: translationModel, task: .translate, language: "hi", progress: progress)
        return CutCandidates.markFillers(heard)
    }

    // MARK: - WhisperKit

    private static func retext(_ word: TranscriptWord, _ text: String) -> TranscriptWord {
        var word = word
        word.text = text
        return word
    }

    private static func audio(_ movie: URL) throws -> [Float] {
        guard let samples = try? AudioProcessor.loadAudioAsFloatArray(fromPath: movie.path), !samples.isEmpty else {
            throw WhisperServiceError.noSound
        }
        return samples
    }

    private func words(_ audio: [Float], model: String, task: DecodingTask, language: String?,
                       progress: @escaping @Sendable (TranscriptionStage) -> Void) async throws -> [TranscriptWord] {
        let base = WhisperTranscriber.modelsDirectory
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        var folder = Self.repository.appending(path: model, directoryHint: .isDirectory)
        if !isDownloaded(model: model) {
            progress(.downloading(0))
            folder = try await WhisperKit.download(variant: model, downloadBase: base) {
                progress(.downloading($0.fractionCompleted))
            }
        }
        try Task.checkCancellation()
        progress(.loadingModel)
        let whisper = try await WhisperKit(WhisperKitConfig(
            model: model, downloadBase: base, modelFolder: folder.path, tokenizerFolder: base,
            verbose: false, logLevel: .error, load: true, download: false))
        try Task.checkCancellation()

        progress(.transcribing(0))
        return try await WhisperDecoding.run(whisper, samples: audio, task: task, language: language) {
            progress(.transcribing($0))
        }
        .map { TranscriptWord(text: $0.text, start: $0.start, end: $0.end) }
    }
}
