import AVFoundation
import DesignSystem
import SwiftUI

/// A frame from a recording, cached for the session.
struct VideoThumbnail: View {
    let url: URL
    @State private var image: CGImage?
    @MainActor private static var cache: [URL: CGImage] = [:]

    var body: some View {
        Group {
            if let image {
                Color.clear.overlay(Image(decorative: image, scale: 1).resizable().scaledToFill()).clipped()
            } else {
                Palette.line
            }
        }
        .task(id: url) { await load() }
    }

    private func load() async {
        if let cached = Self.cache[url] {
            image = cached
            return
        }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 800, height: 800)
        // One second in, or the first frame of a very short recording.
        let late = try? await generator.image(at: CMTime(seconds: 1, preferredTimescale: 600)).image
        var frame = late
        if frame == nil { frame = try? await generator.image(at: .zero).image }
        Self.cache[url] = frame
        image = frame
    }
}
