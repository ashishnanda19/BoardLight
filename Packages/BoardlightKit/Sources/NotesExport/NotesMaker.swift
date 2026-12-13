import EventLog
import Foundation
import Library
import Sections
import Snapshots

public enum NotesError: LocalizedError {
    case nothingToSay

    public var errorDescription: String? {
        "There's no speech and no board writing in this class, so there's nothing to make notes from."
    }
}

/// Transcript and video in, notes.json, snapshots and notes.pdf out.
public struct NotesMaker: NotesService {
    /// The Boardlight server, when someone is signed in. Without it notes are made on the Mac.
    let server: @Sendable () -> ServerAccess?
    let readTitle: @Sendable (URL) -> String?
    /// For all the board titles of one class together. The first read after installing takes
    /// about half a minute while the system prepares its models, and it has been seen to stall.
    let titleTimeLimit: TimeInterval

    public init(server: @escaping @Sendable () -> ServerAccess? = { nil }) {
        self.init(server: server, readTitle: { BoardTitle.read($0) })
    }

    init(server: @escaping @Sendable () -> ServerAccess? = { nil }, readTitle: @escaping @Sendable (URL) -> String?,
         titleTimeLimit: TimeInterval = 90) {
        self.server = server
        self.readTitle = readTitle
        self.titleTimeLimit = titleTimeLimit
    }

    static let snapshotsPerSection = 3

    public func makeNotes(folder: URL, meta: LectureMeta, transcript: Transcript, basicOnly: Bool,
                          progress: @escaping @Sendable (TranscriptionStage) -> Void) async throws -> NotesDocument {
        let script = transcript.words(meta.script) != nil ? meta.script : .hinglish
        let words = transcript.words(script) ?? []

        progress(.findingBoard(0))
        let strokes = (try? EventLogDocument.read(from: folder.appending(path: "events.json"))).map(BoardSnapshots.strokes) ?? []
        // Built aside, so a cancelled run leaves the old notes whole.
        let building = "snapshots.partial"
        let partial = folder.appending(path: building)
        defer { try? FileManager.default.removeItem(at: partial) }
        var found: [BoardSnapshot] = []
        do {
            found = try await BoardSnapshots.extract(movie: folder.appending(path: LectureFolders.movieName), strokes: strokes,
                                                     folder: folder, subfolder: building) { progress(.findingBoard($0)) }
        } catch SnapshotError.noVideo {
            // Notes can still be written from the words.
        }
        guard !words.isEmpty || !found.isEmpty else { throw NotesError.nothingToSay }

        progress(.writingNotes)
        let ranges = SectionSplitter.split(words: words, duration: meta.duration, snapshotTimes: found.map(\.time))
        let texts = ranges.map { SectionText(start: $0.start, end: $0.end, words: $0.words) }
        var (written, mode, skipped) = try await write(texts, folder: folder, meta: meta, script: script, basicOnly: basicOnly)
        if mode == .basic {
            // A title written on the board beats one guessed from the words.
            let deadline = Date(timeIntervalSinceNow: titleTimeLimit)
            var stalled = false
            for (i, range) in ranges.enumerated() where !stalled {
                var titles: [String] = []
                for snapshot in pick(range.snapshots.map { found[$0] }) where !stalled {
                    let picture = folder.appending(path: snapshot.file)
                    guard let answer = await answer(within: deadline.timeIntervalSinceNow, from: { [readTitle] in readTitle(picture) }) else {
                        stalled = true // headings from the words will do
                        continue
                    }
                    guard let title = answer,
                          !titles.contains(where: { $0.caseInsensitiveCompare(title) == .orderedSame }) else { continue }
                    titles.append(title)
                }
                if !titles.isEmpty { written[i].heading = titles.prefix(2).joined(separator: " · ") }
            }
        }
        try Task.checkCancellation()

        let final = folder.appending(path: NotesDocument.snapshotFolder)
        try? FileManager.default.removeItem(at: final)
        if !found.isEmpty { try FileManager.default.moveItem(at: partial, to: final) }

        let sections = zip(ranges, written).map { range, text in
            NotesSection(heading: text.heading, keyPoints: text.keyPoints, start: range.start, end: range.end, topic: .empty,
                         snapshots: pick(range.snapshots.map { found[$0] })
                            .map { $0.file.replacingOccurrences(of: building, with: NotesDocument.snapshotFolder) })
        }
        var notes = NotesDocument(mode: mode, script: script, sections: sections, noWritingDetected: found.isEmpty)
        notes.aiSkipped = skipped
        notes.pageCount = try writePDF(notes, folder: folder, meta: meta)
        try notes.write(to: folder)
        return notes
    }

    public func writePDF(_ notes: NotesDocument, folder: URL, meta: LectureMeta) throws -> Int {
        try NotesPDF.write(notes, meta: meta, folder: folder, to: folder.appending(path: NotesDocument.pdfName))
    }

    /// The server if it may be used and it answers, else the Mac, with the reason it didn't.
    /// Notes Claude wrote before are never swapped for basic ones because the server failed.
    private func write(_ sections: [SectionText], folder: URL, meta: LectureMeta, script: CaptionScript,
                       basicOnly: Bool) async throws -> ([WrittenSection], NotesMode, skipped: String?) {
        var skipped: String?
        if !basicOnly, let access = server(), sections.contains(where: { !$0.words.isEmpty }) {
            do {
                let provider = ServerNotesProvider(access: access, lecture: meta.id)
                return (try await provider.write(sections, title: meta.title, script: script), provider.mode, nil)
            } catch {
                try Task.checkCancellation()
                if NotesDocument.read(from: folder)?.mode == .ai { throw error }
                skipped = error is URLError ? "The Boardlight server can't be reached." : error.localizedDescription
            }
        }
        let basic = BasicNotesProvider()
        return (try await basic.write(sections, title: meta.title, script: script), basic.mode, skipped)
    }

    /// Drops a board that a later one repeats and adds to, then keeps the last few.
    private func pick(_ snapshots: [BoardSnapshot]) -> [BoardSnapshot] {
        let distinct = snapshots.indices.filter { i in
            !snapshots.indices.contains { $0 > i && SnapshotDetector.contains(snapshots[$0].frame, snapshots[i].frame) }
        }.map { snapshots[$0] }
        return Array(distinct.suffix(Self.snapshotsPerSection))
    }
}
