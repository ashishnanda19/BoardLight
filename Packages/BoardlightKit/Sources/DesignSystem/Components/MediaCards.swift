import SwiftUI

// MARK: - Lecture card

/// A lecture in the library grid: thumbnail, title, date, duration and status chips.
/// Lectures that are still processing show a thin progress bar along the thumbnail's bottom edge.
public struct LectureCard<Thumbnail: View>: View {
    let title: String
    let subtitle: String
    let duration: String
    let statuses: [StatusChip.Status]
    let progress: Double?
    let thumbnail: Thumbnail

    @State private var hovering = false

    public init(title: String, subtitle: String, duration: String, statuses: [StatusChip.Status], progress: Double? = nil, @ViewBuilder thumbnail: () -> Thumbnail) {
        self.title = title
        self.subtitle = subtitle
        self.duration = duration
        self.statuses = statuses
        self.progress = progress
        self.thumbnail = thumbnail()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            thumbnail
                .aspectRatio(16 / 10, contentMode: .fill)
                .frame(maxWidth: .infinity)
                .clipped()
                .overlay(alignment: .bottomTrailing) {
                    Chip(duration, tone: .inverted).padding(Space.xs)
                }
                .overlay(alignment: .bottom) {
                    if let progress {
                        ThinProgressBar(value: progress, height: 5)
                            .padding(.horizontal, 0)
                    }
                }
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Palette.ink).frame(height: Stroke.border)
                }
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title)
                    .textStyle(.bodySemibold)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                Text(subtitle).textStyle(.small).foregroundStyle(Palette.muted).lineLimit(1)
                HStack(spacing: Space.xxs + 2) {
                    ForEach(statuses, id: \.self) { StatusChip($0) }
                }
                .padding(.top, 2)
            }
            .padding(Space.md)
        }
        .background(Palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.ink, lineWidth: Stroke.border))
        .hardShadow(cornerRadius: Radius.card, interactive: true)
        .contentShape(RoundedRectangle(cornerRadius: Radius.card))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Reel card

public enum ReelKeepState: Sendable { case undecided, kept, discarded }

/// A 9:16 reel preview: board crop, burned-in caption preview, duration, optional watermark.
public struct ReelCard<Frame: View>: View {
    let duration: String
    let captionWords: [String]
    let currentWord: Int
    let titleCard: String?
    let watermark: Bool
    let isPlaying: Bool
    let state: ReelKeepState
    let frame: Frame

    public init(duration: String, captionWords: [String], currentWord: Int = 1, titleCard: String? = nil, watermark: Bool = false, isPlaying: Bool = false, state: ReelKeepState = .undecided, @ViewBuilder frame: () -> Frame) {
        self.duration = duration
        self.captionWords = captionWords
        self.currentWord = currentWord
        self.titleCard = titleCard
        self.watermark = watermark
        self.isPlaying = isPlaying
        self.state = state
        self.frame = frame()
    }

    /// Reels show 3-4 words at a time, like burned-in short-form captions.
    private var chunk: (words: [String], current: Int) {
        CaptionLine.chunk(captionWords, around: currentWord)
    }

    public var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack {
                frame
                    .frame(width: w, height: geo.size.height)
                    .clipped()
                VStack(alignment: .leading, spacing: w * 0.03) {
                    HStack {
                        Spacer(minLength: 0)
                        Chip(duration, tone: .inverted)
                    }
                    HStack {
                        if let titleCard {
                            Text(titleCard)
                                .font(.bl(.bricolageExtraBold, size: w * 0.075))
                                .foregroundStyle(Palette.onHighlight)
                                .padding(.horizontal, w * 0.04)
                                .padding(.vertical, w * 0.02)
                                .background(RoundedRectangle(cornerRadius: w * 0.025).fill(Palette.highlight))
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                    }
                    Spacer()
                    CaptionLine(words: chunk.words, current: chunk.current, fontSize: w * 0.105)
                        .padding(.bottom, geo.size.height * 0.17)
                }
                .padding(w * 0.05)
                if !isPlaying {
                    Image(systemName: "play.fill")
                        .font(.system(size: w * 0.1, weight: .bold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: w * 0.24, height: w * 0.24)
                        .background(Circle().fill(Palette.surface))
                        .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Stroke.border))
                        .opacity(0.92)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if watermark { WatermarkTag().padding(Space.xs) }
            }
            .overlay {
                if state == .discarded {
                    Palette.surface.opacity(0.7)
                }
            }
        }
        .aspectRatio(9 / 16, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(state == .kept ? Palette.accent : Palette.ink, lineWidth: state == .kept ? 3 : Stroke.border))
        .hardShadow(cornerRadius: Radius.card, interactive: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Reel, \(duration). Caption: \(captionWords.joined(separator: " "))")
    }
}

/// "Made with Boardlight" tag shown on Free-plan reels.
public struct WatermarkTag: View {
    public init() {}
    public var body: some View {
        HStack(spacing: 4) {
            BrandMark(size: 12)
            Text("Made with Boardlight").font(.bl(.interSemiBold, size: 9))
        }
        .foregroundStyle(Palette.onHighlight)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Capsule().fill(BoardColors.paper.opacity(0.92)))
        .overlay(Capsule().strokeBorder(Palette.onHighlight.opacity(0.5), lineWidth: 1))
        .accessibilityLabel("Made with Boardlight watermark")
    }
}

/// Burned-in caption style: Bricolage ExtraBold, white with a dark outline, current word on yellow.
public struct CaptionLine: View {
    /// The group of up to `size` words that contains word `index`.
    public static func chunk(_ words: [String], around index: Int, size: Int = 4) -> (words: [String], current: Int) {
        guard !words.isEmpty else { return ([], 0) }
        let i = min(max(index, 0), words.count - 1)
        let start = (i / size) * size
        let slice = Array(words[start..<min(start + size, words.count)])
        return (slice, i - start)
    }

    let words: [String]
    let current: Int
    let fontSize: CGFloat

    public init(words: [String], current: Int, fontSize: CGFloat) {
        self.words = words
        self.current = current
        self.fontSize = fontSize
    }

    public var body: some View {
        FlowLayout(spacing: fontSize * 0.28, lineSpacing: fontSize * 0.18) {
            ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                let isCurrent = index == current
                OutlinedText(word, size: fontSize, fill: isCurrent ? Palette.onHighlight : Palette.captionText, outline: isCurrent ? .clear : Palette.captionOutline)
                    .padding(.horizontal, isCurrent ? fontSize * 0.14 : 0)
                    .background {
                        if isCurrent {
                            RoundedRectangle(cornerRadius: fontSize * 0.18, style: .continuous).fill(Palette.highlight)
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Text with an outline, made by stacking offset copies (cheap and crisp at caption sizes).
public struct OutlinedText: View {
    let text: String
    let size: CGFloat
    let fill: Color
    let outline: Color

    public init(_ text: String, size: CGFloat, fill: Color, outline: Color) {
        self.text = text
        self.size = size
        self.fill = fill
        self.outline = outline
    }

    public var body: some View {
        let width = max(1, size * 0.055)
        let base = Text(text).font(captionFont)
        ZStack {
            ForEach(0..<16, id: \.self) { i in
                let a = Double(i) * .pi / 8
                base.foregroundStyle(outline).offset(x: width * cos(a), y: width * sin(a))
            }
            base.foregroundStyle(fill)
        }
    }

    private var captionFont: Font {
        // Devanagari words use Noto; everything else uses Bricolage ExtraBold.
        text.unicodeScalars.contains { (0x0900...0x097F).contains($0.value) }
            ? .bl(.devanagariSemiBold, size: size * 0.95)
            : .bl(.bricolageExtraBold, size: size)
    }
}

/// Wraps children onto multiple centred lines.
public struct FlowLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat
    var alignment: HorizontalAlignment

    public init(spacing: CGFloat = 6, lineSpacing: CGFloat = 4, alignment: HorizontalAlignment = .center) {
        self.spacing = spacing
        self.lineSpacing = lineSpacing
        self.alignment = alignment
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal: proposal, subviews: subviews)
        let height = rows.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(rows.count - 1, 0))
        let width = proposal.width ?? rows.map(\.width).max() ?? 0
        return CGSize(width: width, height: height)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(proposal: ProposedViewSize(width: bounds.width, height: nil), subviews: subviews)
        var y = bounds.minY
        for row in rows {
            var x: CGFloat
            switch alignment {
            case .leading: x = bounds.minX
            case .trailing: x = bounds.maxX - row.width
            default: x = bounds.minX + (bounds.width - row.width) / 2
            }
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(proposal: ProposedViewSize, subviews: Subviews) -> [Row] {
        let maxWidth = proposal.width ?? .infinity
        var rows: [Row] = [Row()]
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            let extra = rows[rows.count - 1].indices.isEmpty ? size.width : size.width + spacing
            if rows[rows.count - 1].width + extra > maxWidth, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            let isFirst = rows[rows.count - 1].indices.isEmpty
            rows[rows.count - 1].indices.append(index)
            rows[rows.count - 1].width += isFirst ? size.width : size.width + spacing
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }
}

#Preview("Cards") {
    ThemePreview {
        HStack(alignment: .top, spacing: Space.lg) {
            LectureCard(title: "Recursion: notes for tomorrow", subtitle: "Today, 10:30", duration: "45:12", statuses: [.notesReady, .reels(count: 4)]) {
                BoardThumbnail(.recursionTree)
            }
            .frame(width: 260)
            LectureCard(title: "Class 11 Physics: Newton's laws", subtitle: "Today, 8:05", duration: "52:40", statuses: [.processing(percent: 42)], progress: 0.42) {
                BoardThumbnail(.forceDiagram)
            }
            .frame(width: 260)
            ReelCard(duration: "0:38", captionWords: ["Base", "case", "ke", "bina", "recursion", "kabhi", "rukega", "nahi"], currentWord: 4, titleCard: "Why base case?", watermark: true) {
                BoardThumbnail(.recursionTree).scaleEffect(1.8)
            }
            .frame(width: 170)
        }
        .padding(.bottom, Space.sm)
    }
}
