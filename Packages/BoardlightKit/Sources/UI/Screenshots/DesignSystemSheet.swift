import DesignSystem
import Library
import SwiftUI

/// One page with every token and component, for review and for the screenshot set.
public struct DesignSystemSheet: View {
    @State private var script: CaptionScript = .hinglish
    @State private var toggle = true

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            HStack {
                Wordmark(size: 26)
                Spacer()
                HighlightedText("Teach once. Light it up.", style: .h2)
            }

            block("Colour") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.sm), count: 6), spacing: Space.sm) {
                    ForEach([ColorToken.background, .surface, .ink, .muted, .line, .accent, .highlight, .success, .danger, .onAccent], id: \.self) { token in
                        VStack(alignment: .leading, spacing: 4) {
                            RoundedRectangle(cornerRadius: Radius.inner).fill(token.color)
                                .frame(height: 52)
                                .overlay(RoundedRectangle(cornerRadius: Radius.inner).strokeBorder(Palette.ink, lineWidth: 1.5))
                            Text(token.rawValue).textStyle(.smallSemibold).foregroundStyle(Palette.ink)
                        }
                    }
                }
            }

            block("Type") {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Display 56 · Bricolage").textStyle(.display).foregroundStyle(Palette.ink)
                    Text("H1 36 · Record a class").textStyle(.h1).foregroundStyle(Palette.ink)
                    Text("H2 26 · Get notes and reels").textStyle(.h2).foregroundStyle(Palette.ink)
                    Text("H3 20 · Finding the board moments").textStyle(.h3).foregroundStyle(Palette.ink)
                    Text("Body 15 · Inter. Kal class mein hum recursion padhenge.").textStyle(.body).foregroundStyle(Palette.ink)
                    Text("Small 13 · Secondary text in muted").textStyle(.small).foregroundStyle(Palette.muted)
                    Text("Caption 12 · Labels and chips").textStyle(.caption).foregroundStyle(Palette.muted)
                    Text("कल क्लास में हम recursion पढ़ेंगे · Noto Sans Devanagari").textStyle(.devanagari).foregroundStyle(Palette.ink)
                }
            }

            block("Buttons and controls") {
                VStack(alignment: .leading, spacing: Space.md) {
                    HStack(spacing: Space.md) {
                        PrimaryButton("Export all", systemImage: "square.and.arrow.up") {}
                        SecondaryButton("Copy as text", systemImage: "doc.on.doc") {}
                        SecondaryButton("Discard", tone: .danger) {}
                        IconButton("pause.fill", label: "Pause") {}
                        Button("Remove watermark") {}.buttonStyle(.inlineLink)
                        Spacer()
                        RecordButton(diameter: 56) {}
                        RecordButton(isRecording: true, diameter: 56) {}
                    }
                    HStack(spacing: Space.md) {
                        ScriptToggle(selection: $script)
                        Toggle("Cut fillers", isOn: $toggle).toggleStyle(.ink).textStyle(.bodyMedium).foregroundStyle(Palette.ink).frame(width: 170)
                        TextField("Lecture title", text: .constant("")).textFieldStyle(.ink).frame(width: 220)
                        KeyboardShortcutHint(["⌥", "⌘", "R"])
                    }
                    HStack(spacing: Space.xs) {
                        StatusChip(.processing(percent: 42))
                        StatusChip(.notesReady)
                        StatusChip(.reels(count: 4))
                        StatusChip(.failed)
                        StatusChip(.basicNotes)
                        Chip("Most popular", systemImage: "star.fill", tone: .highlight)
                        Chip("2x", tone: .inverted)
                        LevelMeter(level: 0.6, bars: 12)
                    }
                }
            }

            block("Cards") {
                HStack(alignment: .top, spacing: Space.lg) {
                    LectureCard(title: "Recursion: notes for tomorrow", subtitle: "Today, 10:30", duration: "45:12", statuses: [.notesReady, .reels(count: 4)]) {
                        BoardThumbnail(.recursionTree)
                    }
                    .frame(width: 260)
                    LectureCard(title: "Class 11 Physics: Newton's laws", subtitle: "Today, 08:05", duration: "52:40", statuses: [.processing(percent: 42)], progress: 0.42) {
                        BoardThumbnail(.forceDiagram)
                    }
                    .frame(width: 260)
                    ReelCard(duration: "0:38", captionWords: ["Base", "case", "ke", "bina", "recursion", "rukega", "nahi"], currentWord: 4, titleCard: "Why base case?", watermark: true) {
                        BoardThumbnail(.recursionTree).scaleEffect(1.8)
                    }
                    .frame(width: 160)
                    VStack(alignment: .leading, spacing: Space.md) {
                        ProgressSteps(steps: [
                            .init(id: 0, title: "Listening to your class", state: .done),
                            .init(id: 1, title: "Finding the board moments", state: .active),
                            .init(id: 2, title: "Writing your notes", state: .pending),
                        ])
                    }
                    .frame(width: 260)
                }
                .padding(.bottom, Space.xs)
            }

            block("Feedback") {
                VStack(alignment: .leading, spacing: Space.sm) {
                    HStack(spacing: Space.md) {
                        Toast("Notes exported", kind: .success)
                        Toast("Couldn't reach the server", kind: .error)
                    }
                    PermissionRow(title: "Input Monitoring", reason: "So Boardlight can follow your pen and zoom where you write.", systemImage: "pencil.tip", status: .notGranted) {}
                    Banner("Out of AI credits", message: "Notes use basic mode until your credits reset.", kind: .warning) {
                        SecondaryButton("Buy 25 credits", size: .small) {}
                    }
                }
            }
        }
        .padding(Space.xl)
    }

    private func block<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            SectionHeader(title, style: .h3)
            content()
        }
    }
}

#Preview("Design system") {
    ThemePreview(padding: 0) { DesignSystemSheet() }
        .frame(width: 2200, height: 1500)
}
