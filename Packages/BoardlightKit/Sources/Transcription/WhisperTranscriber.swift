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

    /// Downloads the model on first use. `language` is a Whisper code ("hi"), or nil to detect it.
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
        let options = DecodingOptions(
            task: .transcribe,
            language: language,
            detectLanguage: language == nil,
            skipSpecialTokens: true,
            chunkingStrategy: .vad
        )
        let audio = try AudioProcessor.loadAudioAsFloatArray(fromPath: url.path)
        let started = Date()
        let results = try await whisper.transcribe(audioArray: audio, decodeOptions: options)
        return Transcription(
            text: results.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines),
            audioSeconds: Double(audio.count) / Double(WhisperKit.sampleRate),
            processingSeconds: Date().timeIntervalSince(started)
        )
    }
}
