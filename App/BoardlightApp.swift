import Accounts
import Capture
import Combine
import DesignSystem
import Library
import NotesExport
import ReelPicker
import SwiftUI
import Transcription
import UI
import UserNotifications

struct BoardlightApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model: AppModel

    init() {
        // Claude is only asked when someone is signed in, and never when "Use basic notes only" is on.
        let accounts = AccountClient.live()
        let server: @Sendable () -> ServerAccess? = {
            UserDefaults.standard.bool(forKey: "basicNotesOnly") ? nil : accounts.access
        }
        let model = AppModel(engine: LiveRecordingEngine(), transcriber: WhisperService(), notes: NotesMaker(server: server),
                             reels: ReelMaker(server: server), accounts: accounts)
        _model = StateObject(wrappedValue: model)
        AppDelegate.sharedModel = model
    }

    var body: some Scene {
        Window("Boardlight", id: WindowID.library) {
            LibraryWindowRoot()
                .environmentObject(model)
                .environment(\.typeScale, model.typeScale)
                .preferredColorScheme(.light)
                .frame(minWidth: 1100, minHeight: 720)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 820)
        .commands { BoardlightCommands(model: model) }

        Window("Welcome to Boardlight", id: WindowID.onboarding) {
            OnboardingWindowRoot()
                .environmentObject(model)
                .environment(\.typeScale, model.typeScale)
                .preferredColorScheme(.light)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)

        Window("States", id: "states") {
            StatesGalleryView(store: model.store)
                .environmentObject(model)
                .windowBackground()
                .preferredColorScheme(.light)
                .frame(minWidth: 900, minHeight: 700)
        }

        MenuBarExtra {
            MenuBarRoot()
                .environmentObject(model)
                .preferredColorScheme(.light)
        } label: {
            MenuBarLabel().environmentObject(model)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(store: model.store)
                .environmentObject(model)
                .environment(\.typeScale, model.typeScale)
                .preferredColorScheme(.light)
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
            .onChange(of: model.attention) { _, _ in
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
    private var hotKey: GlobalHotKey?
    private var hotKeyObserver: AnyCancellable?
    private var finishedObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            guard let model = Self.sharedModel else { return }
            overlays = RecordingOverlayController(model: model)
            registerHotKey(for: model)
            model.notesReady = { title in
                Self.notify("Notes ready", "\(title): open Boardlight to read and export them.")
            }
            model.reelsReady = { title in
                Self.notify("Reels ready", "\(title): open Boardlight to watch them.")
            }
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

    /// Class folders, permissions and the plan may have changed while the user was elsewhere,
    /// for instance after paying in the browser.
    func applicationDidBecomeActive(_ notification: Notification) {
        MainActor.assumeIsolated {
            guard let model = Self.sharedModel else { return }
            model.refreshPermissions()
            if model.phase == .idle { model.reloadLibrary() }
            Task { @MainActor in
                await model.loadPrices()
                await model.refreshAccount()
            }
        }
    }

    /// The link in a sign-in email.
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated {
            guard let model = Self.sharedModel else { return }
            for url in urls { Task { @MainActor in await model.open(url) } }
        }
    }

    /// Quitting while recording saves the class first; an unfinished export is cleared away.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            guard let model = Self.sharedModel, model.hasUnfinishedWork else { return .terminateNow }
            Task { @MainActor in
                await model.finishBeforeQuitting()
                sender.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        }
    }

    @MainActor private func registerHotKey(for model: AppModel) {
        let hotKey = GlobalHotKey { model.toggleRecording() }
        self.hotKey = hotKey
        hotKeyObserver = model.$recordShortcut
            .combineLatest(model.$isEditingShortcut)
            .removeDuplicates { $0 == $1 }
            .sink { shortcut, editing in
                if !hotKey.register(editing ? nil : shortcut) {
                    model.show("Another app is using \(shortcut.display). Choose a different shortcut in Settings.", kind: .error)
                }
            }
    }

    /// "Processing continues in the background with a system notification when it finishes."
    static func notifyFinished(title: String) {
        notify("Notes and reels are ready", "\(title): your notes PDF and reels are waiting in Boardlight.")
    }

    static func notify(_ heading: String, _ body: String) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = heading
            content.body = body
            content.sound = .default
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
