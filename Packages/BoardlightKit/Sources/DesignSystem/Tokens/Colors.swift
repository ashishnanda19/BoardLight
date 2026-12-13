import AppKit
import SwiftUI

/// An sRGB colour stored as a 24-bit hex value, e.g. `0xFF5A1F`.
public struct RGBHex: Hashable, Sendable {
    public let value: UInt32
    public init(_ value: UInt32) { self.value = value }

    public var red: Double { Double((value >> 16) & 0xFF) / 255 }
    public var green: Double { Double((value >> 8) & 0xFF) / 255 }
    public var blue: Double { Double(value & 0xFF) / 255 }

    /// WCAG 2.x relative luminance.
    public var relativeLuminance: Double {
        func channel(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
    }

    /// WCAG 2.x contrast ratio between two colours (1...21).
    public static func contrastRatio(_ a: RGBHex, _ b: RGBHex) -> Double {
        let la = a.relativeLuminance, lb = b.relativeLuminance
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
    }
}

/// Every colour in the app. Views never hard-code a colour: they use `Palette`.
public enum ColorToken: String, CaseIterable, Sendable {
    case background, surface, ink, muted, line, accent, highlight, success, danger
    /// Text placed on an `accent` fill. Near-black in both modes (cream or white on orange fails 4.5:1).
    case onAccent
    /// Text placed on a `highlight` fill.
    case onHighlight
    /// Caption text burned into reels: white with a dark outline, same in both modes.
    case captionText
    case captionOutline

    public var light: RGBHex {
        switch self {
        case .background: RGBHex(0xFFF4E3)
        case .surface: RGBHex(0xFFFBF3)
        case .ink: RGBHex(0x15110E)
        case .muted: RGBHex(0x5E544B)
        case .line: RGBHex(0xE4D9C8)
        case .accent: RGBHex(0xFF5A1F)
        case .highlight: RGBHex(0xFFC83D)
        case .success: RGBHex(0x2E8B57)
        case .danger: RGBHex(0xD7263D)
        case .onAccent, .onHighlight, .captionOutline: RGBHex(0x15110E)
        case .captionText: RGBHex(0xFFFFFF)
        }
    }

    public var dark: RGBHex {
        switch self {
        case .background: RGBHex(0x15110E)
        case .surface: RGBHex(0x221C17)
        case .ink: RGBHex(0xFFF4E3)
        case .muted: RGBHex(0xC9BBA8)
        case .line: RGBHex(0x3A312A)
        case .accent: RGBHex(0xFF6B33)
        case .highlight: RGBHex(0xFFC83D)
        case .success: RGBHex(0x4CC38A)
        case .danger: RGBHex(0xFF5468)
        case .onAccent, .onHighlight, .captionOutline: RGBHex(0x15110E)
        case .captionText: RGBHex(0xFFFFFF)
        }
    }

    /// A dynamic colour that follows the effective appearance of the view it is drawn in.
    public var nsColor: NSColor {
        let light = self.light.nsColor, dark = self.dark.nsColor
        return NSColor(name: NSColor.Name("bl.\(rawValue)")) { appearance in
            switch appearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark]) {
            case .darkAqua?, .vibrantDark?: dark
            default: light
            }
        }
    }

    public var color: Color { Color(nsColor: nsColor) }
}

/// SwiftUI access to the colour tokens.
public enum Palette {
    public static let background = ColorToken.background.color
    public static let surface = ColorToken.surface.color
    public static let ink = ColorToken.ink.color
    public static let muted = ColorToken.muted.color
    public static let line = ColorToken.line.color
    public static let accent = ColorToken.accent.color
    public static let highlight = ColorToken.highlight.color
    public static let success = ColorToken.success.color
    public static let danger = ColorToken.danger.color
    public static let onAccent = ColorToken.onAccent.color
    public static let onHighlight = ColorToken.onHighlight.color
    public static let captionText = ColorToken.captionText.color
    public static let captionOutline = ColorToken.captionOutline.color
}

/// Pairs of colours that appear together, with the contrast they must meet.
/// The unit tests check every pair in both modes.
public enum ContrastRequirement {
    /// Body text and labels: WCAG AA, 4.5:1.
    public static let text: Double = 4.5
    /// Icons, bars, focus rings and other meaningful graphics: WCAG AA, 3:1.
    public static let graphic: Double = 3.0

    public struct Pair: Sendable {
        public let foreground: ColorToken
        public let background: ColorToken
        public let minimum: Double
    }

    public static let pairs: [Pair] = [
        // Text
        Pair(foreground: .ink, background: .background, minimum: text),
        Pair(foreground: .ink, background: .surface, minimum: text),
        Pair(foreground: .muted, background: .background, minimum: text),
        Pair(foreground: .muted, background: .surface, minimum: text),
        Pair(foreground: .danger, background: .background, minimum: text),
        Pair(foreground: .danger, background: .surface, minimum: text),
        Pair(foreground: .onAccent, background: .accent, minimum: text),
        Pair(foreground: .onHighlight, background: .highlight, minimum: text),
        Pair(foreground: .captionOutline, background: .captionText, minimum: text),
        // Graphics (icons, dots, bars on cards)
        Pair(foreground: .accent, background: .surface, minimum: graphic),
        Pair(foreground: .success, background: .background, minimum: graphic),
        Pair(foreground: .success, background: .surface, minimum: graphic),
        Pair(foreground: .danger, background: .surface, minimum: graphic),
    ]
}
