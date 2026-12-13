import Capture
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

// MARK: - Card menu

/// The "⋯" button in the corner of a card.
struct CardMenu<Content: View>: View {
    let label: String
    let content: Content

    init(label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        Menu {
            content
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Palette.ink)
                .frame(width: 30, height: 30)
                .inkBordered(fill: Palette.surface, cornerRadius: Radius.pill, lineWidth: 1.5)
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(label)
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
    var movie: URL?
    var body: some View {
        if let movie {
            VideoThumbnail(url: movie)
        } else {
            BoardThumbnail(topic.sketch, showsPen: showsPen)
        }
    }
}

/// The vertical reel frame: the board zoomed in and cropped around where the pen was.
struct ReelFrame: View {
    let topic: BoardTopic
    let focus: Double

    var body: some View {
        ReelBoard(topic.sketch, focus: focus)
    }
}

// MARK: - Credit meter

struct CreditMeter: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore

    var body: some View {
        let account = store.account
        let plan = store.prices.plan(account.plan)
        let signedOut = model.usesRealAccount && !account.isSignedIn
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                Text("\(plan.name) plan").textStyle(.smallSemibold).foregroundStyle(Palette.ink)
                Spacer()
                Button(account.plan == .free ? "Upgrade" : "Plans") { model.showPlans() }
                    .buttonStyle(.inlineLink)
            }
            if signedOut {
                Text(unsignedLabel).textStyle(.caption).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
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
        }
        .padding(Space.sm)
        .inkBordered(fill: Palette.surface, cornerRadius: Radius.inner)
        .accessibilityElement(children: .contain)
    }

    private var unsignedLabel: String {
        if model.hasSession { return "Your plan can't be checked: the server isn't answering." }
        return model.hasServer ? "Sign in for 3 free AI lectures a month." : "Notes are made on your Mac."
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

/// The record shortcut with a Change button that listens for the new one.
struct ShortcutField: View {
    @EnvironmentObject var model: AppModel
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: Space.sm) {
            if model.isEditingShortcut {
                Text("Press the new shortcut, or Esc").textStyle(.small).foregroundStyle(Palette.muted)
                SecondaryButton("Cancel", size: .small) { finish() }
            } else {
                KeyboardShortcutHint(model.recordShortcut.symbols)
                SecondaryButton("Change", size: .small) { listen() }
            }
        }
        .onDisappear { finish() }
    }

    private func listen() {
        model.isEditingShortcut = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { finish(); return nil }   // Esc
            let shortcut = RecordShortcut(keyCode: UInt32(event.keyCode), modifiers: event.modifierFlags, keyLabel: Self.label(for: event))
            if shortcut.isValid && !shortcut.keyLabel.isEmpty {
                model.recordShortcut = shortcut
                finish()
            } else {
                model.show("Use ⌘, ⌥ or ⌃ together with a key.", kind: .info)
            }
            return nil
        }
    }

    private func finish() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        model.isEditingShortcut = false
    }

    private static func label(for event: NSEvent) -> String {
        let named: [UInt16: String] = [
            49: "Space", 36: "↩", 48: "⇥", 51: "⌫", 123: "←", 124: "→", 125: "↓", 126: "↑",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
            101: "F9", 109: "F10", 103: "F11", 111: "F12",
        ]
        if let name = named[event.keyCode] { return name }
        // The character on the key without ⌥ or ⌃ applied to it.
        return (event.characters(byApplyingModifiers: []) ?? "").uppercased()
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

// MARK: - Capture sources

/// The picture beside a display or window in the source list.
struct SourceThumbnail: View {
    let source: CaptureSourceInfo?

    var body: some View {
        if let image = source?.thumbnail {
            Image(decorative: image, scale: 1).resizable().scaledToFill()
        } else {
            BoardThumbnail(sketch)
        }
    }

    /// Board drawings stand in for the sample sources.
    private var sketch: BoardSketch {
        switch source?.id {
        case "sample:0": .recursionTree
        case "sample:1": .sqlJoin
        case "sample:2": .triangle
        default: .blank
        }
    }
}
