import SwiftUI

// MARK: - Hard shadow (the signature look)

/// A solid ink shadow offset 4 pt right and down, no blur. When `interactive`, hovering lifts the
/// element 2 pt up-left so the shadow reads as 6 pt; pressing pushes it into the shadow.
struct HardShadowModifier: ViewModifier {
    let cornerRadius: CGFloat
    let interactive: Bool
    let isPressed: Bool
    let isEnabled: Bool

    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var lift: CGFloat {
        guard interactive, isEnabled else { return 0 }
        if isPressed { return -HardShadow.hoverLift }
        return hovering ? HardShadow.hoverLift : 0
    }

    func body(content: Content) -> some View {
        content
            // Offset does not change layout, so the shadow (drawn in the layout frame) stays put.
            .offset(x: reduceMotion ? 0 : -lift, y: reduceMotion ? 0 : -lift)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Palette.ink)
                    .offset(x: HardShadow.offset, y: HardShadow.offset)
                    .opacity(isEnabled ? 1 : 0.35)
            )
            .onHover { hovering = $0 }
            .animation(reduceMotion ? Motion.fade : Motion.hover, value: lift)
    }
}

public extension View {
    /// Adds the hard ink shadow. Leave 4-6 pt of room right and below so it is not clipped.
    func hardShadow(cornerRadius: CGFloat, interactive: Bool = false, isPressed: Bool = false, isEnabled: Bool = true) -> some View {
        modifier(HardShadowModifier(cornerRadius: cornerRadius, interactive: interactive, isPressed: isPressed, isEnabled: isEnabled))
    }

    /// Fill + 2 pt ink border in a rounded shape.
    func inkBordered(fill: Color = Palette.surface, cornerRadius: CGFloat = Radius.card, lineWidth: CGFloat = Stroke.border, stroke: Color = Palette.ink) -> some View {
        background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(stroke, lineWidth: lineWidth))
    }

    /// A visible focus ring for custom controls (keyboard navigation).
    func focusRing(_ isFocused: Bool, cornerRadius: CGFloat) -> some View {
        overlay(
            RoundedRectangle(cornerRadius: cornerRadius + 4, style: .continuous)
                .strokeBorder(Palette.accent, lineWidth: 2)
                .padding(-5)
                .opacity(isFocused ? 1 : 0)
        )
    }
}

// MARK: - Highlighter mark

/// A word with a yellow band behind its lower 40%. The part of the text inside the band is
/// drawn in `onHighlight`, so it stays readable in dark mode (cream on yellow would not be).
public struct HighlightedText: View {
    let text: String
    let style: TypeStyle
    let band: CGFloat

    public init(_ text: String, style: TypeStyle, band: CGFloat = 0.4) {
        self.text = text
        self.style = style
        self.band = band
    }

    public var body: some View {
        let label = Text(text).textStyle(style)
        label
            .foregroundStyle(Palette.ink)
            .background(alignment: .bottom) { bandShape.fill(Palette.highlight) }
            .overlay {
                label
                    .foregroundStyle(Palette.onHighlight)
                    .mask(alignment: .bottom) { bandShape.fill(.black) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
    }

    private var bandShape: some Shape { BandShape(fraction: band) }
}

/// The lower `fraction` of the rect, nudged up slightly so the band sits on the baseline
/// rather than under the descenders. Slightly wider than the text, like a real marker.
struct BandShape: Shape {
    let fraction: CGFloat
    func path(in rect: CGRect) -> Path {
        let height = rect.height * fraction
        let bottomInset = rect.height * 0.08
        let r = CGRect(x: rect.minX - 3, y: rect.maxY - bottomInset - height, width: rect.width + 6, height: height)
        return Path(roundedRect: r, cornerRadius: 3, style: .continuous)
    }
}

// MARK: - Window background

public extension View {
    /// The cream (or near-black) window background, filling the whole window.
    func windowBackground() -> some View {
        background(Palette.background.ignoresSafeArea())
    }
}
