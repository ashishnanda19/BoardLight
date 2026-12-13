import DesignSystem
import Library
import SwiftUI

/// The floating recording pill: red dot, timer, pen activity, pause, stop.
/// Hosted in an always-on-top panel that is excluded from capture (see the app target).
public struct RecordingHUD: View {
    @EnvironmentObject var model: AppModel
    @State private var blink = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init() {}

    public var body: some View {
        HStack(spacing: Space.sm) {
            Circle()
                .fill(model.phase == .paused ? Palette.muted : Palette.danger)
                .frame(width: 10, height: 10)
                .opacity(model.phase == .recording && blink ? 0.35 : 1)
                .accessibilityHidden(true)
            Text(Format.duration(model.elapsed))
                .font(.bl(.interSemiBold, size: 15)).monospacedDigit()
                .foregroundStyle(Palette.ink)
                .frame(minWidth: 46, alignment: .leading)
                .accessibilityLabel(model.phase == .paused ? "Paused at \(Format.duration(model.elapsed))" : "Recording, \(Format.duration(model.elapsed))")
            PenActivity(active: model.penActive && model.phase == .recording)
            Rectangle().fill(Palette.line).frame(width: 1.5, height: 22)
            IconButton(model.phase == .paused ? "play.fill" : "pause.fill", label: model.phase == .paused ? "Resume" : "Pause", bordered: false, size: 30) { model.togglePause() }
            Button { model.stopRecording() } label: {
                RoundedRectangle(cornerRadius: 3).fill(Palette.onAccent).frame(width: 10, height: 10)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Palette.accent))
                    .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Stroke.border))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stop recording")
            .help("Stop (\(model.recordShortcut.display))")
        }
        .padding(.leading, Space.md)
        .padding(.trailing, Space.xs)
        .frame(height: 48)
        .inkBordered(fill: Palette.surface, cornerRadius: Radius.pill)
        .hardShadow(cornerRadius: Radius.pill)
        .padding(.trailing, 6)
        .padding(.bottom, 6)
        .fixedSize()
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { blink = true }
        }
    }
}

/// Little pen icon with three bars that light up while the pen is writing.
struct PenActivity: View {
    let active: Bool
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "pencil.tip").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<3, id: \.self) { i in
                    Capsule()
                        .fill(active ? Palette.accent : Palette.line)
                        .frame(width: 3, height: active ? CGFloat([8, 13, 10][i]) : 5)
                }
            }
            .frame(height: 14, alignment: .bottom)
            .animation(Motion.spring, value: active)
        }
        .accessibilityElement()
        .accessibilityLabel(active ? "Pen is writing" : "Pen is idle")
    }
}

/// 3-2-1 before recording, with big Bricolage numerals in accent.
public struct CountdownOverlay: View {
    let number: Int
    let cancel: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(number: Int, cancel: @escaping () -> Void) {
        self.number = number
        self.cancel = cancel
    }

    public var body: some View {
        ZStack {
            Palette.captionOutline.opacity(0.45).ignoresSafeArea()
            VStack(spacing: Space.lg) {
                ZStack {
                    Circle()
                        .fill(Palette.surface)
                        .overlay(Circle().strokeBorder(Palette.ink, lineWidth: 3))
                        .frame(width: 260, height: 260)
                        .background(Circle().fill(Palette.ink).offset(x: 8, y: 8))
                    Text("\(number)")
                        .font(.bl(.bricolageExtraBold, size: 180))
                        .tracking(-6)
                        .foregroundStyle(Palette.accent)
                        .id(number)
                        .transition(reduceMotion ? .opacity : .scale(scale: 1.4).combined(with: .opacity))
                }
                VStack(spacing: Space.xs) {
                    Text("Recording starts in \(number)…").textStyle(.h3).foregroundStyle(Palette.ink)
                    HStack(spacing: Space.xs) {
                        KeyboardShortcutHint(["esc"], label: "Press")
                        Text("to cancel").textStyle(.small).foregroundStyle(Palette.muted)
                    }
                }
                .padding(.horizontal, Space.lg)
                .padding(.vertical, Space.sm)
                .inkBordered(fill: Palette.surface, cornerRadius: Radius.card)
            }
            .animation(reduceMotion ? Motion.fade : .spring(response: 0.35, dampingFraction: 0.6), value: number)
        }
        .onExitCommand(perform: cancel)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Recording starts in \(number). Press Escape to cancel.")
    }
}

#Preview("HUD") {
    ThemePreview {
        RecordingHUD().environmentObject({
            let m = AppModel(onboardingComplete: true)
            m.phase = .recording
            m.elapsed = 724
            m.penActive = true
            return m
        }())
    }
    .frame(width: 720, height: 120)
}

#Preview("Countdown") {
    ThemePreview(padding: 0) {
        CountdownOverlay(number: 3) {}
    }
    .frame(width: 1200, height: 560)
}
