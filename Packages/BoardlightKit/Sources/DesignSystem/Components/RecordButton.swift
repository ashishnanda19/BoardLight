import SwiftUI

/// The large round orange record button. While recording it shows a stop square and a pulsing ring.
public struct RecordButton: View {
    let isRecording: Bool
    let diameter: CGFloat
    let action: () -> Void

    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(isRecording: Bool = false, diameter: CGFloat = Size.recordButtonLarge, action: @escaping () -> Void) {
        self.isRecording = isRecording
        self.diameter = diameter
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            ZStack {
                if isRecording {
                    Circle()
                        .stroke(Palette.accent, lineWidth: 3)
                        .frame(width: diameter, height: diameter)
                        .scaleEffect(pulse && !reduceMotion ? 1.32 : 1.0)
                        .opacity(pulse ? 0 : 0.8)
                }
                Circle()
                    .fill(Palette.accent)
                    .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Stroke.border))
                    .frame(width: diameter, height: diameter)
                    .hardShadow(cornerRadius: diameter / 2, interactive: true)
                if isRecording {
                    RoundedRectangle(cornerRadius: diameter * 0.06, style: .continuous)
                        .fill(Palette.onAccent)
                        .frame(width: diameter * 0.3, height: diameter * 0.3)
                } else {
                    Circle()
                        .fill(Palette.onAccent)
                        .frame(width: diameter * 0.3, height: diameter * 0.3)
                }
            }
            .frame(width: diameter * 1.4, height: diameter * 1.4)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isRecording ? "Stop recording" : "Start recording")
        .onAppear { startPulse() }
        .onChange(of: isRecording) { startPulse() }
    }

    private func startPulse() {
        pulse = false
        guard isRecording else { return }
        withAnimation(reduceMotion ? Motion.fade.repeatForever(autoreverses: true) : .easeOut(duration: 1.4).repeatForever(autoreverses: false)) {
            pulse = true
        }
    }
}

#Preview("RecordButton") {
    ThemePreview {
        HStack(spacing: Space.xl) {
            RecordButton {}
            RecordButton(isRecording: true) {}
            RecordButton(diameter: Size.recordButtonSmall) {}
        }
    }
}
