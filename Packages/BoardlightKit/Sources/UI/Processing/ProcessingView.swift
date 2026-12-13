import DesignSystem
import Library
import SwiftUI

/// Shown right after stopping a recording, and when a processing (or failed) lecture is opened.
struct ProcessingView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    let lectureID: UUID

    var body: some View {
        if let lecture = store.lecture(lectureID) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.lg) {
                    BackButton(title: "Library") { model.openLectureID = nil }
                    HStack(alignment: .top, spacing: Space.xl) {
                        stepsPanel(lecture)
                        sidePanel(lecture)
                            .frame(width: 300)
                    }
                }
                .padding(Space.xl)
                .frame(maxWidth: 980, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func stepsPanel(_ lecture: Lecture) -> some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(headline(lecture)).textStyle(.h1).foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(lecture.title + " · " + Format.duration(lecture.duration))
                    .textStyle(.body).foregroundStyle(Palette.muted)
            }
            if model.simulated.contains(.offline) {
                OfflineBanner()
            }
            Card(padding: Space.lg, elevated: true) {
                VStack(alignment: .leading, spacing: Space.md) {
                    ProgressSteps(steps: steps(lecture))
                    footer(lecture)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func footer(_ lecture: Lecture) -> some View {
        switch lecture.status {
        case .processing(_, let progress, let minutes):
            VStack(alignment: .leading, spacing: Space.sm) {
                ThinProgressBar(value: progress, height: 6)
                HStack {
                    Text(minutes == 1 ? "About 1 minute left" : "About \(minutes) minutes left")
                        .textStyle(.bodySemibold).foregroundStyle(Palette.ink)
                    Text("· \(Int(progress * 100))%").textStyle(.body).foregroundStyle(Palette.muted)
                    Spacer()
                    SecondaryButton("Cancel", size: .small) {
                        store.cancelProcessing(lecture.id)
                        model.openLectureID = nil
                    }
                }
            }
        case .failed(let step, let reason):
            VStack(alignment: .leading, spacing: Space.sm) {
                Banner("\(step.title) didn't finish", message: reason.message, kind: .error, systemImage: "exclamationmark.triangle")
                HStack {
                    Text(step == .cuttingReels ? "Your notes, captions and video are ready. Only the reels need a retry." : "Your original recording is safe.")
                        .textStyle(.small).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    SecondaryButton("Make basic notes", size: .small) { model.show("Making basic notes on your Mac…", kind: .info) }
                    PrimaryButton("Retry", systemImage: "arrow.clockwise", size: .small) { store.retry(lecture.id) }
                }
            }
        case .ready, .recorded:
            EmptyView()
        }
    }

    private func sidePanel(_ lecture: Lecture) -> some View {
        VStack(alignment: .leading, spacing: Space.md) {
            LectureThumbnail(topic: lecture.topic, showsPen: true)
                .aspectRatio(16 / 10, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.ink, lineWidth: Stroke.border))
            VStack(alignment: .leading, spacing: Space.xs) {
                Label {
                    Text("You can close this window").textStyle(.bodySemibold).foregroundStyle(Palette.ink)
                } icon: {
                    Image(systemName: "bell.badge").foregroundStyle(Palette.ink)
                }
                Text("Processing keeps going in the background. We'll send a notification when your notes and reels are ready.")
                    .textStyle(.small).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Space.md)
            .inkBordered(fill: Palette.surface, cornerRadius: Radius.card)
            VStack(alignment: .leading, spacing: Space.xs) {
                Label {
                    Text("Stays on your Mac").textStyle(.bodySemibold).foregroundStyle(Palette.ink)
                } icon: {
                    Image(systemName: "lock").foregroundStyle(Palette.ink)
                }
                Text("Transcription and reels run on this Mac. Only the transcript text is sent for AI notes, never your video or audio.")
                    .textStyle(.small).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Space.md)
            .inkBordered(fill: Palette.surface, cornerRadius: Radius.card)
        }
        .padding(.top, 76)
    }

    private func headline(_ lecture: Lecture) -> String {
        switch lecture.status {
        case .failed: "One step didn't finish"
        default: "Turning your class into notes and reels"
        }
    }

    private func steps(_ lecture: Lecture) -> [ProgressSteps.Step] {
        let minutes = Int(lecture.duration / 60)
        let details: [ProcessingStep: (active: String, done: String)] = [
            .transcribing: ("Transcribing \(minutes) min of Hinglish speech on your Mac", "\(max(minutes, 1)) min transcribed, fillers marked"),
            .findingBoard: ("Looking for moments when the pen stops and the board settles", "14 board moments found"),
            .writingNotes: (model.basicNotesOnly || store.account.isOut ? "Making basic notes on your Mac (free)" : "Using 1 AI lecture credit", "5 sections, 6 pages"),
            .cuttingReels: ("Picking 3 to 5 self-contained explanations", "4 reels ready"),
        ]
        return ProcessingStep.allCases.map { step in
            let state: ProgressSteps.StepState
            var detail: String?
            switch lecture.status {
            case .processing(let current, _, _):
                if step.rawValue < current.rawValue { state = .done; detail = details[step]?.done }
                else if step == current { state = .active; detail = details[step]?.active }
                else { state = .pending }
            case .failed(let failedStep, let reason):
                if step.rawValue < failedStep.rawValue { state = .done; detail = details[step]?.done }
                else if step == failedStep { state = .failed; detail = reason == .renderFailed ? "Reel 3 of 4 couldn't be rendered" : "Stopped" }
                else { state = .pending }
            case .recorded:
                state = .pending
            case .ready:
                state = .done
                detail = details[step]?.done
            }
            return ProgressSteps.Step(id: step.rawValue, title: step.title, detail: detail, state: state)
        }
    }
}

struct BackButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold))
                Text(title).textStyle(.smallSemibold)
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, Space.sm)
            .frame(height: 28)
            .inkBordered(fill: Palette.surface, cornerRadius: Radius.pill, lineWidth: 1.5)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("[", modifiers: .command)
        .accessibilityLabel("Back to \(title)")
    }
}
