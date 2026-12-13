import Foundation
import Library

public enum ServerNotesError: LocalizedError {
    case wrongShape

    public var errorDescription: String? { "The notes server sent something unexpected." }
}

/// Asks the Boardlight server to write the notes with Claude (SPEC 4.3 and 4.6). Only the text of
/// the transcript is sent, never audio or video. No API key is ever in the app.
public struct ServerNotesProvider: NotesProvider {
    public var mode: NotesMode { .ai }
    let access: ServerAccess
    /// One AI credit covers one class, so the server needs to know which class this is.
    let lecture: UUID
    let session: URLSession

    public init(access: ServerAccess, lecture: UUID, session: URLSession = .shared) {
        self.access = access
        self.lecture = lecture
        self.session = session
    }

    struct Request: Codable {
        struct Section: Codable {
            var start: Double
            var end: Double
            var text: String
        }
        var lectureId: UUID
        var title: String
        var script: String
        var sections: [Section]
    }

    struct Response: Codable {
        var sections: [WrittenSection]
    }

    public func write(_ sections: [SectionText], title: String, script: CaptionScript) async throws -> [WrittenSection] {
        var request = access.request("v1/notes")
        request.timeoutInterval = 180
        request.httpBody = try JSONEncoder().encode(Request(
            lectureId: lecture, title: title, script: script.rawValue,
            sections: sections.map { .init(start: $0.start, end: $0.end, text: $0.words.map(\.text).joined(separator: " ")) }))
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw ServerError(status: status, body: data) }
        guard let body = try? JSONDecoder().decode(Response.self, from: data), body.sections.count == sections.count else {
            throw ServerNotesError.wrongShape
        }
        return body.sections
    }
}
