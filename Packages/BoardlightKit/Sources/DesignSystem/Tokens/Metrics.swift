import SwiftUI

/// The 8 pt spacing grid.
public enum Space {
    public static let xxs: CGFloat = 4
    public static let xs: CGFloat = 8
    public static let sm: CGFloat = 12
    public static let md: CGFloat = 16
    public static let lg: CGFloat = 24
    public static let xl: CGFloat = 32
    public static let xxl: CGFloat = 48
}

public enum Radius {
    /// Buttons and chips.
    public static let pill: CGFloat = 999
    public static let card: CGFloat = 18
    public static let panel: CGFloat = 24
    /// Small inner elements (thumbnails inside cards, inputs inside panels).
    public static let inner: CGFloat = 12
}

public enum Stroke {
    /// The 2 pt ink border on cards, buttons and inputs.
    public static let border: CGFloat = 2
    public static let hairline: CGFloat = 1
}

public enum HardShadow {
    /// Resting offset, right and down, no blur.
    public static let offset: CGFloat = 4
    /// How far the element moves up-left on hover (shadow grows to 6 pt).
    public static let hoverLift: CGFloat = 2
}

public enum Size {
    public static let onboardingWindow = CGSize(width: 720, height: 520)
    public static let menuBarPanelWidth: CGFloat = 320
    public static let progressBarHeight: CGFloat = 4
    public static let iconButton: CGFloat = 32
    public static let recordButtonLarge: CGFloat = 88
    public static let recordButtonSmall: CGFloat = 56
}

public enum Motion {
    /// Layout changes.
    public static let spring = Animation.spring(response: 0.3, dampingFraction: 0.8)
    /// Hover lift on hard-shadow elements.
    public static let hover = Animation.spring(response: 0.15, dampingFraction: 0.8)
    /// Used instead of movement when Reduce Motion is on.
    public static let fade = Animation.easeInOut(duration: 0.2)

    public static func layout(reduceMotion: Bool) -> Animation { reduceMotion ? fade : spring }
}
