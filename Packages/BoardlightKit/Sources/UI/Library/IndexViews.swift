import DesignSystem
import Library
import SwiftUI

/// Sidebar ▸ Notes: every lecture's notes, newest first.
struct NotesIndexView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore

    var body: some View {
        let lectures = model.showsEmptyLibrary ? [] : store.lecturesWithNotes
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: "Notes", subtitle: "\(lectures.count) notes PDFs · \(lectures.reduce(0) { $0 + $1.notesPageCount }) pages")
            if lectures.isEmpty {
                IndexEmpty(systemImage: "doc.text", title: "No notes yet", message: "Notes appear here after your first class finishes processing.")
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: Space.lg)], spacing: Space.lg) {
                        ForEach(lectures) { lecture in
                            Button { model.detailTab = .notes; model.openLectureID = lecture.id } label: {
                                NotesTile(lecture: lecture)
                            }
                            .buttonStyle(.plain)
                            .overlay(alignment: .bottomTrailing) {
                                CardMenu(label: "Actions for the notes of \(lecture.title)") { actions(for: lecture) }
                                    .padding(Space.xs)
                            }
                            .contextMenu { actions(for: lecture) }
                        }
                    }
                    .padding(.horizontal, Space.xl)
                    .padding(.bottom, Space.xl)
                }
            }
        }
    }
}

extension NotesIndexView {
    @ViewBuilder fileprivate func actions(for lecture: Lecture) -> some View {
        Button("Delete notes…", role: .destructive) { model.pendingDelete = .notes(lecture.id) }
        Button("Delete class…", role: .destructive) { model.pendingDelete = .lecture(lecture.id) }
    }
}

private struct NotesTile: View {
    let lecture: Lecture
    var body: some View {
        HStack(alignment: .top, spacing: Space.md) {
            PDFTitlePage(lecture: lecture)
                .frame(width: 84, height: 119)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(lecture.title).textStyle(.bodySemibold).foregroundStyle(Palette.ink).lineLimit(2)
                Text("\(Format.recordedDate(lecture.recordedAt)) · \(lecture.notesPageCount) pages").textStyle(.small).foregroundStyle(Palette.muted)
                if let creator = lecture.creator {
                    Text("By \(creator.displayName)").textStyle(.small).foregroundStyle(Palette.muted).lineLimit(1)
                }
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(lecture.sections.prefix(lecture.creator == nil ? 3 : 2)) { s in
                        Text("• " + s.heading).textStyle(.caption).foregroundStyle(Palette.muted).lineLimit(1)
                    }
                }
                .padding(.top, 2)
                Spacer(minLength: 0)
                StatusChip(lecture.notesMode == .ai ? .notesReady : .basicNotes)
            }
            Spacer(minLength: 0)
        }
        .padding(Space.md)
        .frame(height: 170)
        .inkBordered(fill: Palette.surface, cornerRadius: Radius.card)
        .hardShadow(cornerRadius: Radius.card, interactive: true)
        .accessibilityElement(children: .combine)
    }
}

/// Sidebar ▸ Reels: every reel from every lecture.
struct ReelsIndexView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    @State private var filter: KeepFilter = .all

    enum KeepFilter: Hashable { case all, kept, undecided }

    var body: some View {
        let items = (model.showsEmptyLibrary ? [] : store.allReels).filter { item in
            switch filter {
            case .all: item.reel.decision != .discarded
            case .kept: item.reel.decision == .kept
            case .undecided: item.reel.decision == .undecided
            }
        }
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: "Reels", subtitle: "\(store.allReels.count) reels from \(store.lectures.filter { !$0.reels.isEmpty }.count) classes · \(store.allReels.filter { $0.reel.decision == .kept }.count) kept") {
                SegmentedPills(selection: $filter, options: [.init(.all, title: "All"), .init(.kept, title: "Kept"), .init(.undecided, title: "To review")])
            }
            if items.isEmpty {
                IndexEmpty(systemImage: "rectangle.portrait.on.rectangle.portrait", title: "No reels here", message: "Reels appear here after a class has its notes.")
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 168, maximum: 200), spacing: Space.lg)], alignment: .leading, spacing: Space.lg) {
                        ForEach(items, id: \.reel.id) { item in
                            Button { model.open(item.lecture, tab: .reels) } label: {
                                VStack(alignment: .leading, spacing: Space.xs) {
                                    let recorded = item.lecture.folder != nil
                                    ReelCard(duration: Format.duration(item.reel.duration), captionWords: recorded ? [] : item.reel.captionWords(item.lecture.script), currentWord: item.reel.highlightedWord, watermark: store.account.hasWatermark, state: item.reel.decision == .kept ? .kept : .undecided) {
                                        if recorded {
                                            ReelStill(url: item.reel.picture)
                                        } else {
                                            ReelFrame(topic: item.reel.topic, focus: item.reel.cropFocus)
                                        }
                                    }
                                    Text(item.reel.title).textStyle(.smallSemibold).foregroundStyle(Palette.ink).lineLimit(1)
                                    Text(item.lecture.title).textStyle(.caption).foregroundStyle(Palette.muted).lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Delete reel…", role: .destructive) {
                                    model.pendingDelete = .reel(item.reel.id, lecture: item.lecture.id)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, Space.xl)
                    .padding(.bottom, Space.xl)
                }
            }
        }
    }
}

struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    let trailing: Trailing

    init(title: String, subtitle: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textStyle(.h1).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                Text(subtitle).textStyle(.small).foregroundStyle(Palette.muted)
            }
            Spacer()
            trailing
        }
        .padding(.horizontal, Space.xl)
        .padding(.top, Space.xl)
        .padding(.bottom, Space.lg)
    }
}

struct IndexEmpty: View {
    let systemImage: String
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: Space.sm) {
            Spacer()
            Image(systemName: systemImage).font(.system(size: 28, weight: .medium)).foregroundStyle(Palette.ink)
            Text(title).textStyle(.h3).foregroundStyle(Palette.ink)
            Text(message).textStyle(.body).foregroundStyle(Palette.muted)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}
