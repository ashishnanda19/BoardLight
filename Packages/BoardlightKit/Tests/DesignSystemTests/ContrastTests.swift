import XCTest
@testable import DesignSystem

final class ContrastTests: XCTestCase {
    func testEveryTokenPairMeetsItsMinimum() {
        for pair in ContrastRequirement.pairs {
            let ratio = RGBHex.contrastRatio(pair.foreground.light, pair.background.light)
            XCTAssertGreaterThanOrEqual(ratio, pair.minimum, "\(pair.foreground) on \(pair.background) is \(String(format: "%.2f", ratio)):1")
        }
    }

    func testMainTextPairsPassAA() {
        for bg in [ColorToken.background, .surface] {
            for fg in [ColorToken.ink, .muted] {
                XCTAssertGreaterThanOrEqual(RGBHex.contrastRatio(fg.light, bg.light), 4.5, "\(fg) on \(bg)")
            }
        }
    }

    func testContrastFormulaMatchesKnownValues() {
        XCTAssertEqual(RGBHex.contrastRatio(RGBHex(0x000000), RGBHex(0xFFFFFF)), 21, accuracy: 0.01)
        XCTAssertEqual(RGBHex.contrastRatio(RGBHex(0x777777), RGBHex(0xFFFFFF)), 4.48, accuracy: 0.01)
    }

    func testTokensMatchSpecHexValues() {
        XCTAssertEqual(ColorToken.background.light, RGBHex(0xFFF4E3))
        XCTAssertEqual(ColorToken.accent.light, RGBHex(0xFF5A1F))
        XCTAssertEqual(ColorToken.highlight.light, RGBHex(0xFFC83D))
    }

    func testBundledFontsRegister() {
        XCTAssertEqual(FontRegistry.registerAll(), [])
        for face in FontFace.allCases {
            XCTAssertNotNil(NSFont(name: face.rawValue, size: 12), "\(face.rawValue) not available after registration")
        }
        XCTAssertEqual(FontRegistry.licenseURLs.count, 3)
    }
}
