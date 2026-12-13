import DesignSystem
import Library
import SwiftUI

/// The menu bar extra: record button, source, microphone, lecture title, links. 320 wide.
public struct MenuBarPanel: View {
    @EnvironmentObject var model: AppModel
    let openLibrary: () -> Void
    let openSettings: () -> Void
    @State private var showSources = false

    public init(openLibrary: @escaping () -> Void, openSettings: @escaping () -> Void) {
        self.openLibrary = openLibrary
        self.openSettings = openSettings
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                Wordmark(size: 15)
                Spacer()
                statusChip
            }

            if model.simulated.contains(.permissionMissing) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Screen Recording is off").textStyle(.bodySemibold).foregroundStyle(Palette.ink)
                    Text("Turn on Boardlight in System Settings to record your board.").textStyle(.small).foregroundStyle(Palette.muted)
                    SecondaryButton("Open Settings", size: .small) { openPrivacy("Privacy_ScreenCapture") }
                }
                .padding(Space.sm)
                .frame(maxWidth: .infinity, alignment: .leading)
                .inkBordered(fill: Palette.surface, cornerRadius: Radius.inner, stroke: Palette.danger)
            }

            VStack(spacing: Space.xs) {
                RecordButton(isRecording: model.isRecordingActive, diameter: 72) { model.toggleRecording() }
                if model.isRecordingActive {
                    Text(Format.duration(model.elapsed))
                        .font(.bl(.bricolageExtraBold, size: 28)).monospacedDigit()
                        .foregroundStyle(Palette.ink)
                    HStack(spacing: Space.xs) {
                        SecondaryButton(model.phase == .paused ? "Resume" : "Pause", systemImage: model.phase == .paused ? "play.fill" : "pause.fill", size: .small) { model.togglePause() }
                    }
                } else {
                    Text("Start recording").textStyle(.bodySemibold).foregroundStyle(Palette.ink)
                    KeyboardShortcutHint(["⌥", "⌘", "R"])
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.xs)

            if model.simulated.contains(.diskAlmostFull) {
                HStack(spacing: Space.xs) {
                    Image(systemName: "internaldrive").foregroundStyle(Palette.ink)
                    Text("3.2 GB free: about 45 min of recording").textStyle(.small).foregroundStyle(Palette.ink)
                }
                .padding(Space.xs)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: Radius.inner).fill(Palette.highlight.opacity(0.35)))
            }

            VStack(alignment: .leading, spacing: Space.sm) {
                FieldLabel("Record")
                sourcePicker
                FieldLabel("Microphone")
                HStack(spacing: Space.sm) {
                    PillMenu(microphones[model.selectedMic], systemImage: "mic", fill: true) {
                        ForEach(microphones.indices, id: \.self) { i in Button(microphones[i]) { model.selectedMic = i } }
                    }
                    LevelMeter(level: model.micLevel, bars: 10).fixedSize()
                }
                FieldLabel("Lecture title (optional)")
                TextField("e.g. Recursion: notes for tomorrow", text: $model.lectureTitle)
                    .textFieldStyle(.ink)
            }
            .disabled(model.isRecordingActive)

            Rectangle().fill(Palette.line).frame(height: 1)
            HStack {
                Button(action: openLibrary) { Label("Open library", systemImage: "books.vertical") }
                Spacer()
                Button(action: openSettings) { Label("Settings", systemImage: "gearshape") }
            }
            .labelStyle(TightLabelStyle())
            .buttonStyle(.inlineLink)
        }
        .padding(Space.md)
        .frame(width: Size.menuBarPanelWidth)
        .background(Palette.background)
    }

    private var statusChip: some View {
        switch model.phase {
        case .idle: Chip("Ready", dot: Palette.success)
        case .countdown(let n): Chip("Starting in \(n)", dot: Palette.accent)
        case .recording: Chip("Recording", dot: Palette.danger)
        case .paused: Chip("Paused", dot: Palette.muted)
        }
    }

    private var sourcePicker: some View {
        let current = CaptureSource.all[model.selectedDisplay]
        return VStack(spacing: Space.xs) {
            Button { withAnimation(Motion.spring) { showSources.toggle() } } label: {
                SourceRow(source: current, selected: false, trailing: showSources ? "chevron.up" : "chevron.down")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Recording source: \(current.name)")
            if showSources {
                VStack(spacing: 2) {
                    ForEach(CaptureSource.all) { source in
                        Button {
                            model.selectedDisplay = source.id
                            withAnimation(Motion.spring) { showSources = false }
                        } label: {
                            SourceRow(source: source, selected: source.id == model.selectedDisplay, trailing: nil)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
                .inkBordered(fill: Palette.surface, cornerRadius: Radius.inner, lineWidth: 1.5)
            }
        }
    }
}

private struct FieldLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).textStyle(.captionSemibold).tracking(0.6).foregroundStyle(Palette.muted)
    }
}

private struct SourceRow: View {
    let source: CaptureSource
    let selected: Bool
    let trailing: String?

    var body: some View {
        HStack(spacing: Space.sm) {
            LectureThumbnail(topic: source.topic)
                .frame(width: 56, height: 35)
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Palette.ink, lineWidth: 1.5))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Image(systemName: source.isWindow ? "macwindow" : "display").font(.system(size: 10, weight: .semibold))
                    Text(source.name).textStyle(.smallSemibold).lineLimit(1)
                }
                .foregroundStyle(Palette.ink)
                Text(source.detail).textStyle(.caption).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 0)
            if let trailing {
                Image(systemName: trailing).font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.ink)
            } else if selected {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.accent)
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: Radius.inner - 2).fill(selected ? Palette.highlight.opacity(0.35) : (trailing != nil ? Palette.surface : .clear)))
        .overlay {
            if trailing != nil {
                RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).strokeBorder(Palette.ink, lineWidth: Stroke.border)
            }
        }
        .contentShape(Rectangle())
    }
}

#Preview("Menu bar") {
    ThemePreview(padding: Space.md) {
        MenuBarPanel(openLibrary: {}, openSettings: {}).environmentObject(AppModel(onboardingComplete: true))
    }
    .frame(width: 720, height: 620)
}
