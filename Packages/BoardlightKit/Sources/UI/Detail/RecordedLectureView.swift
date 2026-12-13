import AVKit
import DesignSystem
import Library
import SwiftUI

/// A recorded class that has no notes or reels: the video, its details and its folder.
struct RecordedLectureView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    let lectureID: UUID
    @State private var title = ""
    @FocusState private var editingTitle: Bool

    var body: some View {
        if let lecture = store.lecture(lectureID) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.lg) {
                    BackButton(title: "Library") { model.openLectureID = nil }
                    VStack(alignment: .leading, spacing: Space.xs) {
                        TextField("Class title", text: $title)
                            .textFieldStyle(.plain)
                            .textStyle(.h1)
                            .foregroundStyle(Palette.ink)
                            .focused($editingTitle)
                            .onSubmit { rename(lecture) }
                            .accessibilityLabel("Class title")
                        Text(details(lecture)).textStyle(.body).foregroundStyle(Palette.muted)
                    }
                    if let movie = lecture.movieURL {
                        MoviePlayer(url: movie)
                            .aspectRatio(16 / 10, contentMode: .fit)
                            .frame(maxHeight: 460)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.ink, lineWidth: Stroke.border))
                    }
                    HStack(alignment: .top, spacing: Space.lg) {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            fact(lecture.inputLogged ? "checkmark.circle" : "pencil.slash",
                                 lecture.inputLogged
                                    ? "Pen and pointer movements were saved with this class."
                                    : "Pen movements weren't saved. Check that Input Monitoring is allowed before your next class.")
                            fact("film", "Notes, reels and captions aren't made from recordings in this preview yet.")
                        }
                        Spacer(minLength: Space.md)
                        if let folder = lecture.folder {
                            SecondaryButton("Show in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([folder.appending(path: LectureFolders.movieName)])
                            }
                        }
                    }
                }
                .padding(Space.xl)
                .frame(maxWidth: 980, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .onAppear { title = lecture.title }
            .onChange(of: editingTitle) { _, editing in
                if !editing { rename(lecture) }
            }
        }
    }

    private func details(_ lecture: Lecture) -> String {
        [Format.recordedDate(lecture.recordedAt), Format.duration(lecture.duration), lecture.sourceName]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private func fact(_ image: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            Image(systemName: image).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
            Text(text).textStyle(.small).foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func rename(_ lecture: Lecture) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            title = lecture.title
        } else {
            store.update(lecture.id) { $0.title = name }
        }
    }
}

/// AppKit's player, with its usual controls.
private struct MoviePlayer: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.player = AVPlayer(url: url)
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {}

    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
        view.player?.pause()
        view.player = nil
    }
}
