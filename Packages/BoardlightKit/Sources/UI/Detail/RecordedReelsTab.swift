import AVKit
import DesignSystem
import Library
import SwiftUI

/// The reels of a recorded class. They are played straight from the recording; a video file is
/// only made when you export.
struct RecordedReelsTab: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    let lecture: Lecture

    @State private var playing: UUID?
    @StateObject private var playback = Playback()

    private var job: TranscriptionJob? { model.jobs[lecture.id] }

    var body: some View {
        Group {
            if lecture.isVeryShort {
                VStack {
                    VeryShortReelsState(duration: lecture.duration).frame(maxWidth: 560)
                    Spacer()
                }
                .padding(Space.xl)
            } else if lecture.reels.isEmpty {
                if let job, job.isActive { progress(job) } else { empty }
            } else {
                reels
            }
        }
        .onDisappear { stop() }
        .onChange(of: lecture.script) { stop() }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            if case .failed(let message) = job?.state {
                Text("No reels made").textStyle(.h3).foregroundStyle(Palette.ink)
                Text(message).textStyle(.body).foregroundStyle(Palette.muted)
            } else {
                Text("No reels yet").textStyle(.h3).foregroundStyle(Palette.ink)
                Text("Boardlight picks short explanations from your class and makes them upright with captions, on this Mac.")
                    .textStyle(.body).foregroundStyle(Palette.muted)
            }
            PrimaryButton("Cut reels", systemImage: "wand.and.stars") { cut() }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 420, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func cut() {
        if case .failed = job?.state { model.cancelTranscription(lecture.id) }
        model.requestReels(lecture.id)
    }

    private func progress(_ job: TranscriptionJob) -> some View {
        let (text, value): (String, Double?) = switch job.state {
        case .running(.cuttingReels(let part)): ("Cutting your reels", part)
        case .running(.downloading(let part)): ("Downloading the speech model", part)
        case .running(.loadingModel): ("Preparing the speech model. The first time can take a couple of minutes.", nil)
        case .running(.transcribing(let part)): ("Listening to your class", part)
        case .running(.findingBoard(let part)): ("Finding the board moments", part)
        case .running(.writingNotes): ("Writing your notes", nil)
        default: (model.phase == .idle ? "Waiting for another class to finish" : "Waiting until you stop recording", nil)
        }
        return VStack(alignment: .leading, spacing: Space.sm) {
            Text(value.map { "\(text): \(Int($0 * 100))%" } ?? text)
                .textStyle(.bodySemibold).foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let value { ThinProgressBar(value: value, height: 6) }
            SecondaryButton("Cancel", size: .small) { model.cancelTranscription(lecture.id) }
        }
        .frame(maxWidth: 420, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var reels: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: Space.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(lecture.reels.count) \(lecture.reels.count == 1 ? "reel" : "reels") picked from your class")
                        .textStyle(.h3).foregroundStyle(Palette.ink)
                    Text("Whole sentences, fillers removed, captions in \(lecture.script.spokenName) · \(lecture.keptReels.count) kept")
                        .textStyle(.small).foregroundStyle(Palette.muted)
                }
                Spacer()
                SecondaryButton("Find more reels", systemImage: "wand.and.stars", size: .small) { cut() }
                    .disabled(job?.isActive == true)
                PrimaryButton("Export kept reels (\(lecture.keptReels.count))", systemImage: "square.and.arrow.up", size: .small) {
                    model.exportKeptReels(lecture)
                }
                .disabled(lecture.keptReels.isEmpty || model.export != nil)
            }
            .padding(.horizontal, Space.xl)
            .padding(.top, Space.lg)

            if let job, job.isActive {
                Text("Looking for more reels…").textStyle(.small).foregroundStyle(Palette.muted)
                    .padding(.horizontal, Space.xl).padding(.top, Space.xs)
            } else if case .failed(let message) = job?.state {
                Text(message).textStyle(.small).foregroundStyle(Palette.muted)
                    .padding(.horizontal, Space.xl).padding(.top, Space.xs)
            }

            ScrollView([.horizontal, .vertical]) {
                HStack(alignment: .top, spacing: Space.lg) {
                    ForEach(lecture.reels) { column($0) }
                }
                .padding(.horizontal, Space.xl)
                .padding(.vertical, Space.lg)
            }

            if store.account.hasWatermark {
                HStack(spacing: Space.xs) {
                    Image(systemName: "seal").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink)
                    Text("On the Free plan, reels export at 720p with a small “Made with Boardlight” tag.")
                        .textStyle(.small).foregroundStyle(Palette.muted)
                    Button("Remove watermark") { model.showPlans() }.buttonStyle(.inlineLink)
                }
                .padding(.horizontal, Space.xl)
                .padding(.bottom, Space.md)
            }
        }
    }

    private func column(_ reel: Reel) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Button { toggle(reel) } label: { card(reel) }
                .buttonStyle(.plain)
                .frame(width: 216)
                .accessibilityLabel("Reel: \(reel.title), \(Format.duration(reel.duration))")
                .accessibilityHint(playing == reel.id ? "Pauses the reel" : "Plays the reel here")

            Text(reel.captionWords(lecture.script).joined(separator: " "))
                .textStyle(lecture.script == .hindi ? .devanagari : .small)
                .foregroundStyle(Palette.muted)
                .lineLimit(2, reservesSpace: true)
                .frame(width: 216, alignment: .leading)

            HStack(spacing: Space.xs) {
                TextField("Reel title", text: Binding(
                    get: { reel.title },
                    set: { value in store.update(lecture.id) { l in
                        if let i = l.reels.firstIndex(where: { $0.id == reel.id }) { l.reels[i].title = value }
                    } }
                ))
                .textFieldStyle(.ink)
                .accessibilityLabel("Reel title")
                IconButton("trash", label: "Delete reel \(reel.title)", size: 30) {
                    if playing == reel.id { stop() }
                    model.pendingDelete = .reel(reel.id, lecture: lecture.id)
                }
                .help("Delete this reel")
            }
            .frame(width: 216)

            HStack(spacing: Space.xs) {
                DecisionButton(title: "Keep", systemImage: "checkmark", selected: reel.decision == .kept, tone: .keep) {
                    store.setDecision(.kept, reel: reel.id, in: lecture.id)
                }
                DecisionButton(title: "Discard", systemImage: "xmark", selected: reel.decision == .discarded, tone: .discard) {
                    store.setDecision(.discarded, reel: reel.id, in: lecture.id)
                }
            }
            .frame(width: 216)
        }
    }

    @ViewBuilder private func card(_ reel: Reel) -> some View {
        if playing == reel.id {
            MoviePlayer(player: playback.player, controls: false)
                .frame(width: 216, height: 384)
                .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.ink, lineWidth: Stroke.border))
                .overlay(alignment: .bottom) {
                    ThinProgressBar(value: min(1, playback.editTime / max(reel.duration, 1)), height: 4)
                        .padding(.horizontal, Space.sm).padding(.bottom, Space.sm)
                }
                .contentShape(Rectangle())
        } else {
            ReelCard(
                duration: Format.duration(reel.duration), captionWords: [], titleCard: reel.title.trimmingCharacters(in: .whitespaces).isEmpty ? nil : reel.title,
                watermark: store.account.hasWatermark,
                state: reel.decision == .kept ? .kept : (reel.decision == .discarded ? .discarded : .undecided)
            ) {
                ReelStill(url: reel.picture)
            }
        }
    }

    private func toggle(_ reel: Reel) {
        if playing == reel.id { stop(); return }
        guard let material = model.material(lecture), let plan = model.reelPlan(reel, in: lecture, material: material) else { return }
        playing = reel.id
        playback.show(material.movie, plan: plan, autoplay: true)
    }

    private func stop() {
        playing = nil
        playback.stop()
    }
}

/// The picture saved for a reel.
struct ReelStill: View {
    let url: URL?

    var body: some View {
        if let url, let image = NSImage(contentsOf: url) {
            Color.clear.overlay(Image(nsImage: image).resizable().scaledToFill()).clipped()
        } else {
            Palette.line
        }
    }
}
