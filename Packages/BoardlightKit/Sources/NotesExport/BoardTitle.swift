import Foundation
import Vision

/// The title written at the top of a board or slide, if there clearly is one.
enum BoardTitle {
    struct Line: Equatable {
        var text: String
        /// Shares of the picture's height: the line's size, and its distance from the top.
        var height: Double
        var top: Double
        var confidence: Float
    }

    static func read(_ image: URL) -> String? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        guard (try? VNImageRequestHandler(url: image).perform([request])) != nil else { return nil }
        return choose((request.results ?? []).compactMap { observation in
            guard let best = observation.topCandidates(1).first else { return nil }
            let box = observation.boundingBox
            return Line(text: best.string, height: box.height, top: 1 - box.maxY, confidence: best.confidence)
        })
    }

    /// The highest line that is short, readable and bigger than the rest.
    static func choose(_ lines: [Line]) -> String? {
        let title = lines.indices.sorted { lines[$0].top < lines[$1].top }.first { i in
            let line = lines[i]
            let others = lines.indices.filter { $0 != i }.map { lines[$0].height }.sorted()
            let typical = others.isEmpty ? 0 : others[others.count / 2]
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let letters = text.filter(\.isLetter).count
            return line.confidence >= 0.5
                // Not the menu bar, and no lower than the upper part of the board.
                && line.top > 0.03 && line.top < 0.4
                && line.height >= 0.03 && line.height >= typical * 1.12
                && text.count <= 48 && text.split(separator: " ").count <= 7
                && letters >= 4 && Double(letters) >= Double(text.count) * 0.6
        }.map { lines[$0] }
        return title?.text.trimmingCharacters(in: CharacterSet(charactersIn: " :.-–"))
    }
}
