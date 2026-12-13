import SwiftUI

/// Shows its content on the window background, light mode only (Boardlight has one appearance).
/// Used by every component and screen preview.
public struct ThemePreview<Content: View>: View {
    let padding: CGFloat
    let content: () -> Content

    public init(padding: CGFloat = Space.lg, @ViewBuilder content: @escaping () -> Content) {
        self.padding = padding
        self.content = content
        FontRegistry.registerAll()
    }

    public var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.background)
            .environment(\.colorScheme, .light)
    }
}
