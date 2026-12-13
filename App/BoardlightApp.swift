import DesignSystem
import Library
import SwiftUI
import UI
import UserNotifications

struct BoardlightApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model: AppModel

    init() {
        let model = AppModel()
        _model = StateObject(wrappedValue: model)
        AppDelegate.sharedModel = model
    }

    var body: some Scene {
        Window("Boardlight", id: WindowID.library) {
            LibraryWindowRoot()
                .environmentObject(model)
                .environment(\.typeScale, model.typeScale)
                .preferredColorScheme(model.appearance.colorScheme)
                .frame(minWidth: 1100, minHeight: 720)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 820)
        .commands { BoardlightCommands(model: model) }

        Window("Welcome to Boardlight", id: WindowID.onboarding) {
            OnboardingWindowRoot()
                .environmentObject(model)
                .environment(\.typeScale, model.typeScale)
                .preferredColorScheme(model.appearance.colorScheme)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)

        Window("States", id: "states") {
            StatesGalleryView(store: model.store)
                .environmentObject(model)
                .windowBackground()
                .preferredColorScheme(model.appearance.colorScheme)
                .frame(minWidth: 900, minHeight: 700)
        }

        MenuBarExtra {
            MenuBarRoot()
                .environmentObject(model)
                .preferredColorScheme(model.appearance.colorScheme)
        } label: {
            MenuBarLabel().environmentObject(model)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(store: model.store)
                .environmentObject(model)
                .environment(\.typeScale, model.typeScale)
                .preferredColorScheme(model.appearance.colorScheme)
                .frame(width: 860, height: 680)
        }
    }
}

enum WindowID {
    static let library = "library"
    static let onboarding = "onboarding"
}

/// Opens onboarding instead of the library on first launch.
struct LibraryWindowRoot: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        MainWindowView(store: model.store)
            .onAppear {
                if !model.onboardingComplete {
                    openWindow(id: WindowID.onboarding)
                    dismissWindow(id: WindowID.library)
                }
            }
    }
}

struct OnboardingWindowRoot: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        OnboardingView {
            openWindow(id: WindowID.library)
            dismissWindow(id: WindowID.onboarding)
        }
    }
}

struct MenuBarRoot: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        MenuBarPanel(
            openLibrary: {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: model.onboardingComplete ? WindowID.library : WindowID.onboarding)
            },
            openSettings: {
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            }
        )
    }
}

/// The status item icon. It stays alive for the whole session, so it also brings the library
/// forward when a recording stops (the HUD lives in AppKit and can't open SwiftUI windows).
struct MenuBarLabel: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: model.isRecordingActive ? "record.circle.fill" : "highlighter")
            .onChange(of: model.openLectureID) { _, id in
                guard id != nil, model.onboardingComplete else { return }
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: WindowID.library)
            }
            .onChange(of: model.lastRecordingFailed) { _, failed in
                guard failed else { return }
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: WindowID.library)
            }
            .accessibilityLabel(model.isRecordingActive ? "Boardlight, recording" : "Boardlight")
    }
}

// MARK: - App delegate

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    @MainActor static var sharedModel: AppModel?
    private var overlays: RecordingOverlayController?
    private var finishedObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            guard let model = Self.sharedModel else { return }
            overlays = RecordingOverlayController(model: model)
        }
        UNUserNotificationCenter.current().delegate = self
        finishedObserver = NotificationCenter.default.addObserver(forName: .lectureProcessingFinished, object: nil, queue: .main) { note in
            let id = note.object as? UUID
            MainActor.assumeIsolated {
                let title = id.flatMap { Self.sharedModel?.store.lecture($0)?.title } ?? "Your class"
                Self.notifyFinished(title: title)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// "Processing continues in the background with a system notification when it finishes."
    static func notifyFinished(title: String) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Notes and reels are ready"
            content.body = "\(title): your notes PDF and reels are waiting in Boardlight."
            content.sound = .default
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
