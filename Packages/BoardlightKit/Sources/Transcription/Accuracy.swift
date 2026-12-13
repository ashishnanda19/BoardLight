import Foundation

/// Word error rate: (substitutions + deletions + insertions) / words in the reference.
public struct WordErrorRate: Equatable, Sendable {
    public let substitutions: Int
    public let deletions: Int
    public let insertions: Int
    public let referenceCount: Int

    public var errors: Int { substitutions + deletions + insertions }
    public var rate: Double {
        referenceCount == 0 ? (insertions == 0 ? 0 : 1) : Double(errors) / Double(referenceCount)
    }

    public init(substitutions: Int, deletions: Int, insertions: Int, referenceCount: Int) {
        self.substitutions = substitutions
        self.deletions = deletions
        self.insertions = insertions
        self.referenceCount = referenceCount
    }

    /// Levenshtein alignment over words.
    public static func between(reference: [String], hypothesis: [String]) -> WordErrorRate {
        struct Cell {
            var s = 0, d = 0, i = 0
            var cost: Int { s + d + i }
        }
        var row = (0...hypothesis.count).map { Cell(i: $0) }
        for (r, word) in reference.enumerated() {
            var previousDiagonal = row[0]
            row[0] = Cell(d: r + 1)
            for h in stride(from: 1, through: hypothesis.count, by: 1) {
                var best = previousDiagonal
                if word != hypothesis[h - 1] { best.s += 1 }
                var deletion = row[h]
                deletion.d += 1
                var insertion = row[h - 1]
                insertion.i += 1
                if deletion.cost < best.cost { best = deletion }
                if insertion.cost < best.cost { best = insertion }
                previousDiagonal = row[h]
                row[h] = best
            }
        }
        let end = row[hypothesis.count]
        return WordErrorRate(substitutions: end.s, deletions: end.d, insertions: end.i, referenceCount: reference.count)
    }
}

/// SPEC Milestone 2: stop if the error rate is above 20% on more than a quarter of the files.
public struct AccuracyGate: Equatable, Sendable {
    public static let maximumRate = 0.20
    public static let maximumFailingShare = 0.25

    public let failingFiles: Int
    public let totalFiles: Int

    public init(rates: [Double]) {
        failingFiles = rates.filter { $0 > Self.maximumRate }.count
        totalFiles = rates.count
    }

    public var passes: Bool {
        totalFiles > 0 && Double(failingFiles) <= Double(totalFiles) * Self.maximumFailingShare
    }
}
