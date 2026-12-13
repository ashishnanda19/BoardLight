import DesignSystem
import Library
import SwiftUI

/// The main window: custom sidebar (Library, Notes, Reels, Settings, credit meter) and content.
public struct MainWindowView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(store: LectureStore) {
        self.store = store
    }

    public var body: some View {
        Group {
            // A recording under way keeps its controls, whatever happens to the session.
            if model.requiresSignIn && model.phase == .idle {
                SignInScreen()
            } else {
                HStack(spacing: 0) {
                    Sidebar(store: store)
                        .frame(width: 232)
                    Rectangle().fill(Palette.ink).frame(width: Stroke.border)
                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .windowBackground()
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                Toast(toast.text, kind: toast.kind)
                    .padding(.bottom, Space.lg)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    .task(id: toast.id) {
                        try? await Task.sleep(for: .seconds(3))
                        withAnimation(Motion.layout(reduceMotion: reduceMotion)) { model.toast = nil }
                    }
            }
        }
        .animation(Motion.layout(reduceMotion: reduceMotion), value: model.toast)
        .sheet(isPresented: $model.showUpgradeSheet) {
            UpgradeSheet(store: store)
        }
        .confirmationDialog(model.pendingDelete.map { model.prompt(for: $0).title } ?? "",
                            isPresented: Binding(get: { model.pendingDelete != nil }, set: { if !$0 { model.pendingDelete = nil } }),
                            titleVisibility: .visible, presenting: model.pendingDelete) { request in
            Button(model.prompt(for: request).button, role: .destructive) { Task { await model.delete(request) } }
            Button("Cancel", role: .cancel) {}
        } message: { request in
            Text(model.prompt(for: request).message)
        }
    }

    @ViewBuilder private var content: some View {
        switch model.sidebar {
        case .library:
            if let id = model.openLectureID, let lecture = store.lecture(id) {
                if lecture.status == .recorded {
                    RecordedLectureView(store: store, lectureID: id).id(id)
                } else if lecture.status == .ready {
                    LectureDetailView(store: store, lectureID: id)
                } else {
                    ProcessingView(store: store, lectureID: id)
                }
            } else {
                LibraryView(store: store)
            }
        case .notes:
            if let id = model.openLectureID, let lecture = store.lecture(id), lecture.status == .recorded {
                RecordedLectureView(store: store, lectureID: id).id(id)
            } else if let id = model.openLectureID, store.lecture(id)?.status == .ready {
                LectureDetailView(store: store, lectureID: id)
            } else {
                NotesIndexView(store: store)
            }
        case .reels:
            if let id = model.openLectureID, let lecture = store.lecture(id), lecture.status == .recorded {
                RecordedLectureView(store: store, lectureID: id).id(id)
            } else {
                ReelsIndexView(store: store)
            }
        case .settings:
            SettingsView(store: store, embedded: true)
        case .plans:
            PlansView(store: store)
        }
    }
}

/// All the main window shows until somebody signs in.
private struct SignInScreen: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                Wordmark(size: 24)
                SignInPanel()
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Space.xl)
            .padding(.top, 96)
        }
    }
}

struct Sidebar: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Wordmark(size: 19)
                .padding(.leading, Space.xs)
                .padding(.bottom, Space.lg)
            ForEach([SidebarItem.library, .notes, .reels, .settings]) { item in
                SidebarButton(item: item, count: count(for: item), selected: model.sidebar == item) {
                    model.openLectureID = nil
                    model.sidebar = item
                }
            }
            Spacer()
            if model.phase == .saving {
                Text("Saving your class…").textStyle(.smallSemibold).foregroundStyle(Palette.muted)
                    .padding(.bottom, Space.xs)
            }
            if model.isRecordingActive {
                RecordingSidebarStatus()
                    .padding(.bottom, Space.xs)
            }
            AccountCard(store: store)
                .padding(.bottom, Space.xs)
            CreditMeter(store: store)
        }
        .padding(.horizontal, Space.md)
        .padding(.top, 52) // room for the traffic lights
        .padding(.bottom, Space.md)
        .background(Palette.surface)
    }

    private func count(for item: SidebarItem) -> Int? {
        switch item {
        case .library: model.visibleLectures.count
        case .notes: model.showsEmptyLibrary ? 0 : store.lecturesWithNotes.count
        case .reels: model.showsEmptyLibrary ? 0 : store.allReels.count
        default: nil
        }
    }
}

struct SidebarButton: View {
    let item: SidebarItem
    let count: Int?
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.sm) {
                Image(systemName: item.systemImage)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 20)
                Text(item.title).textStyle(selected ? .bodySemibold : .bodyMedium)
                Spacer()
                if let count, count > 0 {
                    Text("\(count)").textStyle(.captionSemibold).foregroundStyle(selected ? Palette.onHighlight : Palette.muted)
                }
            }
            .foregroundStyle(selected ? Palette.onHighlight : Palette.ink)
            .padding(.horizontal, Space.sm)
            .frame(height: 36)
            .background {
                if selected {
                    Capsule().fill(Palette.highlight)
                        .overlay(Capsule().strokeBorder(Palette.onHighlight, lineWidth: Stroke.border))
                } else if hovering {
                    Capsule().fill(Palette.background)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(item.title + (count.map { ", \($0)" } ?? ""))
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

/// Small "Recording 12:04" block shown in the sidebar while the fake recorder runs.
struct RecordingSidebarStatus: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        HStack(spacing: Space.xs) {
            Circle().fill(Palette.danger).frame(width: 8, height: 8)
            Text(model.phase == .paused ? "Paused" : "Recording").textStyle(.smallSemibold).foregroundStyle(Palette.ink)
            Text(Format.duration(model.elapsed)).textStyle(.small).monospacedDigit().foregroundStyle(Palette.muted)
            Spacer()
            Button("Stop") { model.stopRecording() }.buttonStyle(.inlineLink)
        }
        .padding(Space.sm)
        .inkBordered(fill: Palette.background, cornerRadius: Radius.inner, lineWidth: 1.5)
    }
}
