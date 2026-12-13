import SwiftUI

// MARK: - Primary

/// Orange pill with an ink border and the hard shadow. One per screen, for the main action.
public struct PrimaryButtonStyle: ButtonStyle {
    var size: ControlSize
    public init(size: ControlSize = .regular) { self.size = size }

    public func makeBody(configuration: Configuration) -> some View {
        PrimaryBody(configuration: configuration, size: size)
    }

    private struct PrimaryBody: View {
        let configuration: Configuration
        let size: ControlSize
        @Environment(\.isEnabled) private var isEnabled
        @FocusState private var focused: Bool

        var body: some View {
            configuration.label
                .textStyle(size == .large ? .bodySemibold : .smallSemibold)
                .foregroundStyle(Palette.onAccent)
                .padding(.horizontal, size == .large ? Space.lg : Space.md)
                .frame(height: size == .large ? 48 : (size == .small ? 30 : 38))
                .inkBordered(fill: Palette.accent, cornerRadius: Radius.pill)
                .hardShadow(cornerRadius: Radius.pill, interactive: true, isPressed: configuration.isPressed, isEnabled: isEnabled)
                .opacity(isEnabled ? 1 : 0.5)
                .contentShape(Capsule())
        }
    }
}

/// Surface pill with an ink border, no shadow. For secondary actions.
public struct SecondaryButtonStyle: ButtonStyle {
    var size: ControlSize
    var tone: Tone
    public enum Tone { case normal, danger }

    public init(size: ControlSize = .regular, tone: Tone = .normal) {
        self.size = size
        self.tone = tone
    }

    public func makeBody(configuration: Configuration) -> some View {
        SecondaryBody(configuration: configuration, size: size, tone: tone)
    }

    private struct SecondaryBody: View {
        let configuration: Configuration
        let size: ControlSize
        let tone: Tone
        @Environment(\.isEnabled) private var isEnabled
        @State private var hovering = false

        var body: some View {
            configuration.label
                .textStyle(size == .large ? .bodySemibold : .smallSemibold)
                .foregroundStyle(tone == .danger ? Palette.danger : Palette.ink)
                .padding(.horizontal, size == .large ? Space.lg : Space.md)
                .frame(height: size == .large ? 48 : (size == .small ? 30 : 38))
                .inkBordered(
                    fill: configuration.isPressed ? Palette.line : (hovering ? Palette.background : Palette.surface),
                    cornerRadius: Radius.pill,
                    stroke: tone == .danger ? Palette.danger : Palette.ink
                )
                .opacity(isEnabled ? 1 : 0.5)
                .contentShape(Capsule())
                .onHover { hovering = $0 }
        }
    }
}

/// A text-only link-style button ("Remove watermark", "Open Settings").
public struct LinkButtonStyle: ButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .textStyle(.smallSemibold)
            .foregroundStyle(Palette.ink)
            .underline(true, color: Palette.accent)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

public extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
    static func primary(_ size: ControlSize) -> PrimaryButtonStyle { PrimaryButtonStyle(size: size) }
}

public extension ButtonStyle where Self == SecondaryButtonStyle {
    static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }
    static func secondary(_ size: ControlSize, tone: SecondaryButtonStyle.Tone = .normal) -> SecondaryButtonStyle {
        SecondaryButtonStyle(size: size, tone: tone)
    }
}

public extension ButtonStyle where Self == LinkButtonStyle {
    static var inlineLink: LinkButtonStyle { LinkButtonStyle() }
}

/// Convenience wrappers matching the component names in the spec.
public struct PrimaryButton: View {
    let title: String
    let systemImage: String?
    let size: ControlSize
    let action: () -> Void

    public init(_ title: String, systemImage: String? = nil, size: ControlSize = .regular, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.size = size
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            if let systemImage {
                Label(title, systemImage: systemImage).labelStyle(TightLabelStyle())
            } else {
                Text(title)
            }
        }
        .buttonStyle(PrimaryButtonStyle(size: size))
    }
}

public struct SecondaryButton: View {
    let title: String
    let systemImage: String?
    let size: ControlSize
    let tone: SecondaryButtonStyle.Tone
    let action: () -> Void

    public init(_ title: String, systemImage: String? = nil, size: ControlSize = .regular, tone: SecondaryButtonStyle.Tone = .normal, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.size = size
        self.tone = tone
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            if let systemImage {
                Label(title, systemImage: systemImage).labelStyle(TightLabelStyle())
            } else {
                Text(title)
            }
        }
        .buttonStyle(SecondaryButtonStyle(size: size, tone: tone))
    }
}

/// Icon and title with 6 pt between them, icon in medium weight.
public struct TightLabelStyle: LabelStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.fontWeight(.medium).imageScale(.small)
            configuration.title
        }
    }
}

// MARK: - Icon button

/// A round 32 pt button with a single SF Symbol. Always has an accessibility label.
public struct IconButton: View {
    let systemImage: String
    let label: String
    let bordered: Bool
    let size: CGFloat
    let action: () -> Void

    public init(_ systemImage: String, label: String, bordered: Bool = true, size: CGFloat = Size.iconButton, action: @escaping () -> Void) {
        self.systemImage = systemImage
        self.label = label
        self.bordered = bordered
        self.size = size
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.42, weight: .medium))
                .frame(width: size, height: size)
        }
        .buttonStyle(IconButtonStyle(bordered: bordered))
        .help(label)
        .accessibilityLabel(label)
    }
}

struct IconButtonStyle: ButtonStyle {
    let bordered: Bool
    func makeBody(configuration: Configuration) -> some View {
        IconBody(configuration: configuration, bordered: bordered)
    }

    private struct IconBody: View {
        let configuration: Configuration
        let bordered: Bool
        @State private var hovering = false
        var body: some View {
            configuration.label
                .foregroundStyle(Palette.ink)
                .background(Circle().fill(configuration.isPressed ? Palette.line : (hovering ? Palette.background : Palette.surface)))
                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: bordered ? Stroke.border : 0))
                .contentShape(Circle())
                .onHover { hovering = $0 }
        }
    }
}

// MARK: - Previews

#Preview("Buttons") {
    ThemePreview {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(spacing: Space.md) {
                PrimaryButton("Export all", systemImage: "square.and.arrow.up") {}
                PrimaryButton("Start recording", size: .large) {}
            }
            HStack(spacing: Space.md) {
                SecondaryButton("Copy as text", systemImage: "doc.on.doc") {}
                SecondaryButton("Discard", tone: .danger) {}
                SecondaryButton("Disabled") {}.disabled(true)
            }
            HStack(spacing: Space.md) {
                IconButton("pause.fill", label: "Pause") {}
                IconButton("gearshape", label: "Settings") {}
                Button("Remove watermark") {}.buttonStyle(.inlineLink)
            }
        }
    }
}
