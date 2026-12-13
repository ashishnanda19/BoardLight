import SwiftUI

/// One permission in onboarding and in the "no permission" state.
public struct PermissionRow: View {
    public enum Status: Sendable { case granted, notGranted, unknown }

    let title: String
    let reason: String
    let systemImage: String
    let status: Status
    let actionTitle: String
    let openSettings: () -> Void

    public init(title: String, reason: String, systemImage: String, status: Status, actionTitle: String = "Open Settings", openSettings: @escaping () -> Void) {
        self.title = title
        self.reason = reason
        self.systemImage = systemImage
        self.status = status
        self.actionTitle = actionTitle
        self.openSettings = openSettings
    }

    public var body: some View {
        HStack(spacing: Space.md) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Palette.ink)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Palette.background))
                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Stroke.border))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textStyle(.bodySemibold).foregroundStyle(Palette.ink)
                Text(reason).textStyle(.small).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Space.sm)
            statusView
            if status != .granted {
                SecondaryButton(actionTitle, size: .small, action: openSettings)
            }
        }
        .padding(Space.md)
        .inkBordered(fill: Palette.surface, cornerRadius: Radius.card)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(title). \(reason). \(statusText)")
    }

    @ViewBuilder private var statusView: some View {
        HStack(spacing: 4) {
            Image(systemName: statusIcon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(statusTint)
            Text(statusText).textStyle(.smallMedium).foregroundStyle(Palette.ink)
        }
        .fixedSize()
    }

    private var statusIcon: String {
        switch status {
        case .granted: "checkmark.circle.fill"
        case .notGranted: "xmark.circle.fill"
        case .unknown: "questionmark.circle.fill"
        }
    }

    private var statusTint: Color {
        switch status {
        case .granted: Palette.success
        case .notGranted: Palette.danger
        case .unknown: Palette.muted
        }
    }

    private var statusText: String {
        switch status {
        case .granted: "Allowed"
        case .notGranted: "Not allowed"
        case .unknown: "Not asked yet"
        }
    }
}

#Preview("PermissionRow") {
    ThemePreview {
        VStack(spacing: Space.sm) {
            PermissionRow(title: "Screen Recording", reason: "So Boardlight can record your board and slides.", systemImage: "rectangle.dashed.badge.record", status: .granted) {}
            PermissionRow(title: "Input Monitoring", reason: "So Boardlight can follow your pen and zoom where you write.", systemImage: "pencil.tip", status: .notGranted) {}
        }
        .frame(width: 620)
    }
}
