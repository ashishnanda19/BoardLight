import DesignSystem
import Library
import SwiftUI

struct FullVideoTab: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: MockLectureStore
    let lecture: Lecture

    @State private var position: TimeInterval = 1012
    @State private var cutFillers = true
    @State private var smartEdit = true
    @State private var isPlaying = false

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Space.md) {
                player
                smartEditSummary
                Spacer(minLength: 0)
            }
            .padding(Space.lg)
            .frame(maxWidth: .infinity)
            Rectangle().fill(Palette.line).frame(width: 1)
            transcriptPanel.frame(width: 400)
        }
    }

    // MARK: Player (mock)

    private var player: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                GeometryReader { geo in
                    BoardThumbnail(lecture.topic.sketch, showsPen: true)
                        .scaleEffect(smartEdit ? 1.7 : 1, anchor: UnitPoint(x: 0.55, y: 0.75))
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }
                HStack(spacing: Space.xs) {
                    if smartEdit {
                        Chip("Zoom 1.7x", systemImage: "plus.magnifyingglass", tone: .inverted)
                        Chip("2x", tone: .highlight)
                    }
                }
                .padding(Space.sm)
                if model.burnInCaptions {
                    VStack {
                        Spacer()
                        CaptionLine(words: captionLine, current: 2, fontSize: 22)
                            .padding(.horizontal, Space.xxl)
                            .padding(.bottom, Space.lg)
                    }
                }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipped()
            Rectangle().fill(Palette.ink).frame(height: Stroke.border)
            controls
        }
        .background(Palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.ink, lineWidth: Stroke.border))
        .hardShadow(cornerRadius: Radius.card)
    }

    private var captionLine: [String] {
        let words = lecture.transcript(lecture.script).flatMap(\.tokens).compactMap { token -> String? in
            if case .word(_, let text, let start, _, let filler) = token, start >= 960, !(filler && cutFillers) { return text }
            return nil
        }
        return Array(words.prefix(6))
    }

    private var controls: some View {
        let total = cutFillers ? lecture.duration - lecture.fillerSavings : lecture.duration
        return HStack(spacing: Space.sm) {
            IconButton(isPlaying ? "pause.fill" : "play.fill", label: isPlaying ? "Pause" : "Play", size: 34) { isPlaying.toggle() }
            Text(Format.duration(position)).textStyle(.smallSemibold).monospacedDigit().foregroundStyle(Palette.ink)
            Scrubber(position: $position, duration: lecture.duration, chapters: lecture.sections.map(\.start))
            Text(Format.duration(total)).textStyle(.small).monospacedDigit().foregroundStyle(Palette.muted)
            SegmentedPills(selection: $smartEdit, options: [.init(false, title: "Original"), .init(true, title: "Smart edit")], compact: true)
                .accessibilityLabel("Before and after")
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
    }

    private var smartEditSummary: some View {
        HStack(alignment: .top, spacing: Space.sm) {
            EditFeature(systemImage: "plus.magnifyingglass", title: "Zoom where you write", detail: "38 zooms, from your pen")
            EditFeature(systemImage: "cursorarrow.motionlines", title: "Clean cursor", detail: "Smoothed, hidden when still")
            EditFeature(systemImage: "forward", title: "Silent writing sped up", detail: "11 stretches at \(model.speedUpFactor == 2 ? "2x" : "1.5x")")
        }
        .opacity(smartEdit ? 1 : 0.45)
    }

    // MARK: Transcript

    private var transcriptPanel: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Transcript").textStyle(.h3).foregroundStyle(Palette.ink)
                Spacer()
                HStack(spacing: Space.sm) {
                    LegendDot(label: "Filler", underline: true)
                    Chip("pause", tone: .neutral)
                }
            }
            .padding(.horizontal, Space.lg)
            .padding(.top, Space.lg)
            .padding(.bottom, Space.sm)
            ScrollView {
                VStack(alignment: .leading, spacing: Space.lg) {
                    ForEach(lecture.transcript(lecture.script)) { paragraph in
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Button {
                                position = paragraph.start
                            } label: {
                                Text(Format.duration(paragraph.start)).textStyle(.captionSemibold).foregroundStyle(Palette.muted)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Jump to \(Format.duration(paragraph.start))")
                            FlowLayout(spacing: 4, lineSpacing: 6, alignment: .leading) {
                                ForEach(paragraph.tokens) { token in
                                    TranscriptTokenView(token: token, script: lecture.script, isCurrent: isCurrent(token), dimmed: cutFillers) {
                                        position = token.start
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, Space.lg)
                .padding(.bottom, Space.lg)
            }
            Rectangle().fill(Palette.line).frame(height: 1)
            VStack(alignment: .leading, spacing: Space.sm) {
                Toggle(isOn: $cutFillers) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Cut fillers and long pauses").textStyle(.bodySemibold).foregroundStyle(Palette.ink)
                        Text("Saves \(Format.savings(lecture.fillerSavings)). The original is always kept.")
                            .textStyle(.small).foregroundStyle(Palette.muted)
                    }
                }
                .toggleStyle(.ink)
                HStack(spacing: Space.xs) {
                    SecondaryButton("Export .srt", systemImage: "captions.bubble", size: .small) { model.show("Saved captions.srt (\(lecture.script.spokenName))") }
                    Spacer(minLength: 0)
                    PrimaryButton("Export video", systemImage: "square.and.arrow.up", size: .small) {
                        model.show(cutFillers ? "Exporting the filler-cut version…" : "Exporting the full video…", kind: .info)
                    }
                }
            }
            .padding(Space.lg)
        }
    }

    private func isCurrent(_ token: TranscriptToken) -> Bool {
        if case .word(_, _, let start, let end, _) = token { return position >= start && position < end }
        return false
    }
}

struct TranscriptTokenView: View {
    let token: TranscriptToken
    let script: CaptionScript
    let isCurrent: Bool
    let dimmed: Bool
    let seek: () -> Void

    var body: some View {
        switch token {
        case .word(_, let text, let start, _, let isFiller):
            Button(action: seek) {
                Text(text)
                    .textStyle(script == .hindi && text.unicodeScalars.contains { (0x0900...0x097F).contains($0.value) } ? .devanagari : .body)
                    .foregroundStyle(isFiller ? Palette.muted : (isCurrent ? Palette.onHighlight : Palette.ink))
                    .underline(isFiller, pattern: .dash, color: Palette.muted)
                    .padding(.horizontal, isCurrent ? 3 : 0)
                    .background(RoundedRectangle(cornerRadius: 4).fill(isCurrent ? Palette.highlight : .clear))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isFiller ? "\(text), filler word" : text)
            .accessibilityHint("Seek to \(Format.duration(start))")
        case .pause(_, _, let duration):
            Button(action: seek) {
                Text("pause \(String(format: "%.1f", duration))s")
                    .textStyle(.captionSemibold)
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 6)
                    .frame(height: 20)
                    .background(Capsule().fill(Palette.background))
                    .overlay(Capsule().strokeBorder(Palette.line, lineWidth: 1.5))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Pause, \(String(format: "%.1f", duration)) seconds")
        }
    }
}

struct LegendDot: View {
    let label: String
    let underline: Bool
    var body: some View {
        Text(label).textStyle(.caption).foregroundStyle(Palette.muted).underline(underline, pattern: .dash, color: Palette.muted)
    }
}

struct EditFeature: View {
    let systemImage: String
    let title: String
    let detail: String
    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Palette.ink)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Palette.highlight))
                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: 1.5))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).textStyle(.smallSemibold).foregroundStyle(Palette.ink)
                Text(detail).textStyle(.caption).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(Space.sm)
        .frame(maxWidth: .infinity, minHeight: 64)
        .inkBordered(fill: Palette.surface, cornerRadius: Radius.card)
    }
}

/// Scrubber with chapter ticks at each notes section.
struct Scrubber: View {
    @Binding var position: TimeInterval
    let duration: TimeInterval
    let chapters: [TimeInterval]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.line).frame(height: 6)
                Capsule().fill(Palette.accent).frame(width: max(6, w * position / duration), height: 6)
                ForEach(chapters, id: \.self) { c in
                    Rectangle().fill(Palette.ink).frame(width: 2, height: 12).offset(x: w * c / duration - 1)
                }
                Circle().fill(Palette.surface)
                    .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Stroke.border))
                    .frame(width: 16, height: 16)
                    .offset(x: w * position / duration - 8)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                position = min(max(0, value.location.x / w * duration), duration)
            })
        }
        .frame(height: 20)
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue(Format.duration(position))
        .accessibilityAdjustableAction { direction in
            position = direction == .increment ? min(duration, position + 10) : max(0, position - 10)
        }
    }
}
