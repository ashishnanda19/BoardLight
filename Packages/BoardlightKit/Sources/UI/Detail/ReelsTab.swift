import DesignSystem
import Library
import SwiftUI

struct ReelsTab: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: MockLectureStore
    let lecture: Lecture
    @State private var playing: UUID?

    var body: some View {
        if lecture.isVeryShort {
            VStack {
                VeryShortReelsState(duration: lecture.duration).frame(maxWidth: 560)
                Spacer()
            }
            .padding(Space.xl)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: Space.md) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(lecture.reels.count) reels picked from your class")
                            .textStyle(.h3).foregroundStyle(Palette.ink)
                        Text("Self-contained explanations, cut on sentence boundaries, fillers removed · \(lecture.keptReels.count) kept")
                            .textStyle(.small).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    SecondaryButton("Find more reels", systemImage: "wand.and.stars", size: .small) {
                        model.show("Looking for more reels in this class…", kind: .info)
                    }
                    PrimaryButton("Export kept reels (\(lecture.keptReels.count))", systemImage: "square.and.arrow.up", size: .small) {
                        model.show("Exported \(lecture.keptReels.count) reels at \(store.account.hasWatermark ? "720p" : "1080p")")
                    }
                    .disabled(lecture.keptReels.isEmpty)
                }
                .padding(.horizontal, Space.xl)
                .padding(.top, Space.lg)

                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: Space.lg) {
                        ForEach(lecture.reels) { reel in
                            ReelColumn(store: store, lecture: lecture, reel: reel, isPlaying: playing == reel.id) {
                                playing = playing == reel.id ? nil : reel.id
                            }
                        }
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
                }
                Spacer(minLength: Space.lg)
            }
        }
    }
}

struct ReelColumn: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: MockLectureStore
    let lecture: Lecture
    let reel: Reel
    let isPlaying: Bool
    let togglePlay: () -> Void

    @State private var word = 0
    @State private var elapsed: Double = 0
    private let timer = Timer.publish(every: 0.32, on: .main, in: .common).autoconnect()

    var body: some View {
        let words = reel.captionWords(lecture.script)
        VStack(alignment: .leading, spacing: Space.sm) {
            Button(action: togglePlay) {
                ReelCard(
                    duration: isPlaying ? "\(Format.duration(elapsed)) / \(Format.duration(reel.duration))" : Format.duration(reel.duration),
                    captionWords: words,
                    currentWord: isPlaying ? word : reel.highlightedWord,
                    titleCard: isPlaying && elapsed > 2 ? nil : reel.title,
                    watermark: store.account.hasWatermark,
                    isPlaying: isPlaying,
                    state: cardState
                ) {
                    ReelFrame(topic: reel.topic, focus: isPlaying ? min(1, reel.cropFocus + elapsed * 0.004) : reel.cropFocus)
                        .scaleEffect(isPlaying ? 1.06 : 1)
                }
                .overlay(alignment: .bottom) {
                    if isPlaying {
                        ThinProgressBar(value: elapsed / reel.duration, height: 4).padding(.horizontal, Space.sm).padding(.bottom, Space.sm)
                    }
                }
            }
            .buttonStyle(.plain)
            .frame(width: 216)
            .accessibilityHint(isPlaying ? "Pauses the reel" : "Plays the reel here")
            .onReceive(timer) { _ in
                guard isPlaying else { return }
                word = (word + 1) % max(words.count, 1)
                elapsed = min(reel.duration, elapsed + 0.32)
            }
            .onChange(of: isPlaying) { word = 0; elapsed = 0 }

            Text(words.joined(separator: " "))
                .textStyle(reel.captions[lecture.script] != nil && lecture.script == .hindi ? .devanagari : .small)
                .foregroundStyle(Palette.muted)
                .lineLimit(2, reservesSpace: true)
                .frame(width: 216, alignment: .leading)

            TextField("Reel title", text: Binding(
                get: { reel.title },
                set: { value in store.update(lecture.id) { l in
                    if let i = l.reels.firstIndex(where: { $0.id == reel.id }) { l.reels[i].title = value }
                } }
            ))
            .textFieldStyle(.ink)
            .frame(width: 216)
            .accessibilityLabel("Reel title")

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

    private var cardState: ReelKeepState {
        switch reel.decision {
        case .kept: .kept
        case .discarded: .discarded
        case .undecided: .undecided
        }
    }
}

struct DecisionButton: View {
    enum Tone { case keep, discard }
    let title: String
    let systemImage: String
    let selected: Bool
    let tone: Tone
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage).font(.system(size: 11, weight: .bold))
                Text(title).textStyle(.smallSemibold)
            }
            .foregroundStyle(selected ? (tone == .keep ? Palette.onAccent : Palette.background) : Palette.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .inkBordered(fill: selected ? (tone == .keep ? Palette.accent : Palette.ink) : Palette.surface, cornerRadius: Radius.pill)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}
