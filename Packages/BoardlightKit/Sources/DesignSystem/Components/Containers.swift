import SwiftUI

// MARK: - Card

/// Surface card with a 2 pt ink border and 18 pt corners. `elevated` adds the hard shadow.
public struct Card<Content: View>: View {
    let padding: CGFloat
    let elevated: Bool
    let interactive: Bool
    let cornerRadius: CGFloat
    let content: Content

    public init(padding: CGFloat = Space.md, elevated: Bool = false, interactive: Bool = false, cornerRadius: CGFloat = Radius.card, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.elevated = elevated
        self.interactive = interactive
        self.cornerRadius = cornerRadius
        self.content = content()
    }

    public var body: some View {
        let card = content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .inkBordered(fill: Palette.surface, cornerRadius: cornerRadius)
        if elevated {
            card.hardShadow(cornerRadius: cornerRadius, interactive: interactive)
        } else {
            card
        }
    }
}

// MARK: - Section header

public struct SectionHeader<Trailing: View>: View {
    let title: String
    let subtitle: String?
    let style: TypeStyle
    let trailing: Trailing

    public init(_ title: String, subtitle: String? = nil, style: TypeStyle = .h3, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.subtitle = subtitle
        self.style = style
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.md) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title).textStyle(style).foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle).textStyle(.small).foregroundStyle(Palette.muted)
                }
            }
            Spacer(minLength: Space.md)
            trailing
        }
    }
}

// MARK: - Empty state

public struct EmptyState<Accessory: View>: View {
    let headline: String
    let highlighted: String?
    let message: String
    let accessory: Accessory

    /// `highlighted` is the part of the headline that gets the highlighter mark.
    public init(headline: String, highlighted: String? = nil, message: String, @ViewBuilder accessory: () -> Accessory = { EmptyView() }) {
        self.headline = headline
        self.highlighted = highlighted
        self.message = message
        self.accessory = accessory()
    }

    public var body: some View {
        VStack(spacing: Space.md) {
            HeadlineWithMark(headline, highlighted: highlighted, style: .display)
                .multilineTextAlignment(.center)
            Text(message)
                .textStyle(.body)
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            accessory.padding(.top, Space.sm)
        }
        .padding(Space.xl)
    }
}

/// A headline where one phrase carries the highlighter mark. The marked phrase is kept on one line.
public struct HeadlineWithMark: View {
    let text: String
    let highlighted: String?
    let style: TypeStyle

    public init(_ text: String, highlighted: String?, style: TypeStyle) {
        self.text = text
        self.highlighted = highlighted
        self.style = style
    }

    public var body: some View {
        if let highlighted, let range = text.range(of: highlighted) {
            let before = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            let after = String(text[range.upperBound...])
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    if !before.isEmpty { Text(before + " ").textStyle(style).foregroundStyle(Palette.ink) }
                    HighlightedText(highlighted, style: style)
                    if !after.isEmpty { Text(after).textStyle(style).foregroundStyle(Palette.ink) }
                }
                VStack(spacing: Space.xxs) {
                    if !before.isEmpty { Text(before).textStyle(style).foregroundStyle(Palette.ink) }
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        HighlightedText(highlighted, style: style)
                        if !after.isEmpty { Text(after).textStyle(style).foregroundStyle(Palette.ink) }
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
            .accessibilityAddTraits(.isHeader)
        } else {
            Text(text).textStyle(style).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
        }
    }
}

// MARK: - Toast

public struct Toast: View {
    public enum Kind: Sendable { case info, success, error }
    let message: String
    let kind: Kind
    let actionTitle: String?
    let action: (() -> Void)?

    public init(_ message: String, kind: Kind = .info, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.message = message
        self.kind = kind
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
            Text(message).textStyle(.smallMedium).foregroundStyle(Palette.ink)
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.inlineLink)
            }
        }
        .padding(.horizontal, Space.md)
        .frame(height: 44)
        .inkBordered(fill: Palette.surface, cornerRadius: Radius.pill)
        .hardShadow(cornerRadius: Radius.pill)
        .accessibilityElement(children: .combine)
    }

    private var icon: String {
        switch kind {
        case .info: "info.circle.fill"
        case .success: "checkmark.circle.fill"
        case .error: "exclamationmark.triangle.fill"
        }
    }

    private var tint: Color {
        switch kind {
        case .info: Palette.ink
        case .success: Palette.success
        case .error: Palette.danger
        }
    }
}

// MARK: - Banner

/// A full-width notice inside a screen (out of credits, offline, disk almost full).
public struct Banner<Actions: View>: View {
    public enum Kind: Sendable { case info, warning, error }
    let title: String
    let message: String
    let kind: Kind
    let systemImage: String?
    let actions: Actions

    public init(_ title: String, message: String, kind: Kind = .info, systemImage: String? = nil, @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.message = message
        self.kind = kind
        self.systemImage = systemImage
        self.actions = actions()
    }

    public var body: some View {
        HStack(alignment: .center, spacing: Space.md) {
            Image(systemName: systemImage ?? defaultIcon)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(kind == .warning ? Palette.onHighlight : (kind == .error ? Palette.danger : Palette.ink))
                .frame(width: 36, height: 36)
                .background(Circle().fill(kind == .warning ? Palette.highlight : Palette.background))
                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Stroke.hairline))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textStyle(.bodySemibold).foregroundStyle(Palette.ink)
                Text(message).textStyle(.small).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Space.sm)
            HStack(spacing: Space.xs) { actions }
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
        .inkBordered(fill: Palette.surface, cornerRadius: Radius.card, stroke: kind == .error ? Palette.danger : Palette.ink)
        .accessibilityElement(children: .contain)
    }

    private var defaultIcon: String {
        switch kind {
        case .info: "info"
        case .warning: "exclamationmark"
        case .error: "xmark"
        }
    }
}

public extension Banner where Actions == EmptyView {
    init(_ title: String, message: String, kind: Kind = .info, systemImage: String? = nil) {
        self.init(title, message: message, kind: kind, systemImage: systemImage) { EmptyView() }
    }
}

// MARK: - Keyboard shortcut hint

/// Shows a shortcut as keycaps, e.g. ⌥ ⌘ R.
public struct KeyboardShortcutHint: View {
    let keys: [String]
    let label: String?

    public init(_ keys: [String], label: String? = nil) {
        self.keys = keys
        self.label = label
    }

    public var body: some View {
        HStack(spacing: Space.xs) {
            if let label {
                Text(label).textStyle(.small).foregroundStyle(Palette.muted)
            }
            HStack(spacing: 3) {
                ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                    Text(key)
                        .textStyle(.smallSemibold)
                        .foregroundStyle(Palette.ink)
                        .frame(minWidth: 24, minHeight: 24)
                        .padding(.horizontal, 3)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.surface))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.ink, lineWidth: 1.5))
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.ink).offset(y: 2))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label.map { $0 + " " } ?? "")shortcut \(keys.map(Self.spoken).joined(separator: " "))")
    }

    static func spoken(_ key: String) -> String {
        switch key {
        case "⌘": "Command"
        case "⌥": "Option"
        case "⇧": "Shift"
        case "⌃": "Control"
        default: key
        }
    }
}

#Preview("Containers") {
    ThemePreview {
        VStack(alignment: .leading, spacing: Space.md) {
            SectionHeader("Your lectures", subtitle: "6 classes, 4 ready") { Chip("Newest") }
            Card(elevated: true) { Text("Card content").textStyle(.body).foregroundStyle(Palette.ink) }
            Toast("Notes exported to Movies/Boardlight", kind: .success)
            Banner("Out of AI credits", message: "Notes will use basic mode until your credits reset on 1 January.", kind: .warning) {
                SecondaryButton("Buy 25 credits", size: .small) {}
            }
            KeyboardShortcutHint(["⌥", "⌘", "R"], label: "Press")
        }
        .frame(width: 520)
    }
}

#Preview("EmptyState") {
    ThemePreview {
        EmptyState(headline: "Record your first class.", highlighted: "first class.", message: "Press record, teach as usual, and Boardlight turns it into notes and reels.")
    }
}
