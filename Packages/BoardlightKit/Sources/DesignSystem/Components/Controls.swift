import SwiftUI

// MARK: - Segmented pills

/// A row of pill segments with an ink border; the selected one is yellow.
/// `ScriptToggle` (Hinglish | हिंदी | English) and the plan-period toggle are built on it.
public struct SegmentedPills<Value: Hashable>: View {
    public struct Option {
        public let value: Value
        public let title: String
        public let accessibilityLabel: String?
        public let devanagari: Bool
        public init(_ value: Value, title: String, accessibilityLabel: String? = nil, devanagari: Bool = false) {
            self.value = value
            self.title = title
            self.accessibilityLabel = accessibilityLabel
            self.devanagari = devanagari
        }
    }

    @Binding var selection: Value
    let options: [Option]
    let compact: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var namespace

    public init(selection: Binding<Value>, options: [Option], compact: Bool = false) {
        self._selection = selection
        self.options = options
        self.compact = compact
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let selected = option.value == selection
                Button {
                    withAnimation(Motion.layout(reduceMotion: reduceMotion)) { selection = option.value }
                } label: {
                    Text(option.title)
                        .textStyle(option.devanagari ? .devanagari : .smallSemibold)
                        .offset(y: option.devanagari ? 1.5 : 0)
                        .fixedSize()
                        .foregroundStyle(selected ? Palette.onHighlight : Palette.ink)
                        .padding(.horizontal, compact ? Space.sm : Space.md)
                        .frame(height: compact ? 26 : 30)
                        .background {
                            if selected {
                                Capsule().fill(Palette.highlight)
                                    .overlay(Capsule().strokeBorder(Palette.onHighlight, lineWidth: 1.5))
                                    .matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.accessibilityLabel ?? option.title)
                .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(3)
        .inkBordered(fill: Palette.surface, cornerRadius: Radius.pill)
        .fixedSize()
    }
}

// MARK: - Progress

/// The thin progress bar used on processing lecture cards and the credit meter.
public struct ThinProgressBar: View {
    let value: Double
    let tint: Color
    let height: CGFloat

    public init(value: Double, tint: Color = Palette.accent, height: CGFloat = Size.progressBarHeight) {
        self.value = value
        self.tint = tint
        self.height = height
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.line)
                Capsule().fill(tint)
                    .frame(width: max(height, geo.size.width * min(max(value, 0), 1)))
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityValue("\(Int((value * 100).rounded())) percent")
    }
}

/// Processing steps that tick off one by one.
public struct ProgressSteps: View {
    public enum StepState: Sendable { case done, active, pending, failed }
    public struct Step: Identifiable, Sendable {
        public let id: Int
        public let title: String
        public let detail: String?
        public let state: StepState
        public init(id: Int, title: String, detail: String? = nil, state: StepState) {
            self.id = id
            self.title = title
            self.detail = detail
            self.state = state
        }
    }

    let steps: [Step]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(steps: [Step]) { self.steps = steps }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                HStack(alignment: .top, spacing: Space.md) {
                    VStack(spacing: 0) {
                        StepMarker(state: step.state, number: index + 1)
                        if index < steps.count - 1 {
                            Rectangle()
                                .fill(step.state == .done ? Palette.ink : Palette.line)
                                .frame(width: 2)
                                .frame(minHeight: 22, maxHeight: .infinity)
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title)
                            .textStyle(step.state == .active ? .bodySemibold : .bodyMedium)
                            .foregroundStyle(step.state == .pending ? Palette.muted : Palette.ink)
                        if let detail = step.detail {
                            Text(detail).textStyle(.small).foregroundStyle(step.state == .failed ? Palette.danger : Palette.muted)
                        }
                    }
                    .padding(.top, 5)
                    .padding(.bottom, Space.md)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Step \(index + 1): \(step.title), \(Self.spoken(step.state))")
            }
        }
        .animation(Motion.layout(reduceMotion: reduceMotion), value: steps.map(\.state))
    }

    static func spoken(_ state: StepState) -> String {
        switch state {
        case .done: "done"
        case .active: "in progress"
        case .pending: "waiting"
        case .failed: "failed"
        }
    }
}

private struct StepMarker: View {
    let state: ProgressSteps.StepState
    let number: Int
    @State private var spin = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch state {
            case .done:
                Circle().fill(Palette.success)
                    .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Stroke.border))
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(Palette.onAccent)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.3).combined(with: .opacity))
            case .active:
                Circle().fill(Palette.surface)
                    .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Stroke.border))
                Circle()
                    .trim(from: 0, to: 0.28)
                    .stroke(Palette.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .padding(5)
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    .onAppear {
                        guard !reduceMotion else { return }
                        withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) { spin = true }
                    }
            case .pending:
                Circle().fill(Palette.surface)
                    .overlay(Circle().strokeBorder(Palette.line, lineWidth: Stroke.border))
                Text("\(number)").textStyle(.captionSemibold).foregroundStyle(Palette.muted)
            case .failed:
                Circle().fill(Palette.surface)
                    .overlay(Circle().strokeBorder(Palette.danger, lineWidth: Stroke.border))
                Image(systemName: "exclamationmark")
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(Palette.danger)
            }
        }
        .frame(width: 28, height: 28)
    }
}

// MARK: - Text field

/// Inputs: surface fill, 2 pt ink border, 12 pt corners.
public struct InkTextFieldStyle: TextFieldStyle {
    public init() {}
    public func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .textFieldStyle(.plain)
            .textStyle(.body)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, Space.sm)
            .frame(height: 36)
            .inkBordered(fill: Palette.surface, cornerRadius: Radius.inner)
    }
}

public extension TextFieldStyle where Self == InkTextFieldStyle {
    static var ink: InkTextFieldStyle { InkTextFieldStyle() }
}

// MARK: - Toggle

/// A switch in the app's colours: ink border, orange when on.
public struct InkToggleStyle: ToggleStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        InkToggleBody(configuration: configuration)
    }

    private struct InkToggleBody: View {
        let configuration: Configuration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        var body: some View {
            Button {
                withAnimation(Motion.layout(reduceMotion: reduceMotion)) { configuration.isOn.toggle() }
            } label: {
                HStack(spacing: Space.sm) {
                    configuration.label
                    Spacer(minLength: 0)
                    ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                        Capsule().fill(configuration.isOn ? Palette.accent : Palette.line)
                            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Stroke.border))
                        Circle().fill(configuration.isOn ? Palette.onAccent : Palette.surface)
                            .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Stroke.border))
                            .padding(4)
                    }
                    .frame(width: 44, height: 26)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(configuration.isOn ? "On" : "Off")
        }
    }
}

public extension ToggleStyle where Self == InkToggleStyle {
    static var ink: InkToggleStyle { InkToggleStyle() }
}

/// A bare switch for settings rows, where the row already shows the title.
public struct InkSwitch: View {
    @Binding var isOn: Bool
    let label: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(isOn: Binding<Bool>, label: String) {
        self._isOn = isOn
        self.label = label
    }

    public var body: some View {
        Button {
            withAnimation(Motion.layout(reduceMotion: reduceMotion)) { isOn.toggle() }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule().fill(isOn ? Palette.accent : Palette.line)
                    .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Stroke.border))
                Circle().fill(isOn ? Palette.onAccent : Palette.surface)
                    .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Stroke.border))
                    .padding(4)
            }
            .frame(width: 44, height: 26)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

// MARK: - Level meter

/// Live microphone level, 0...1, as a row of bars.
public struct LevelMeter: View {
    let level: Double
    let bars: Int
    public init(level: Double, bars: Int = 16) {
        self.level = level
        self.bars = bars
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<bars, id: \.self) { i in
                let lit = Double(i) / Double(bars) < level
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(lit ? (Double(i) / Double(bars) > 0.82 ? Palette.danger : Palette.success) : Palette.line)
                    .frame(width: 5)
            }
        }
        .frame(height: 12)
        .accessibilityElement()
        .accessibilityLabel("Microphone level")
        .accessibilityValue("\(Int(level * 100)) percent")
    }
}

#Preview("Controls") {
    struct Demo: View {
        @State var script = 0
        @State var on = true
        var body: some View {
            VStack(alignment: .leading, spacing: Space.lg) {
                SegmentedPills(selection: $script, options: [
                    .init(0, title: "Hinglish"), .init(1, title: "हिंदी", accessibilityLabel: "Hindi", devanagari: true), .init(2, title: "English"),
                ])
                ThinProgressBar(value: 0.42).frame(width: 240)
                ProgressSteps(steps: [
                    .init(id: 0, title: "Listening to your class", state: .done),
                    .init(id: 1, title: "Finding the board moments", detail: "14 snapshots so far", state: .active),
                    .init(id: 2, title: "Writing your notes", state: .pending),
                ])
                TextField("Lecture title", text: .constant("")).textFieldStyle(.ink).frame(width: 260)
                Toggle("Cut fillers and long pauses", isOn: $on).toggleStyle(.ink).textStyle(.body).frame(width: 300)
                LevelMeter(level: 0.6)
            }
        }
    }
    return ThemePreview { Demo() }
}
