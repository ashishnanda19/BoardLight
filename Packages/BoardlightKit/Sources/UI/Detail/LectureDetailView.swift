import DesignSystem
import Library
import SwiftUI

struct LectureDetailView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    let lectureID: UUID

    var body: some View {
        if let lecture = store.lecture(lectureID) {
            VStack(alignment: .leading, spacing: 0) {
                header(lecture)
                    .padding(.horizontal, Space.xl)
                    .padding(.top, Space.lg)
                UnderlineTabs(selection: $model.detailTab, items: [
                    (DetailTab.notes, "Notes", lecture.notesMode == .basic ? "Basic" : nil),
                    (DetailTab.reels, "Reels", lecture.reels.isEmpty ? nil : "\(lecture.reels.count)"),
                    (DetailTab.video, "Full video", nil),
                ])
                .padding(.horizontal, Space.xl)
                .padding(.top, Space.lg)
                Rectangle().fill(Palette.line).frame(height: 1)
                Group {
                    switch model.detailTab {
                    case .notes: NotesTab(store: store, lecture: lecture)
                    case .reels: ReelsTab(store: store, lecture: lecture)
                    case .video: FullVideoTab(store: store, lecture: lecture)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func header(_ lecture: Lecture) -> some View {
        VStack(alignment: .leading, spacing: Space.md) {
            BackButton(title: model.sidebar == .notes ? "Notes" : "Library") { model.openLectureID = nil }
            HStack(alignment: .bottom, spacing: Space.lg) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    TextField("Lecture title", text: Binding(
                        get: { lecture.title },
                        set: { value in store.update(lecture.id) { $0.title = value } }
                    ))
                    .textFieldStyle(.plain)
                    .textStyle(.h1)
                    .foregroundStyle(Palette.ink)
                    .accessibilityLabel("Lecture title")
                    .help("Click to rename")
                    HStack(spacing: Space.sm) {
                        Label(Format.recordedDate(lecture.recordedAt), systemImage: "calendar")
                        Text("·")
                        Label(Format.duration(lecture.duration), systemImage: "clock")
                        Text("·")
                        Label(lecture.notesMode == .ai ? "AI notes" : "Basic notes", systemImage: lecture.notesMode == .ai ? "sparkles" : "doc.text")
                    }
                    .labelStyle(TightLabelStyle())
                    .textStyle(.small)
                    .foregroundStyle(Palette.muted)
                }
                Spacer(minLength: Space.md)
                ScriptToggle(selection: Binding(
                    get: { lecture.script },
                    set: { value in store.update(lecture.id) { $0.script = value } }
                ))
                PrimaryButton("Export all", systemImage: "square.and.arrow.up") {
                    model.show("Exported notes, \(lecture.keptReels.count) reels, video and captions to \(model.outputFolder)")
                }
            }
        }
    }
}

// MARK: - Notes tab

struct NotesTab: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    let lecture: Lecture
    @State private var zoom: Double = 0.8

    var body: some View {
        HStack(spacing: 0) {
            pdfPreview
            Rectangle().fill(Palette.line).frame(width: 1)
            sectionList
                .frame(width: 440)
        }
    }

    private var pdfPreview: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.sm) {
                Image(systemName: "doc.richtext").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
                Text("notes.pdf").textStyle(.smallSemibold).foregroundStyle(Palette.ink)
                Text("· \(lecture.notesPageCount) pages · A4").textStyle(.small).foregroundStyle(Palette.muted)
                Spacer()
                IconButton("minus.magnifyingglass", label: "Zoom out", size: 28) { zoom = max(0.5, zoom - 0.1) }
                Text("\(Int(zoom * 100))%").textStyle(.smallSemibold).monospacedDigit().foregroundStyle(Palette.ink).frame(width: 44)
                IconButton("plus.magnifyingglass", label: "Zoom in", size: 28) { zoom = min(1.6, zoom + 0.1) }
            }
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.sm)
            GeometryReader { geo in
            ScrollView([.vertical, .horizontal]) {
                VStack(spacing: Space.lg) {
                    PDFTitlePage(lecture: lecture)
                        .frame(width: 595 * zoom, height: 842 * zoom)
                    ForEach(Array(lecture.sections.enumerated()), id: \.element.id) { index, section in
                        PDFSectionPage(lecture: lecture, section: section, number: index + 1)
                            .frame(width: 595 * zoom, height: 842 * zoom)
                    }
                }
                .padding(Space.lg)
                .frame(minWidth: geo.size.width)
            }
            }
            .background(Palette.line.opacity(0.5))
        }
    }

    private var sectionList: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.md) {
                    if lecture.notesMode == .basic || store.account.isOut {
                        BasicNotesBanner(store: store, lectureID: lecture.id)
                    }
                    if model.simulated.contains(.noWritingDetected) || lecture.noWritingDetected {
                        NoWritingBanner()
                    }
                    SectionHeader("Sections", subtitle: "\(lecture.sections.count) sections · click any text to edit")
                    ForEach(lecture.sections) { section in
                        NotesSectionEditor(store: store, lecture: lecture, section: section, showsSnapshot: !model.simulated.contains(.noWritingDetected))
                    }
                }
                .padding(Space.lg)
            }
            Rectangle().fill(Palette.line).frame(height: 1)
            HStack(spacing: Space.xs) {
                SecondaryButton("Regenerate", systemImage: "arrow.clockwise", size: .small) { model.requestAIJob(for: lecture.id) }
                    .help("Free 2 times per lecture, then 1 credit")
                SecondaryButton("Copy text", systemImage: "doc.on.doc", size: .small) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(plainText, forType: .string)
                    model.show("Notes copied as text")
                }
                Spacer(minLength: 0)
                PrimaryButton("Export PDF", systemImage: "arrow.down.doc", size: .small) { model.show("Saved notes.pdf to \(model.outputFolder)") }
            }
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.md)
        }
    }

    private var plainText: String {
        ([lecture.title, ""] + lecture.sections.flatMap { s in
            ["\(s.heading) (\(Format.duration(s.start))–\(Format.duration(s.end)))"] + s.keyPoints.map { "• \($0)" } + [""]
        }).joined(separator: "\n")
    }
}

struct BasicNotesBanner: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    let lectureID: UUID

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.xs) {
                Image(systemName: "doc.text").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                Text("These are basic notes").textStyle(.bodySemibold).foregroundStyle(Palette.ink)
            }
            Text(store.account.isOut
                 ? "You're out of AI credits, so these notes were made on your Mac. Get AI headings and key points with a credit pack or an upgrade."
                 : "Made on your Mac without AI, at no cost. Use 1 AI credit for clearer headings and key points.")
                .textStyle(.small).foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.xs) {
                if store.account.isOut {
                    SecondaryButton("Buy credits", size: .small) { model.showUpgradeSheet = true }
                    PrimaryButton("Upgrade", size: .small) { model.showPlans() }
                } else {
                    PrimaryButton("Make AI notes · 1 credit", systemImage: "sparkles", size: .small) {
                        model.requestAIJob(for: lectureID)
                        store.update(lectureID) { $0.notesMode = .ai }
                    }
                }
            }
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .inkBordered(fill: Palette.highlight.opacity(0.18), cornerRadius: Radius.card)
    }
}

struct NotesSectionEditor: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    let lecture: Lecture
    let section: NotesSection
    let showsSnapshot: Bool
    /// What "Watch" does. Sample lectures just switch to the video tab.
    var watch: (() -> Void)?

    /// The board picture of a recorded class, or the sample sketch.
    private var snapshot: NSImage? {
        guard let folder = lecture.folder, let file = section.snapshots.last else { return nil }
        return NSImage(contentsOf: folder.appending(path: file))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(alignment: .top, spacing: Space.sm) {
                if showsSnapshot && (lecture.folder == nil || snapshot != nil) {
                    Group {
                        if let snapshot {
                            Image(nsImage: snapshot).resizable().aspectRatio(contentMode: .fill)
                        } else {
                            LectureThumbnail(topic: section.topic)
                        }
                    }
                        .frame(width: 88, height: 55)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.ink, lineWidth: 1.5))
                        .accessibilityLabel("Board snapshot")
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    TextField("Heading", text: binding(\.heading), axis: .vertical)
                        .textFieldStyle(.plain)
                        .textStyle(.h3)
                        .foregroundStyle(Palette.ink)
                        .accessibilityLabel("Section heading")
                    Button {
                        if let watch { watch() } else { model.detailTab = .video }
                    } label: {
                        Chip("Watch \(Format.duration(section.start))–\(Format.duration(section.end))", systemImage: "play.fill", tone: .neutral)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Watch this part from \(Format.duration(section.start))")
                }
                Spacer(minLength: 0)
                IconButton("trash", label: "Delete section \(section.heading)", size: 28) {
                    model.pendingDelete = .section(section.id, lecture: lecture.id)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(section.keyPoints.indices, id: \.self) { i in
                    HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                        Circle().fill(Palette.accent).frame(width: 6, height: 6).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                        TextField("Key point", text: pointBinding(i), axis: .vertical)
                            .textFieldStyle(.plain)
                            .textStyle(.small)
                            .foregroundStyle(Palette.ink)
                            .accessibilityLabel("Key point \(i + 1)")
                        Button {
                            // A field still being typed in would write into the next line.
                            NSApp.keyWindow?.makeFirstResponder(nil)
                            model.deleteKeyPoint(i, section: section.id, in: lecture.id)
                        } label: {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.muted)
                                .frame(width: 18, height: 18)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Delete this point")
                        .accessibilityLabel("Delete key point \(i + 1)")
                    }
                }
            }
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .inkBordered(fill: Palette.surface, cornerRadius: Radius.card)
    }

    private func binding(_ keyPath: WritableKeyPath<NotesSection, String>) -> Binding<String> {
        Binding(
            get: { section[keyPath: keyPath] },
            set: { value in
                store.update(lecture.id) { l in
                    if let i = l.sections.firstIndex(where: { $0.id == section.id }) { l.sections[i][keyPath: keyPath] = value }
                }
            }
        )
    }

    private func pointBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: { section.keyPoints.indices.contains(index) ? section.keyPoints[index] : "" },
            set: { value in
                store.update(lecture.id) { l in
                    if let i = l.sections.firstIndex(where: { $0.id == section.id }), l.sections[i].keyPoints.indices.contains(index) {
                        l.sections[i].keyPoints[index] = value
                    }
                }
            }
        )
    }
}

// MARK: - PDF page previews of the sample lectures (recorded classes show their real notes.pdf)

struct PDFPage<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        GeometryReader { geo in
            let scale = geo.size.width / 595
            content
                .frame(width: 595, height: 842, alignment: .topLeading)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .background(Color.white)
        .environment(\.colorScheme, .light) // a printed page is always light
        .overlay(Rectangle().strokeBorder(Palette.ink.opacity(0.25), lineWidth: 1))
        .background(Rectangle().fill(Palette.ink.opacity(0.18)).offset(x: 3, y: 3))
        .accessibilityElement(children: .combine)
    }
}

struct PDFTitlePage: View {
    let lecture: Lecture
    var body: some View {
        PDFPage {
            VStack(alignment: .leading, spacing: 0) {
                Rectangle().fill(Palette.accent).frame(height: 14)
                VStack(alignment: .leading, spacing: 18) {
                    Text("STUDY NOTES").font(.bl(.interSemiBold, size: 12)).tracking(2).foregroundStyle(Palette.muted)
                    Text(lecture.title).font(.bl(.bricolageExtraBold, size: 46)).tracking(-1.4).foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Text(Format.longDate(lecture.recordedAt))
                        Text("·")
                        Text(Format.duration(lecture.duration))
                        Text("·")
                        Text("\(lecture.sections.count) sections")
                    }
                    .font(.bl(.interMedium, size: 13)).foregroundStyle(Palette.muted)
                    Rectangle().fill(Palette.ink).frame(height: 2).padding(.top, 8)
                    Text("IN THIS CLASS").font(.bl(.interSemiBold, size: 11)).tracking(1.6).foregroundStyle(Palette.muted).padding(.top, 8)
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(lecture.sections.enumerated()), id: \.element.id) { i, s in
                            HStack(alignment: .firstTextBaseline) {
                                Text(String(format: "%02d", i + 1)).font(.bl(.bricolageExtraBold, size: 15)).foregroundStyle(Palette.accent)
                                Text(s.heading).font(.bl(.interSemiBold, size: 14)).foregroundStyle(Palette.ink)
                                Spacer()
                                Text(Format.duration(s.start)).font(.bl(.interRegular, size: 12)).foregroundStyle(Palette.muted)
                            }
                        }
                    }
                }
                .padding(.horizontal, 56)
                .padding(.top, 72)
                Spacer()
                HStack {
                    Wordmark(size: 12)
                    Spacer()
                    Text("Made with Boardlight").font(.bl(.interRegular, size: 10)).foregroundStyle(Palette.muted)
                }
                .padding(.horizontal, 56)
                .padding(.bottom, 36)
            }
        }
    }
}

struct PDFSectionPage: View {
    let lecture: Lecture
    let section: NotesSection
    let number: Int
    var body: some View {
        PDFPage {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(lecture.title).font(.bl(.interMedium, size: 10)).foregroundStyle(Palette.muted)
                    Spacer()
                    Text("\(number + 1)").font(.bl(.interMedium, size: 10)).foregroundStyle(Palette.muted)
                }
                Text(String(format: "%02d", number)).font(.bl(.bricolageExtraBold, size: 18)).foregroundStyle(Palette.accent).padding(.top, 18)
                HighlightedText(section.heading, style: .h1)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(section.keyPoints, id: \.self) { point in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Circle().fill(Palette.ink).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] }
                            Text(point).font(.bl(.interRegular, size: 13.5)).foregroundStyle(Palette.ink)
                                .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                BoardThumbnail(section.topic.sketch)
                    .frame(height: 270)
                    .overlay(Rectangle().strokeBorder(Palette.ink, lineWidth: 1.5))
                    .padding(.top, 6)
                HStack(spacing: 8) {
                    Image(systemName: "play.circle.fill").foregroundStyle(Palette.accent)
                    Text("Watch this part: \(Format.duration(section.start))–\(Format.duration(section.end))")
                        .font(.bl(.interSemiBold, size: 12)).foregroundStyle(Palette.ink)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(Palette.highlight.opacity(0.35)))
                Spacer()
            }
            .padding(.horizontal, 56)
            .padding(.vertical, 40)
        }
    }
}
