import XCTest
@testable import Transcription

final class TranscriptionTests: XCTestCase {
    func testStrictWordsDropPunctuationAndCase() {
        XCTAssertEqual(HinglishText.strictWords("Okay, toh RECURSION — it's fun।"), ["okay", "toh", "recursion", "its", "fun"])
        XCTAssertEqual(HinglishText.strictWords("पेज २४ देखो।"), ["पेज", "24", "देखो"])
    }

    func testRomanisationHandlesSchwaDeletion() {
        XCTAssertEqual(HinglishText.romanise("करता"), "karta")
        XCTAssertEqual(HinglishText.romanise("समझना"), "samajhna")
        XCTAssertEqual(HinglishText.romanise("कमल"), "kamal")
        XCTAssertEqual(HinglishText.romanise("लड़का"), "ladka")
        XCTAssertEqual(HinglishText.romanise("recursion"), "recursion")
    }

    func testDevanagariAndRomanHinglishMatchLeniently() {
        let devanagari = "आज हम recursion पढ़ेंगे, यह नहीं रुकता।"
        let roman = "Aaj hum recursion padhenge, yeh nahi rukta"
        let lenient = WordErrorRate.between(reference: HinglishText.lenientWords(roman), hypothesis: HinglishText.lenientWords(devanagari))
        XCTAssertEqual(lenient.errors, 0, "\(HinglishText.lenientWords(roman)) vs \(HinglishText.lenientWords(devanagari))")
        let strict = WordErrorRate.between(reference: HinglishText.strictWords(roman), hypothesis: HinglishText.strictWords(devanagari))
        XCTAssertEqual(strict.errors, 6)
    }

    func testEnglishWordWrittenInDevanagariIsStillAnError() {
        let rate = WordErrorRate.between(reference: HinglishText.lenientWords("ek recursion function"),
                                         hypothesis: HinglishText.lenientWords("एक रिकर्शन function"))
        XCTAssertEqual(rate.substitutions, 1)
        XCTAssertEqual(rate.errors, 1)
    }

    func testWordErrorRateCountsEachKindOfError() {
        let rate = WordErrorRate.between(reference: ["a", "b", "c", "d"], hypothesis: ["a", "x", "c", "d", "e"])
        XCTAssertEqual(rate, WordErrorRate(substitutions: 1, deletions: 0, insertions: 1, referenceCount: 4))
        XCTAssertEqual(rate.rate, 0.5)
        XCTAssertEqual(WordErrorRate.between(reference: ["a", "b"], hypothesis: []).deletions, 2)
        XCTAssertEqual(WordErrorRate.between(reference: [], hypothesis: ["a"]).rate, 1)
    }

    func testGateFailsOnlyWhenMoreThanAQuarterOfFilesAreAboveTwentyPercent() {
        XCTAssertTrue(AccuracyGate(rates: [0.21, 0.1, 0.1, 0.1]).passes)
        XCTAssertFalse(AccuracyGate(rates: [0.21, 0.3, 0.1, 0.1]).passes)
        XCTAssertTrue(AccuracyGate(rates: [0.20]).passes)
        XCTAssertFalse(AccuracyGate(rates: []).passes)
    }
}
