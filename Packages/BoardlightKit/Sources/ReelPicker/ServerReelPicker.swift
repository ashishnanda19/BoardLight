import Foundation
import Library

/// Asks the Boardlight server to have Claude choose the clips. Only transcript text is sent.
struct ServerReelPicker {
    let base: URL
    var session: URLSession = .shared

    struct Request: Codable {
        struct Line: Codable {
            var start: Double
            var end: Double
            var text: String
        }
        var title: String
        var script: String
        var count: Int
        var sentences: [Line]
    }

    struct Response: Codable {
        struct Clip: Codable {
            var first: Int
            var last: Int
            var title: String
        }
        var clips: [Clip]
    }

    func choose(_ sentences: [Sentence], title: String, script: CaptionScript, count: Int) async throws -> [Choice] {
        var request = URLRequest(url: base.appending(path: "v1/reels"))
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Request(
            title: title, script: script.rawValue, count: count,
            sentences: sentences.map { .init(start: $0.start, end: $0.end, text: $0.text) }))
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Response.self, from: data).clips.map {
            Choice(first: $0.first, last: $0.last, title: $0.title)
        }
    }

    /// Keeps only answers that point at real sentences, are the right length and don't overlap.
    static func usable(_ choices: [Choice], in sentences: [Sentence], count: Int,
                       avoiding taken: [ClosedRange<TimeInterval>]) -> [Choice] {
        var used = taken
        var result: [Choice] = []
        for choice in choices where result.count < count {
            guard sentences.indices.contains(choice.first), sentences.indices.contains(choice.last), choice.first <= choice.last
            else { continue }
            let span = sentences[choice.first].start...sentences[choice.last].end
            // A little grace: the model counts seconds only roughly.
            guard (ReelChooser.length.lowerBound - 2...ReelChooser.length.upperBound + 5).contains(span.upperBound - span.lowerBound),
                  !used.contains(where: { $0.lowerBound < span.upperBound && span.lowerBound < $0.upperBound }) else { continue }
            used.append(span)
            result.append(choice)
        }
        return result.sorted { $0.first < $1.first }
    }
}
