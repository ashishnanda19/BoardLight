import AVFoundation
import Foundation

/// Who recorded a class: the person signed in when recording started.
public struct Creator: Codable, Hashable, Sendable {
    public var name: String?
    public var email: String

    public init(name: String?, email: String) {
        self.name = name
        self.email = email
    }

    /// The name, or the email of someone who hasn't given one.
    public var displayName: String { name.flatMap { $0.isEmpty ? nil : $0 } ?? email }
}

/// meta.json inside a class folder.
public struct LectureMeta: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public enum State: String, Codable, Sendable {
        /// Written when recording starts. Still this afterwards means the app didn't get to finish.
        case recording
        case recorded
    }

    public var version: Int
    public var id: UUID
    public var title: String
    public var recordedAt: Date
    public var duration: TimeInterval
    public var state: State
    public var script: CaptionScript
    public var source: String
    public var inputLogged: Bool
    /// The system pointer was left out of the video, to be drawn from events.json.
    /// Missing in classes recorded before this existed: their pointer is part of the picture.
    public var pointerHidden: Bool?
    /// Missing when nobody was signed in.
    public var creator: Creator?

    public init(id: UUID = UUID(), title: String, recordedAt: Date, duration: TimeInterval = 0, state: State = .recording, script: CaptionScript, source: String, inputLogged: Bool = false, creator: Creator? = nil) {
        self.version = Self.currentVersion
        self.id = id
        self.title = title
        self.recordedAt = recordedAt
        self.duration = duration
        self.state = state
        self.script = script
        self.source = source
        self.inputLogged = inputLogged
        self.creator = creator
    }
}

public enum LectureFolders {
    public static let metaName = "meta.json"
    public static let movieName = "original.mov"

    /// A new folder named after the date and time, e.g. "2026-12-13 10-30".
    public static func create(in root: URL, date: Date) throws -> URL {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH-mm"
        let base = formatter.string(from: date)
        var name = base
        var number = 2
        while FileManager.default.fileExists(atPath: root.appending(path: name).path) {
            name = "\(base) \(number)"
            number += 1
        }
        let folder = root.appending(path: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        return folder
    }

    public static func write(_ meta: LectureMeta, to folder: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(meta).write(to: folder.appending(path: metaName), options: .atomic)
    }

    public static func meta(in folder: URL) -> LectureMeta? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: folder.appending(path: metaName)) else { return nil }
        return try? decoder.decode(LectureMeta.self, from: data)
    }

    /// Keeps a renamed title, a changed caption script, edited notes and reel choices.
    static func save(_ lecture: Lecture) {
        guard let folder = lecture.folder, var meta = meta(in: folder) else { return }
        if !lecture.sections.isEmpty, var notes = NotesDocument.read(from: folder), notes.sections != lecture.sections {
            notes.sections = lecture.sections
            try? notes.write(to: folder)
        }
        if !lecture.reels.isEmpty, var document = ReelsDocument.read(from: folder) {
            let before = document
            for i in document.clips.indices {
                guard let reel = lecture.reels.first(where: { $0.id == document.clips[i].id }) else { continue }
                document.clips[i].title = reel.title
                document.clips[i].decision = reel.decision
            }
            if document != before { try? document.write(to: folder) }
        }
        guard meta.title != lecture.title || meta.script != lecture.script || meta.creator != lecture.creator else { return }
        meta.title = lecture.title
        meta.script = lecture.script
        meta.creator = lecture.creator
        try? write(meta, to: folder)
    }

    /// Every class folder in `root`, newest first. Folders can be moved or copied in and out freely.
    public static func scan(_ root: URL, excluding recording: URL? = nil) -> [Lecture] {
        let children = (try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        var seen = Set<UUID>()
        return children.compactMap { folder -> Lecture? in
            guard folder.lastPathComponent != recording?.lastPathComponent,
                  var meta = meta(in: folder),
                  FileManager.default.fileExists(atPath: folder.appending(path: movieName).path) else { return nil }
            if meta.state == .recording {
                // Interrupted (crash or power cut): keep whatever reached the disk.
                let seconds = readableSeconds(folder.appending(path: movieName))
                guard seconds > 0 else { return nil }
                meta.duration = seconds
                meta.state = .recorded
                try? write(meta, to: folder)
            }
            // A copied folder has the same id as the original.
            let id = seen.insert(meta.id).inserted ? meta.id : UUID()
            var lecture = Lecture(id: id, title: meta.title, recordedAt: meta.recordedAt, duration: meta.duration,
                                  status: .recorded, topic: .empty, script: meta.script,
                                  folder: folder, sourceName: meta.source, inputLogged: meta.inputLogged)
            lecture.creator = meta.creator
            let transcript = Transcript.read(from: folder)
            if let transcript { lecture.apply(transcript) }
            if let notes = NotesDocument.read(from: folder) { lecture.apply(notes) }
            if let reels = ReelsDocument.read(from: folder) { lecture.apply(reels, transcript: transcript) }
            return lecture
        }
        .sorted { $0.recordedAt > $1.recordedAt }
    }

    private static func readableSeconds(_ url: URL) -> Double {
        guard let file = try? AVAudioPlayer(contentsOf: url) else {
            // No sound track: ask for the picture's length.
            let seconds = AVURLAsset(url: url).duration.seconds
            return seconds.isFinite ? seconds : 0
        }
        return file.duration
    }
}
