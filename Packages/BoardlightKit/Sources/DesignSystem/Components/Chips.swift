import SwiftUI

/// A small pill label. Use `StatusChip` for lecture states.
public struct Chip: View {
    public enum Tone: Sendable {
        /// Surface fill, ink border.
        case neutral
        /// Yellow fill ("Most popular", the current filter).
        case highlight
        /// Orange fill.
        case accent
        /// Ink fill, cream text (timestamps on images, "2x").
        case inverted
    }

    let text: String
    let systemImage: String?
    let tone: Tone
    let dot: Color?
    let iconTint: Color?
    let borderTint: Color?

    public init(_ text: String, systemImage: String? = nil, tone: Tone = .neutral, dot: Color? = nil, iconTint: Color? = nil, borderTint: Color? = nil) {
        self.text = text
        self.systemImage = systemImage
        self.tone = tone
        self.dot = dot
        self.iconTint = iconTint
        self.borderTint = borderTint
    }

    public var body: some View {
        HStack(spacing: 5) {
            if let dot {
                Circle().fill(dot).frame(width: 7, height: 7)
            }
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(iconTint ?? foreground)
            }
            Text(text).textStyle(.captionSemibold).lineLimit(1)
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, Space.xs + 2)
        .frame(height: 24)
        .background(Capsule().fill(fill))
        .overlay(Capsule().strokeBorder(borderTint ?? border, lineWidth: tone == .inverted ? 0 : 1.5))
        .fixedSize()
    }

    private var fill: Color {
        switch tone {
        case .neutral: Palette.surface
        case .highlight: Palette.highlight
        case .accent: Palette.accent
        case .inverted: Palette.ink
        }
    }

    private var foreground: Color {
        switch tone {
        case .neutral: Palette.ink
        case .highlight: Palette.onHighlight
        case .accent: Palette.onAccent
        case .inverted: Palette.background
        }
    }

    private var border: Color {
        switch tone {
        case .neutral: Palette.ink
        case .highlight, .accent: Palette.onHighlight
        case .inverted: .clear
        }
    }
}

/// Lecture status chips: Processing, Notes ready, 4 reels, Failed, and a few more.
public struct StatusChip: View {
    public enum Status: Hashable, Sendable {
        case processing(percent: Int?)
        case notesReady
        case reels(count: Int)
        case videoReady
        case recorded
        case transcript
        case failed
        case basicNotes
        case queued
    }

    let status: Status
    public init(_ status: Status) { self.status = status }

    public var body: some View {
        switch status {
        case .processing(let percent):
            Chip(percent.map { "Processing \($0)%" } ?? "Processing", dot: Palette.accent)
        case .notesReady:
            Chip("Notes ready", systemImage: "checkmark.circle.fill", iconTint: Palette.success)
        case .reels(let count):
            Chip(count == 1 ? "1 reel" : "\(count) reels", systemImage: "rectangle.portrait.on.rectangle.portrait")
        case .videoReady:
            Chip("Video ready", systemImage: "play.rectangle.fill", iconTint: Palette.success)
        case .recorded:
            Chip("Recorded", systemImage: "record.circle", iconTint: Palette.success)
        case .transcript:
            Chip("Transcript", systemImage: "captions.bubble")
        case .failed:
            Chip("Failed", systemImage: "exclamationmark.triangle.fill", iconTint: Palette.danger, borderTint: Palette.danger)
        case .basicNotes:
            Chip("Basic notes", systemImage: "doc.text")
        case .queued:
            Chip("Queued", systemImage: "clock")
        }
    }
}

#Preview("Chips") {
    ThemePreview {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack {
                StatusChip(.processing(percent: 42))
                StatusChip(.notesReady)
                StatusChip(.reels(count: 4))
                StatusChip(.failed)
            }
            HStack {
                Chip("Most popular", tone: .highlight)
                Chip("2x", tone: .inverted)
                Chip("New", tone: .accent)
                Chip("12:40", systemImage: "play.fill")
            }
        }
    }
}
