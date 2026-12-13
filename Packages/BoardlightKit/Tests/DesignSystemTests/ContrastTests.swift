import XCTest
@testable import DesignSystem

final class ContrastTests: XCTestCase {
    func testEveryTokenPairMeetsItsMinimumInLightAndDark() {
        for pair in ContrastRequirement.pairs {
            let light = RGBHex.contrastRatio(pair.foreground.light, pair.background.light)
            let dark = RGBHex.contrastRatio(pair.foreground.dark, pair.background.dark)
            XCTAssertGreaterThanOrEqual(light, pair.minimum, "light: \(pair.foreground) on \(pair.background) is \(String(format: "%.2f", light)):1")
            XCTAssertGreaterThanOrEqual(dark, pair.minimum, "dark: \(pair.foreground) on \(pair.background) is \(String(format: "%.2f", dark)):1")
        }
    }

    func testMainTextPairsPassAA() {
        for bg in [ColorToken.background, .surface] {
            for fg in [ColorToken.ink, .muted] {
                XCTAssertGreaterThanOrEqual(RGBHex.contrastRatio(fg.light, bg.light), 4.5, "\(fg) on \(bg) light")
                XCTAssertGreaterThanOrEqual(RGBHex.contrastRatio(fg.dark, bg.dark), 4.5, "\(fg) on \(bg) dark")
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
        XCTAssertEqual(ColorToken.accent.dark, RGBHex(0xFF6B33))
        XCTAssertEqual(ColorToken.highlight.dark, RGBHex(0xFFC83D))
    }

    func testBundledFontsRegister() {
        XCTAssertEqual(FontRegistry.registerAll(), [])
        for face in FontFace.allCases {
            XCTAssertNotNil(NSFont(name: face.rawValue, size: 12), "\(face.rawValue) not available after registration")
        }
        XCTAssertEqual(FontRegistry.licenseURLs.count, 3)
    }
}
