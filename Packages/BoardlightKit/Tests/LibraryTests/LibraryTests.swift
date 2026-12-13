import XCTest
@testable import Library

final class PriceConfigTests: XCTestCase {
    func testBundledConfigHasEveryPlan() throws {
        let config = try PriceConfig.loadBundled()
        XCTAssertEqual(Set(config.plans.map(\.id)), Set(PlanID.allCases))
        XCTAssertEqual(config.plans.filter(\.recommended).count, 1, "exactly one plan is marked Most popular")
    }

    func testPricesMatchSpec() throws {
        let c = try PriceConfig.loadBundled()
        XCTAssertEqual(c.plan(.creator).inr.once, 999)
        XCTAssertEqual(c.plan(.creator).usd.once, 19)
        XCTAssertEqual(c.plan(.pro).inr.monthly, 299)
        XCTAssertEqual(c.plan(.pro).inr.yearly, 2499)
        XCTAssertEqual(c.plan(.pro).usd.monthly, 7)
        XCTAssertEqual(c.plan(.pro).usd.yearly, 59)
        XCTAssertEqual(c.plan(.institute).inr.monthly, 1999)
        XCTAssertEqual(c.plan(.institute).usd.monthly, 39)
        XCTAssertEqual(c.plan(.free).credits, 3)
        XCTAssertEqual(c.plan(.creator).credits, 20)
        XCTAssertEqual(c.plan(.pro).credits, 60)
        XCTAssertEqual(c.plan(.institute).credits, 400)
        XCTAssertEqual(c.creditPack.credits, 25)
        XCTAssertEqual(c.creditPack.inr, 149)
        XCTAssertEqual(c.creditPack.usd, 3)
    }

    func testYearlySaving() {
        XCTAssertEqual(PlanPrice(monthly: 299, yearly: 2499).yearlySavingPercent, 30)
    }

    func testCurrencyDetection() {
        XCTAssertEqual(Currency.detect(locale: Locale(identifier: "en_IN")), .inr)
        XCTAssertEqual(Currency.detect(locale: Locale(identifier: "hi_IN")), .inr)
        XCTAssertEqual(Currency.detect(locale: Locale(identifier: "en_US")), .usd)
        XCTAssertEqual(Currency.inr.format(2499), "₹2,499")
        XCTAssertEqual(Currency.inr.format(19990), "₹19,990")
    }
}

final class MockDataTests: XCTestCase {
    @MainActor func testSixLecturesWithMixedStatuses() {
        let lectures = LectureStore.sampleLectures()
        XCTAssertEqual(lectures.count, 6)
        XCTAssertTrue(lectures.contains { if case .processing(_, let p, _) = $0.status { return abs(p - 0.42) < 0.001 }; return false })
        XCTAssertTrue(lectures.contains { $0.status == .ready })
        XCTAssertTrue(lectures.contains { if case .failed = $0.status { return true }; return false })
    }

    func testTranscriptMarksFillersAndPauses() {
        let p = SampleTranscript.parse("Okay toh _umm_ aaj [2.4] recursion", starts: [10])
        let tokens = p[0].tokens
        XCTAssertEqual(tokens.count, 6)
        guard case .word(_, "umm", _, _, true) = tokens[2] else { return XCTFail("umm should be a filler") }
        guard case .pause(_, _, 2.4) = tokens[4] else { return XCTFail("expected pause") }
        guard case .word(_, "recursion", let start, _, false) = tokens[5] else { return XCTFail() }
        XCTAssertEqual(start, 10 + 4 * SampleTranscript.secondsPerWord + 2.4, accuracy: 0.001)
    }

    func testFormatting() {
        XCTAssertEqual(Format.duration(45 * 60 + 12), "45:12")
        XCTAssertEqual(Format.duration(3725), "1:02:05")
        XCTAssertEqual(Format.savings(220), "3 min 40 s")
    }
}

final class LectureFolderTests: XCTestCase {
    private var root: URL!

    override func setUp() {
        root = FileManager.default.temporaryDirectory.appending(path: "bl-lib-\(UUID())", directoryHint: .isDirectory)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeFolder(title: String, at date: Date, state: LectureMeta.State = .recorded) throws -> URL {
        let folder = try LectureFolders.create(in: root, date: date)
        try LectureFolders.write(LectureMeta(title: title, recordedAt: date, duration: 90, state: state, script: .hinglish, source: "Display"), to: folder)
        try Data("not a real movie".utf8).write(to: folder.appending(path: LectureFolders.movieName))
        return folder
    }

    @MainActor
    func testScanShowsClassFoldersNewestFirst() throws {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        _ = try makeFolder(title: "Older", at: now.addingTimeInterval(-3600))
        let newer = try makeFolder(title: "Newer", at: now)
        try FileManager.default.createDirectory(at: root.appending(path: "holiday photos"), withIntermediateDirectories: true)

        let store = LectureStore()
        store.showFolder(root)
        XCTAssertEqual(store.lectures.map(\.title), ["Newer", "Older"])
        XCTAssertEqual(store.lectures[0].status, .recorded)
        XCTAssertEqual(store.lectures[0].folder?.lastPathComponent, newer.lastPathComponent)
        XCTAssertEqual(LectureFolders.scan(root, excluding: newer).map(\.title), ["Older"], "the class being recorded is hidden")
    }

    @MainActor
    func testRenamingIsSavedAndTheFolderKeepsItsName() throws {
        let folder = try makeFolder(title: "Untitled class", at: Date())
        let store = LectureStore()
        store.showFolder(root)
        store.update(store.lectures[0].id) { $0.title = "Recursion" }
        XCTAssertEqual(LectureFolders.meta(in: folder)?.title, "Recursion")
        store.showFolder(root)
        XCTAssertEqual(store.lectures.map(\.title), ["Recursion"])
    }

    func testTwoClassesInTheSameMinuteGetSeparateFolders() throws {
        let date = Date()
        let first = try LectureFolders.create(in: root, date: date)
        let second = try LectureFolders.create(in: root, date: date)
        XCTAssertNotEqual(first.lastPathComponent, second.lastPathComponent)
    }

    func testAnInterruptedRecordingWithNoReadableVideoIsNotListed() throws {
        _ = try makeFolder(title: "Crashed", at: Date(), state: .recording)
        XCTAssertTrue(LectureFolders.scan(root).isEmpty)
    }
}
