import SwiftUI

/// Shows its content in light and dark mode side by side, on the window background.
/// Used by every component and screen preview. (Token colours are dynamic `NSColor`s, which
/// SwiftUI resolves from the environment's colour scheme.)
public struct ThemePreview<Content: View>: View {
    let padding: CGFloat
    let content: () -> Content

    public init(padding: CGFloat = Space.lg, @ViewBuilder content: @escaping () -> Content) {
        self.padding = padding
        self.content = content
        FontRegistry.registerAll()
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach([ColorScheme.light, .dark], id: \.self) { scheme in
                content()
                    .padding(padding)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Palette.background)
                    .environment(\.colorScheme, scheme)
            }
        }
    }
}
