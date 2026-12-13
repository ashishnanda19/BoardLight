import DesignSystem
import Library
import SwiftUI

enum LectureSort: String, CaseIterable, Identifiable {
    case newest = "Newest", oldest = "Oldest", longest = "Longest"
    var id: String { rawValue }
}

struct LibraryView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    @State private var search = ""
    @State private var sort: LectureSort = .newest

    private var lectures: [Lecture] {
        var list = model.visibleLectures
        if !search.isEmpty {
            list = list.filter {
                $0.title.localizedCaseInsensitiveContains(search) || $0.creator?.displayName.localizedCaseInsensitiveContains(search) == true
            }
        }
        switch sort {
        case .newest: list.sort { $0.recordedAt > $1.recordedAt }
        case .oldest: list.sort { $0.recordedAt < $1.recordedAt }
        case .longest: list.sort { $0.duration > $1.duration }
        }
        return list
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.simulated.contains(.permissionMissing) || (model.isLive && model.needsScreenPermission && model.visibleLectures.isEmpty) {
                PermissionMissingView()
            } else if model.visibleLectures.isEmpty {
                VStack(spacing: 0) {
                    if StateBanners.hasAny(model: model, store: store) {
                        // Minimum width for the same reason as in PermissionMissingView.
                        StateBanners(store: store).frame(minWidth: 620).padding([.horizontal, .top], Space.xl)
                    }
                    LibraryEmptyState()
                }
            } else {
                header
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.lg) {
                        if StateBanners.hasAny(model: model, store: store) {
                            StateBanners(store: store)
                        }
                        if lectures.isEmpty {
                            Text("No classes match “\(search)”.")
                                .textStyle(.body).foregroundStyle(Palette.muted)
                                .frame(maxWidth: .infinity).padding(.top, Space.xxl)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 248, maximum: 340), spacing: Space.lg)], spacing: Space.lg + Space.xxs) {
                            ForEach(lectures) { lecture in
                                Button { model.open(lecture) } label: { card(for: lecture) }
                                    .buttonStyle(.plain)
                                    .accessibilityHint(lecture.status.isProcessing ? "Shows processing progress" : (lecture.status == .recorded ? "Plays the recording" : "Opens notes, reels and video"))
                                    .overlay(alignment: .topTrailing) {
                                        CardMenu(label: "Actions for \(lecture.title)") { actions(for: lecture) }
                                            .padding(Space.xs)
                                    }
                                    .contextMenu { actions(for: lecture) }
                            }
                        }
                    }
                    .padding(.horizontal, Space.xl)
                    .padding(.top, Space.xs)
                    .padding(.bottom, Space.xl)
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Space.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Library").textStyle(.h1).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                Text(summary).textStyle(.small).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: Space.md)
            HStack(spacing: Space.xs) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.muted)
                TextField("Search classes", text: $search)
                    .textFieldStyle(.plain)
                    .textStyle(.small)
                    .foregroundStyle(Palette.ink)
            }
            .padding(.horizontal, Space.sm)
            .frame(width: 210, height: 34)
            .inkBordered(fill: Palette.surface, cornerRadius: Radius.pill)
            PillMenu(sort.rawValue, systemImage: "arrow.up.arrow.down") {
                Picker("Sort", selection: $sort) {
                    ForEach(LectureSort.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            .accessibilityLabel("Sort by \(sort.rawValue)")
            PrimaryButton("Record a class", systemImage: "record.circle") { model.startRecording() }
                .disabled(model.phase != .idle)
        }
        .padding(.horizontal, Space.xl)
        .padding(.top, Space.xl)
        .padding(.bottom, Space.lg)
    }

    private var summary: String {
        let all = model.visibleLectures
        let ready = all.filter { $0.status == .ready }.count
        let processing = all.filter(\.status.isProcessing).count
        var parts = [all.count == 1 ? "1 class" : "\(all.count) classes"]
        if !model.isLive || ready > 0 { parts.append("\(ready) ready") }
        if processing > 0 { parts.append("\(processing) processing") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private func actions(for lecture: Lecture) -> some View {
        Button("Open") { model.open(lecture) }
        if let folder = lecture.folder {
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([folder.appending(path: LectureFolders.movieName)])
            }
        }
        Divider()
        Button("Delete class…", role: .destructive) { model.pendingDelete = .lecture(lecture.id) }
    }

    @ViewBuilder private func card(for lecture: Lecture) -> some View {
        LectureCard(
            title: lecture.title,
            subtitle: [Format.recordedDate(lecture.recordedAt), lecture.creator?.displayName].compactMap { $0 }.joined(separator: " · "),
            duration: Format.duration(lecture.duration),
            statuses: statuses(lecture),
            progress: progress(lecture)
        ) {
            LectureThumbnail(topic: lecture.topic, movie: lecture.movieURL)
        }
    }

    private func progress(_ lecture: Lecture) -> Double? {
        if case .processing(_, let p, _) = lecture.status { return p }
        return nil
    }

    private func statuses(_ lecture: Lecture) -> [StatusChip.Status] {
        switch lecture.status {
        case .processing(_, let p, _): return [.processing(percent: Int(p * 100))]
        case .failed: return [.failed]
        case .recorded:
            switch model.jobs[lecture.id]?.state {
            case .running(.transcribing(let part)), .running(.findingBoard(let part)), .running(.cuttingReels(let part)):
                return [.recorded, .processing(percent: Int(part * 100))]
            default: break
            }
            if !lecture.sections.isEmpty {
                let notes: StatusChip.Status = lecture.notesMode == .ai ? .notesReady : .basicNotes
                return lecture.reels.isEmpty ? [.recorded, notes] : [notes, .reels(count: lecture.reels.count)]
            }
            return lecture.isTranscribed ? [.recorded, .transcript] : [.recorded]
        case .ready:
            var s: [StatusChip.Status] = [lecture.notesMode == .ai ? .notesReady : .basicNotes]
            if !lecture.reels.isEmpty { s.append(.reels(count: lecture.reels.count)) } else { s.append(.videoReady) }
            return s
        }
    }
}

/// "Record your first class." with the highlighter mark.
struct LibraryEmptyState: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: Space.xl) {
            Spacer(minLength: Space.lg)
            EmptyState(
                headline: "Record your first class.",
                highlighted: "first class.",
                message: model.isLive
                    ? "Press record and teach the way you always do. When you stop, your class video is saved here, and Boardlight makes its notes and short reels on this Mac."
                    : "Press record and teach the way you always do. When you stop, Boardlight writes your study notes and cuts short reels for you."
            ) {
                VStack(spacing: Space.sm) {
                    RecordButton { model.startRecording() }
                    KeyboardShortcutHint(model.recordShortcut.symbols, label: "or press")
                }
            }
            HStack(spacing: Space.md) {
                OutcomeStep(number: 1, title: "Record", detail: "Your screen, pen and voice", systemImage: "record.circle")
                Image(systemName: "arrow.right").font(.system(size: 14, weight: .bold)).foregroundStyle(Palette.muted)
                OutcomeStep(number: 2, title: "Notes PDF", detail: "Headings, key points, board shots", systemImage: "doc.richtext")
                Image(systemName: "arrow.right").font(.system(size: 14, weight: .bold)).foregroundStyle(Palette.muted)
                OutcomeStep(number: 3, title: "Reels", detail: "Vertical, with Hinglish captions", systemImage: "rectangle.portrait.on.rectangle.portrait")
            }
            Spacer(minLength: Space.lg)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(Space.xl)
    }
}

private struct OutcomeStep: View {
    let number: Int
    let title: String
    let detail: String
    let systemImage: String

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Palette.ink)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Palette.highlight))
                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Stroke.border))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).textStyle(.smallSemibold).foregroundStyle(Palette.ink)
                Text(detail).textStyle(.caption).foregroundStyle(Palette.muted)
            }
        }
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.xs)
        .frame(width: 228, height: 64, alignment: .leading)
        .inkBordered(fill: Palette.surface, cornerRadius: Radius.card)
    }
}

#Preview("Library") {
    let store = LectureStore()
    return ThemePreview(padding: 0) {
        MainWindowView(store: store).environmentObject(AppModel(store: store, onboardingComplete: true))
    }
    .frame(width: 2400, height: 800)
}

#Preview("Library empty") {
    let store = LectureStore.empty
    return ThemePreview(padding: 0) {
        MainWindowView(store: store).environmentObject(AppModel(store: store, onboardingComplete: true))
    }
    .frame(width: 2400, height: 800)
}
