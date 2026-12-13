import AVKit
import DesignSystem
import Library
import SwiftUI

/// A recorded class: the video on the left, its transcript on the right.
struct RecordedLectureView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    let lectureID: UUID
    @StateObject private var playback = Playback()
    @State private var title = ""
    @FocusState private var editingTitle: Bool

    var body: some View {
        if let lecture = store.lecture(lectureID) {
            HStack(spacing: 0) {
                video(lecture)
                Rectangle().fill(Palette.line).frame(width: 1)
                TranscriptPanel(store: store, lecture: lecture, playback: playback)
                    .frame(width: 340)
            }
            .onAppear {
                title = lecture.title
                if let movie = lecture.movieURL { playback.load(movie) }
            }
            .onDisappear { playback.stop() }
            .onChange(of: editingTitle) { _, editing in
                if !editing { rename(lecture) }
            }
        }
    }

    private func video(_ lecture: Lecture) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                BackButton(title: "Library") { model.openLectureID = nil }
                VStack(alignment: .leading, spacing: Space.xs) {
                    TextField("Class title", text: $title, axis: .vertical)
                        .textFieldStyle(.plain)
                        .textStyle(.h2)
                        .foregroundStyle(Palette.ink)
                        .focused($editingTitle)
                        .onSubmit { rename(lecture) }
                        .accessibilityLabel("Class title")
                    Text(details(lecture)).textStyle(.body).foregroundStyle(Palette.muted)
                }
                MoviePlayer(player: playback.player)
                    .aspectRatio(16 / 10, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.ink, lineWidth: Stroke.border))
                VStack(alignment: .leading, spacing: Space.xs) {
                    fact(lecture.inputLogged ? "checkmark.circle" : "pencil.slash",
                         lecture.inputLogged
                            ? "Pen and pointer movements were saved with this class."
                            : "Pen movements weren't saved. Check that Input Monitoring is allowed before your next class.")
                    fact("film", "Notes and reels aren't made from recordings in this preview yet.")
                }
                if let folder = lecture.folder {
                    SecondaryButton("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([folder.appending(path: LectureFolders.movieName)])
                    }
                }
            }
            .padding(Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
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
        } else if name != lecture.title {
            store.update(lecture.id) { $0.title = name }
        }
    }
}

/// The player and where it is, so the transcript can follow and seek.
@MainActor
final class Playback: ObservableObject {
    let player = AVPlayer()
    @Published var time: TimeInterval = 0
    private var observer: Any?

    func load(_ url: URL) {
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        observer = observer ?? player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 5), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.time = time.seconds }
        }
    }

    func seek(to seconds: TimeInterval) {
        time = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        player.play()
    }

    func stop() {
        player.pause()
        if let observer { player.removeTimeObserver(observer) }
        observer = nil
        player.replaceCurrentItem(with: nil)
    }
}

/// AppKit's player, with its usual controls.
private struct MoviePlayer: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.player = player
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {}
}
