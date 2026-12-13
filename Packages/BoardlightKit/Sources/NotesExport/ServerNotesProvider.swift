import Foundation
import Library

public enum ServerNotesError: LocalizedError {
    case badResponse(Int), wrongShape

    public var errorDescription: String? {
        switch self {
        case .badResponse(402): "You're out of AI credits."
        case .badResponse(let status): "The notes server answered with an error (\(status))."
        case .wrongShape: "The notes server sent something unexpected."
        }
    }
}

/// Asks the Boardlight server to write the notes with Claude (SPEC 4.3 and 4.6). Only the text of
/// the transcript is sent, never audio or video. No API key is ever in the app.
public struct ServerNotesProvider: NotesProvider {
    public var mode: NotesMode { .ai }
    let base: URL
    let session: URLSession

    public init(base: URL, session: URLSession = .shared) {
        self.base = base
        self.session = session
    }

    struct Request: Codable {
        struct Section: Codable {
            var start: Double
            var end: Double
            var text: String
        }
        var title: String
        var script: String
        var sections: [Section]
    }

    struct Response: Codable {
        var sections: [WrittenSection]
    }

    public func write(_ sections: [SectionText], title: String, script: CaptionScript) async throws -> [WrittenSection] {
        var request = URLRequest(url: base.appending(path: "v1/notes"))
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Request(
            title: title, script: script.rawValue,
            sections: sections.map { .init(start: $0.start, end: $0.end, text: $0.words.map(\.text).joined(separator: " ")) }))
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw ServerNotesError.badResponse(status) }
        guard let body = try? JSONDecoder().decode(Response.self, from: data), body.sections.count == sections.count else {
            throw ServerNotesError.wrongShape
        }
        return body.sections
    }
}
