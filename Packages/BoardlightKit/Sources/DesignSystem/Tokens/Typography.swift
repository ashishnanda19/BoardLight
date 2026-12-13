import SwiftUI

/// Font files bundled with the app. PostScript names match the generated static instances.
public enum FontFace: String, CaseIterable, Sendable {
    case bricolageExtraBold = "BricolageGrotesque-ExtraBold"
    case bricolageBold = "BricolageGrotesque-Bold"
    case interRegular = "Inter-Regular"
    case interMedium = "Inter-Medium"
    case interSemiBold = "Inter-SemiBold"
    case devanagariSemiBold = "NotoSansDevanagari-SemiBold"
}

/// The type scale from the spec. Headings use Bricolage; everything else uses Inter.
public enum TypeStyle: CaseIterable, Sendable {
    case display, h1, h2, h3
    case body, bodyMedium, bodySemibold
    case small, smallMedium, smallSemibold
    case caption, captionSemibold
    /// Devanagari text (captions in हिंदी, the script toggle).
    case devanagari

    public var face: FontFace {
        switch self {
        case .display, .h1: .bricolageExtraBold
        case .h2, .h3: .bricolageBold
        case .body, .small, .caption: .interRegular
        case .bodyMedium, .smallMedium: .interMedium
        case .bodySemibold, .smallSemibold, .captionSemibold: .interSemiBold
        case .devanagari: .devanagariSemiBold
        }
    }

    public var size: CGFloat {
        switch self {
        case .display: 56
        case .h1: 36
        case .h2: 26
        case .h3: 20
        case .body, .bodyMedium, .bodySemibold: 15
        case .small, .smallMedium, .smallSemibold, .devanagari: 13
        case .caption, .captionSemibold: 12
        }
    }

    /// Letter spacing as a fraction of the point size (-2% to -3% on headings).
    public var trackingFraction: CGFloat {
        switch self {
        case .display: -0.03
        case .h1: -0.025
        case .h2, .h3: -0.02
        default: 0
        }
    }

    /// The SwiftUI text style each step scales with.
    var relativeTo: Font.TextStyle {
        switch self {
        case .display: .largeTitle
        case .h1: .title
        case .h2: .title2
        case .h3: .title3
        case .body, .bodyMedium, .bodySemibold: .body
        case .small, .smallMedium, .smallSemibold, .devanagari: .callout
        case .caption, .captionSemibold: .caption
        }
    }
}

// MARK: - Scale setting

private struct TypeScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1.0
}

public extension EnvironmentValues {
    /// One app-wide text scale (0.85...1.3), set from Settings > General.
    var typeScale: CGFloat {
        get { self[TypeScaleKey.self] }
        set { self[TypeScaleKey.self] = newValue }
    }
}

public extension Font {
    /// A font for a type-scale step at an explicit scale factor.
    static func bl(_ style: TypeStyle, scale: CGFloat = 1) -> Font {
        .custom(style.face.rawValue, fixedSize: (style.size * scale).rounded())
    }

    /// A Bricolage or Inter font at a custom size, for the few places outside the scale
    /// (countdown numerals, reel captions, thumbnails).
    static func bl(_ face: FontFace, size: CGFloat) -> Font {
        .custom(face.rawValue, fixedSize: size)
    }
}

struct TextStyleModifier: ViewModifier {
    let style: TypeStyle
    @Environment(\.typeScale) private var scale

    func body(content: Content) -> some View {
        content
            .font(.bl(style, scale: scale))
            .tracking(style.size * scale * style.trackingFraction)
    }
}

public extension View {
    /// Applies a type-scale step: font, size (scaled by `typeScale`) and tracking.
    func textStyle(_ style: TypeStyle) -> some View {
        modifier(TextStyleModifier(style: style))
    }
}
