import Foundation
import WhisperKit

public struct Transcription: Sendable {
    public let text: String
    public let audioSeconds: Double
    public let processingSeconds: Double
}

/// On-device transcription with one Whisper model.
public final class WhisperTranscriber {
    /// Models live outside ~/Documents so they are never synced to iCloud.
    public static var modelsDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "Boardlight/models", directoryHint: .isDirectory)
    }

    private let whisper: WhisperKit
    private let language: String?

    /// Downloads the model on first use. `language` is a Whisper code ("hi"), or nil to choose between Hindi and English.
    public init(model: String, language: String?) async throws {
        let base = Self.modelsDirectory
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        whisper = try await WhisperKit(WhisperKitConfig(
            model: model,
            downloadBase: base,
            tokenizerFolder: base,
            verbose: false,
            logLevel: .error,
            load: true
        ))
        self.language = language
    }

    public func transcribe(_ url: URL) async throws -> Transcription {
        let audio = try AudioProcessor.loadAudioAsFloatArray(fromPath: url.path)
        let started = Date()
        let words = try await WhisperDecoding.run(whisper, samples: audio, task: .transcribe, language: language) { _ in }
        return Transcription(
            text: words.map(\.text).joined(separator: " "),
            audioSeconds: Double(audio.count) / Double(WhisperKit.sampleRate),
            processingSeconds: Date().timeIntervalSince(started)
        )
    }
}
