import Foundation

/// notes.json inside a class folder: the editable notes that `notes.pdf` is drawn from.
public struct NotesDocument: Codable, Hashable, Sendable {
    public static let currentVersion = 1
    public static let fileName = "notes.json"
    public static let pdfName = "notes.pdf"
    public static let snapshotFolder = "snapshots"

    public var version: Int
    public var mode: NotesMode
    public var script: CaptionScript
    public var sections: [NotesSection]
    /// Why Claude didn't write these, when it was asked to and couldn't.
    public var aiSkipped: String?
    /// No board picture was found: the screen never changed and then held still.
    public var noWritingDetected: Bool
    public var pageCount: Int

    public init(mode: NotesMode, script: CaptionScript, sections: [NotesSection], noWritingDetected: Bool = false, pageCount: Int = 0) {
        self.version = Self.currentVersion
        self.mode = mode
        self.script = script
        self.sections = sections
        self.noWritingDetected = noWritingDetected
        self.pageCount = pageCount
    }

    public static func read(from folder: URL) -> NotesDocument? {
        guard let data = try? Data(contentsOf: folder.appending(path: fileName)) else { return nil }
        return try? JSONDecoder().decode(NotesDocument.self, from: data)
    }

    public func write(to folder: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: folder.appending(path: Self.fileName), options: .atomic)
    }
}

/// What the app needs to turn a transcribed class into notes.
public protocol NotesService: Sendable {
    /// Finds the board pictures, writes the sections and saves notes.json and notes.pdf.
    /// `basicOnly` keeps this run on the Mac, so it spends no AI credit.
    func makeNotes(folder: URL, meta: LectureMeta, transcript: Transcript, basicOnly: Bool,
                   progress: @escaping @Sendable (TranscriptionStage) -> Void) async throws -> NotesDocument
    /// Redraws notes.pdf from edited notes and returns the page count.
    func writePDF(_ notes: NotesDocument, folder: URL, meta: LectureMeta) throws -> Int
}
