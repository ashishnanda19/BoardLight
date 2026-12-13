import DesignSystem
import Library
import SwiftUI

/// First launch: Welcome, Permissions, Your setup. 720 × 520.
public struct OnboardingView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onFinish: () -> Void

    public init(onFinish: @escaping () -> Void = {}) {
        self.onFinish = onFinish
    }

    public var body: some View {
        VStack(spacing: 0) {
            Group {
                switch model.onboardingStep {
                case 0: WelcomeStep()
                case 1: PermissionsStep()
                default: SetupStep()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            .id(model.onboardingStep)

            HStack(spacing: Space.md) {
                StepDots(current: model.onboardingStep, count: 3)
                Spacer()
                if model.onboardingStep > 0 {
                    SecondaryButton("Back") { go(model.onboardingStep - 1) }
                        .keyboardShortcut(.cancelAction)
                }
                PrimaryButton(model.onboardingStep == 2 ? "Start teaching" : "Continue") {
                    if model.onboardingStep == 2 {
                        model.onboardingComplete = true
                        onFinish()
                    } else {
                        go(model.onboardingStep + 1)
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, Space.xl)
            .padding(.vertical, Space.md)
            .background(Palette.surface)
            .overlay(alignment: .top) { Rectangle().fill(Palette.ink).frame(height: Stroke.border) }
        }
        .frame(width: Size.onboardingWindow.width, height: Size.onboardingWindow.height)
        .windowBackground()
    }

    private func go(_ step: Int) {
        withAnimation(Motion.layout(reduceMotion: reduceMotion)) { model.onboardingStep = step }
    }
}

private struct StepDots: View {
    let current: Int
    let count: Int
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i == current ? Palette.accent : (i < current ? Palette.ink : Palette.line))
                    .frame(width: i == current ? 24 : 8, height: 8)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(current + 1) of \(count)")
    }
}

struct WelcomeStep: View {
    @State private var word = 4
    private let timer = Timer.publish(every: 0.45, on: .main, in: .common).autoconnect()
    private let words = ["Base", "case", "ke", "bina", "recursion", "kabhi", "rukega", "nahi"]

    var body: some View {
        HStack(alignment: .center, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.lg) {
                Wordmark(size: 18)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Teach once.").textStyle(.display).foregroundStyle(Palette.ink)
                    HighlightedText("Light it up.", style: .display)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Teach once. Light it up.")
                .accessibilityAddTraits(.isHeader)
                Text("Record a class on your Mac. Boardlight turns it into study notes and short reels, with captions in Hinglish, हिंदी or English.")
                    .textStyle(.body)
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Space.xs) {
                    Image(systemName: "lock.shield").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
                    Text("Runs on your Mac. No telemetry, no account needed.").textStyle(.smallMedium).foregroundStyle(Palette.ink)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            ReelCard(duration: "0:38", captionWords: words, currentWord: word, titleCard: "Why base case?", isPlaying: true) {
                ReelFrame(topic: .recursion, focus: 0.62)
            }
            .frame(width: 210)
            .padding(.trailing, Space.xs)
            .onReceive(timer) { _ in word = (word + 1) % words.count }
            .accessibilityLabel("Sample reel with Hinglish captions")
        }
        .padding(.horizontal, Space.xxl)
        .padding(.vertical, Space.xl)
    }
}

struct PermissionsStep: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Three permissions, then you're ready").textStyle(.h2).foregroundStyle(Palette.ink)
                Text("macOS asks for each one once. You can change them any time in System Settings.")
                    .textStyle(.body).foregroundStyle(Palette.muted)
            }
            .padding(.bottom, Space.xs)
            PermissionRow(title: "Screen Recording", reason: "So Boardlight can record your board, slides or any app you teach in.", systemImage: "rectangle.dashed.badge.record", status: .granted) { openPrivacy("Privacy_ScreenCapture") }
            PermissionRow(title: "Microphone", reason: "So your voice becomes captions, notes and reels.", systemImage: "mic", status: .granted) { openPrivacy("Privacy_Microphone") }
            PermissionRow(title: "Input Monitoring", reason: "So Boardlight can follow your pen and zoom where you write. It never records which keys you press.", systemImage: "pencil.tip", status: .unknown) { openPrivacy("Privacy_ListenEvent") }
        }
        .padding(.horizontal, Space.xxl)
        .padding(.vertical, Space.xl)
    }
}

struct SetupStep: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Your setup").textStyle(.h2).foregroundStyle(Palette.ink)
                Text("Three quick choices. All of them can be changed later in Settings.")
                    .textStyle(.body).foregroundStyle(Palette.muted)
            }
            .padding(.bottom, Space.xs)
            VStack(spacing: 0) {
                SettingRow("Caption script", detail: "How captions and .srt files are written. Technical words stay in English.") {
                    ScriptToggle(selection: $model.defaultScript)
                }
                RowDivider()
                SettingRow("Save classes to", detail: "One folder per class: video, notes, reels and captions.") {
                    FolderPicker(path: $model.outputFolder)
                }
                RowDivider()
                SettingRow("Record shortcut", detail: "Start and stop from any app, even mid-sentence.") {
                    ShortcutField()
                }
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.xxs)
            .inkBordered(fill: Palette.surface, cornerRadius: Radius.card)
        }
        .padding(.horizontal, Space.xxl)
        .padding(.vertical, Space.xl)
    }
}

#Preview("Onboarding") {
    let model = AppModel(onboardingComplete: false)
    return ThemePreview(padding: 0) {
        OnboardingView().environmentObject(model)
    }
    .frame(width: 1440, height: 520)
}
