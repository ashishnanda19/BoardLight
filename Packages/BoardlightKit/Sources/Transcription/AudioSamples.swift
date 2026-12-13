import AVFoundation

/// A recording's sound as 16 kHz mono samples, which is what Whisper listens to.
///
/// Read with Apple's reader: WhisperKit's own loader fails on many lengths of 48 kHz audio,
/// and on most recordings longer than ten minutes.
enum AudioSamples {
    static let rate = 16_000.0

    static func load(_ url: URL) async throws -> [Float] {
        let asset = AVURLAsset(url: url)
        guard let tracks = try? await asset.loadTracks(withMediaType: .audio), !tracks.isEmpty else {
            throw WhisperServiceError.noSound
        }
        let output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
        ])
        let reader = try AVAssetReader(asset: asset)
        reader.add(output)
        guard reader.startReading() else { throw WhisperServiceError.unreadable }
        var samples: [Float] = []
        while let buffer = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let bytes = CMBlockBufferGetDataLength(block)
            let start = samples.count
            samples.append(contentsOf: repeatElement(0, count: bytes / MemoryLayout<Float>.size))
            samples.withUnsafeMutableBytes { all in
                let into = UnsafeMutableRawBufferPointer(rebasing: all[(start * MemoryLayout<Float>.size)...])
                _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: into.count, destination: into.baseAddress!)
            }
        }
        // Stopping part of the way must not pass for a shorter class.
        guard reader.status == .completed else { throw WhisperServiceError.unreadable }
        guard !samples.isEmpty else { throw WhisperServiceError.noSound }
        return samples
    }
}
