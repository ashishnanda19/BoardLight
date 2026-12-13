import Foundation

/// A stretch of the class chosen to be a reel.
public struct ReelClip: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var title: String
    /// Times in the recording.
    public var start: TimeInterval
    public var end: TimeInterval
    /// Length once fillers and pauses are removed.
    public var duration: TimeInterval
    public var decision: KeepDecision
    /// A still for the card, as a path inside the class folder.
    public var picture: String?

    public init(id: UUID = UUID(), title: String, start: TimeInterval, end: TimeInterval, duration: TimeInterval,
                decision: KeepDecision = .undecided, picture: String? = nil) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.duration = duration
        self.decision = decision
        self.picture = picture
    }
}

/// reels/reels.json inside a class folder. Videos are only written on export.
public struct ReelsDocument: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public static let folderName = "reels"
    public static let fileName = "reels/reels.json"

    public var version: Int
    public var clips: [ReelClip]

    public init(clips: [ReelClip]) {
        self.version = Self.currentVersion
        self.clips = clips
    }

    public static func read(from folder: URL) -> ReelsDocument? {
        guard let data = try? Data(contentsOf: folder.appending(path: fileName)) else { return nil }
        return try? JSONDecoder().decode(ReelsDocument.self, from: data)
    }

    public func write(to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder.appending(path: Self.folderName), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        try encoder.encode(self).write(to: folder.appending(path: Self.fileName), options: .atomic)
    }
}

/// Chooses the reels of a class.
public protocol ReelService: Sendable {
    /// Adds clips that don't overlap the ones already in `folder`, saves and returns them all.
    func pickReels(folder: URL, meta: LectureMeta, transcript: Transcript,
                   progress: @escaping @Sendable (Double) -> Void) async throws -> ReelsDocument
}
