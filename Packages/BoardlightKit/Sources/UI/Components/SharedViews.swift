import DesignSystem
import Library
import SwiftUI

// MARK: - Script toggle

/// Hinglish | हिंदी | English.
public struct ScriptToggle: View {
    @Binding var selection: CaptionScript
    let compact: Bool

    public init(selection: Binding<CaptionScript>, compact: Bool = false) {
        self._selection = selection
        self.compact = compact
    }

    public var body: some View {
        SegmentedPills(selection: $selection, options: CaptionScript.allCases.map {
            .init($0, title: $0.toggleTitle, accessibilityLabel: "Captions in \($0.spokenName)", devanagari: $0 == .hindi)
        }, compact: compact)
        .accessibilityLabel("Caption script")
    }
}

// MARK: - Thumbnails

extension BoardTopic {
    var sketch: BoardSketch {
        switch self {
        case .recursion: .recursionTree
        case .physics: .forceDiagram
        case .sql: .sqlJoin
        case .trigonometry: .triangle
        case .complexity: .graphCurve
        case .chemistry: .chemistry
        case .empty: .blank
        }
    }
}

struct LectureThumbnail: View {
    let topic: BoardTopic
    var showsPen = false
    var body: some View { BoardThumbnail(topic.sketch, showsPen: showsPen) }
}

/// The vertical reel frame: the board zoomed in and cropped around where the pen was.
struct ReelFrame: View {
    let topic: BoardTopic
    let focus: Double

    var body: some View {
        GeometryReader { geo in
            let boardWidth = geo.size.height * 1.6
            BoardThumbnail(topic.sketch)
                .frame(width: boardWidth, height: geo.size.height)
                .offset(x: -(boardWidth - geo.size.width) * focus)
        }
        .clipped()
    }
}

// MARK: - Credit meter

struct CreditMeter: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: MockLectureStore

    var body: some View {
        let account = store.account
        let plan = store.prices.plan(account.plan)
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                Text("\(plan.name) plan").textStyle(.smallSemibold).foregroundStyle(Palette.ink)
                Spacer()
                Button(account.plan == .free ? "Upgrade" : "Plans") { model.showPlans() }
                    .buttonStyle(.inlineLink)
            }
            Text(label(plan: plan))
                .textStyle(.caption)
                .foregroundStyle(Palette.muted)
            HStack(spacing: Space.xs) {
                Text("\(account.creditsLeft) of \(account.creditsTotal)")
                    .textStyle(.smallSemibold)
                    .foregroundStyle(account.isLow ? Palette.danger : Palette.ink)
                    .fixedSize()
                ThinProgressBar(value: Double(account.creditsLeft) / Double(max(account.creditsTotal, 1)), tint: account.isLow ? Palette.danger : Palette.accent)
            }
        }
        .padding(Space.sm)
        .inkBordered(fill: Palette.surface, cornerRadius: Radius.inner)
        .accessibilityElement(children: .combine)
    }

    private func label(plan: PlanConfig) -> String {
        plan.creditsPeriod == .month ? "AI lectures left this month:" : "AI lectures left:"
    }
}

// MARK: - Tabs

/// Text tabs with an orange bar under the selected one (lecture detail, settings).
struct UnderlineTabs<Value: Hashable>: View {
    @Binding var selection: Value
    let items: [(value: Value, title: String, badge: String?)]
    @Namespace private var ns
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Space.lg) {
            ForEach(items, id: \.value) { item in
                let selected = item.value == selection
                Button {
                    withAnimation(Motion.layout(reduceMotion: reduceMotion)) { selection = item.value }
                } label: {
                    VStack(spacing: Space.xs) {
                        HStack(spacing: 6) {
                            Text(item.title)
                                .textStyle(selected ? .bodySemibold : .bodyMedium)
                                .foregroundStyle(selected ? Palette.ink : Palette.muted)
                            if let badge = item.badge {
                                Text(badge)
                                    .fixedSize()
                                    .textStyle(.captionSemibold)
                                    .foregroundStyle(selected ? Palette.onHighlight : Palette.ink)
                                    .padding(.horizontal, 6)
                                    .frame(minWidth: 20, minHeight: 18)
                                    .background(Capsule().fill(selected ? Palette.highlight : Palette.line))
                            }
                        }
                        ZStack {
                            Capsule().fill(Color.clear).frame(height: 3)
                            if selected {
                                Capsule().fill(Palette.accent).frame(height: 3)
                                    .matchedGeometryEffect(id: "tab", in: ns)
                            }
                        }
                    }
                    .fixedSize()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
            }
        }
    }
}

// MARK: - Settings-style rows

struct SettingRow<Control: View>: View {
    let title: String
    let detail: String?
    let control: Control

    init(_ title: String, detail: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control()
    }

    var body: some View {
        HStack(alignment: .center, spacing: Space.lg) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textStyle(.bodyMedium).foregroundStyle(Palette.ink)
                if let detail {
                    Text(detail).textStyle(.small).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: Space.md)
            control
        }
        .padding(.vertical, Space.sm)
        .accessibilityElement(children: .contain)
    }
}

struct RowDivider: View {
    var body: some View { Rectangle().fill(Palette.line).frame(height: 1) }
}

/// Folder path shown as a pill with a "Choose…" button.
struct FolderPicker: View {
    @Binding var path: String
    var body: some View {
        HStack(spacing: Space.xs) {
            HStack(spacing: 6) {
                Image(systemName: "folder.fill").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink)
                Text(path).textStyle(.smallMedium).foregroundStyle(Palette.ink).lineLimit(1).fixedSize()
            }
            .padding(.horizontal, Space.sm)
            .frame(height: 30)
            .inkBordered(fill: Palette.background, cornerRadius: Radius.pill, lineWidth: 1.5)
            SecondaryButton("Choose…", size: .small) {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = false
                panel.canCreateDirectories = true
                panel.prompt = "Use this folder"
                if panel.runModal() == .OK, let url = panel.url {
                    path = (url.path as NSString).abbreviatingWithTildeInPath
                }
            }
        }
    }
}

/// The ⌥⌘R shortcut with a Change button (recording the new shortcut lands in Milestone 3).
struct ShortcutField: View {
    var body: some View {
        HStack(spacing: Space.sm) {
            KeyboardShortcutHint(["⌥", "⌘", "R"])
            SecondaryButton("Change", size: .small) {}
        }
    }
}

/// A Menu styled as an ink-bordered pill.
struct PillMenu<Content: View>: View {
    let title: String
    let systemImage: String?
    let fill: Bool
    let content: Content

    init(_ title: String, systemImage: String? = nil, fill: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.fill = fill
        self.content = content()
    }

    var body: some View {
        Menu {
            content
        } label: {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 11, weight: .semibold))
                }
                Text(title).textStyle(.smallSemibold).lineLimit(1)
                if fill { Spacer(minLength: 0) }
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            }
            .frame(maxWidth: fill ? .infinity : nil)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, Space.sm)
            .frame(height: 30)
            .inkBordered(fill: Palette.surface, cornerRadius: Radius.pill)
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize(horizontal: !fill, vertical: true)
    }
}

// MARK: - Mock capture sources

struct CaptureSource: Identifiable, Hashable {
    let id: Int
    let name: String
    let detail: String
    let topic: BoardTopic
    let isWindow: Bool

    static let all: [CaptureSource] = [
        CaptureSource(id: 0, name: "Built-in Retina Display", detail: "3024 × 1964", topic: .recursion, isWindow: false),
        CaptureSource(id: 1, name: "LG UltraFine", detail: "3840 × 2160", topic: .sql, isWindow: false),
        CaptureSource(id: 2, name: "Excalidraw", detail: "Safari window", topic: .trigonometry, isWindow: true),
    ]
}

let microphones = ["MacBook Pro Microphone", "Boya BY-M1 (USB)", "AirPods Pro"]
