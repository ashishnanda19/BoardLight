import Combine
import DesignSystem
import Library
import SwiftUI

public enum SidebarItem: String, CaseIterable, Identifiable, Hashable {
    case library, notes, reels, settings, plans
    public var id: String { rawValue }

    var title: String {
        switch self {
        case .library: "Library"
        case .notes: "Notes"
        case .reels: "Reels"
        case .settings: "Settings"
        case .plans: "Plans"
        }
    }

    var systemImage: String {
        switch self {
        case .library: "books.vertical"
        case .notes: "doc.text"
        case .reels: "rectangle.portrait.on.rectangle.portrait"
        case .settings: "gearshape"
        case .plans: "sparkles"
        }
    }
}

public enum RecordingPhase: Equatable {
    case idle
    case countdown(Int)
    case recording
    case paused
}

/// States from SPEC 3.9 that the Debug menu can switch on, so every one can be seen with mock data.
public enum SimulatedState: String, CaseIterable, Identifiable, Hashable {
    case permissionMissing, recordingFailed, diskAlmostFull, offline, noWritingDetected
    public var id: String { rawValue }

    public var menuTitle: String {
        switch self {
        case .permissionMissing: "No screen recording permission"
        case .recordingFailed: "Recording failed"
        case .diskAlmostFull: "Disk almost full"
        case .offline: "Offline"
        case .noWritingDetected: "No writing detected"
        }
    }
}

public enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    public var id: String { rawValue }
    var title: String { rawValue.capitalized }
    public var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

public enum WhisperModel: String, CaseIterable, Identifiable {
    case small, medium, largeV3
    public var id: String { rawValue }
}

public enum SettingsTab: String, CaseIterable, Identifiable {
    case general, recording, captions, account, ai, transcription, about
    public var id: String { rawValue }
    var title: String {
        switch self {
        case .general: "General"
        case .recording: "Recording"
        case .captions: "Captions"
        case .account: "Account and plan"
        case .ai: "AI"
        case .transcription: "Transcription"
        case .about: "About"
        }
    }
    var systemImage: String {
        switch self {
        case .general: "gearshape"
        case .recording: "record.circle"
        case .captions: "captions.bubble"
        case .account: "person.crop.circle"
        case .ai: "sparkles"
        case .transcription: "waveform"
        case .about: "info.circle"
        }
    }
}

/// App-wide UI state for Milestone 1. Holds navigation, the fake recorder and user preferences.
@MainActor
public final class AppModel: ObservableObject {
    public let store: MockLectureStore

    // Navigation
    @Published public var sidebar: SidebarItem = .library
    @Published public var openLectureID: UUID?
    @Published public var detailTab: DetailTab = .notes
    @Published public var settingsTab: SettingsTab = .general
    @Published public var showUpgradeSheet = false
    @Published public var toast: ToastMessage?
    @Published public var showsEmptyLibrary = false

    // Onboarding
    @Published public var onboardingComplete: Bool {
        didSet { UserDefaults.standard.set(onboardingComplete, forKey: "onboardingComplete") }
    }
    @Published public var onboardingStep = 0

    // Recording (simulated)
    @Published public var phase: RecordingPhase = .idle
    @Published public var elapsed: TimeInterval = 0
    @Published public var lectureTitle = ""
    @Published public var selectedDisplay = 0
    @Published public var selectedMic = 0
    @Published public var micLevel: Double = 0.55
    @Published public var penActive = false
    @Published public var lastRecordingFailed = false

    // Preferences
    @Published public var defaultScript: CaptionScript = .hinglish
    @Published public var outputFolder = "~/Movies/Boardlight"
    @Published public var launchAtLogin = false
    @Published public var appearance: Appearance = .system
    @Published public var typeScale: Double = 1.0
    @Published public var countdownEnabled = true
    @Published public var webcamEnabled = false
    @Published public var speedUpFactor: Double = 2.0
    @Published public var captionSize: Double = 1.0
    @Published public var basicNotesOnly = false
    @Published public var whisperModel: WhisperModel = .medium
    @Published public var burnInCaptions = true

    // Debug
    @Published public var simulated: Set<SimulatedState> = []

    private var ticker: Timer?
    private var countdownTask: Task<Void, Never>?

    public init(store: MockLectureStore? = nil, onboardingComplete: Bool? = nil) {
        self.store = store ?? MockLectureStore()
        self.onboardingComplete = onboardingComplete ?? UserDefaults.standard.bool(forKey: "onboardingComplete")
    }

    public var visibleLectures: [Lecture] { showsEmptyLibrary ? [] : store.lectures }

    // MARK: Recording flow

    public var isRecordingActive: Bool { phase == .recording || phase == .paused }

    /// Record shortcut, menu bar button and library button all land here.
    public func toggleRecording() {
        switch phase {
        case .idle: startRecording()
        case .countdown: cancelCountdown()
        case .recording, .paused: stopRecording()
        }
    }

    public func startRecording() {
        guard phase == .idle else { return }
        if simulated.contains(.permissionMissing) {
            sidebar = .library
            openLectureID = nil
            toast = ToastMessage("Boardlight needs Screen Recording permission first.", kind: .error)
            return
        }
        elapsed = 0
        lastRecordingFailed = false
        guard countdownEnabled else { beginRecording(); return }
        countdownTask = Task { @MainActor in
            for n in stride(from: 3, through: 1, by: -1) {
                phase = .countdown(n)
                try? await Task.sleep(for: .milliseconds(850))
                if Task.isCancelled { return }
            }
            beginRecording()
        }
    }

    public func cancelCountdown() {
        countdownTask?.cancel()
        phase = .idle
    }

    private func beginRecording() {
        phase = .recording
        ticker?.invalidate()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func tick() {
        guard phase == .recording else { return }
        elapsed += 0.25
        micLevel = min(1, max(0.1, micLevel + Double.random(in: -0.18...0.18)))
        if Int(elapsed * 4) % 6 == 0 { penActive.toggle() }
        if simulated.contains(.recordingFailed), elapsed >= 3 {
            failRecording()
        }
    }

    public func togglePause() {
        switch phase {
        case .recording: phase = .paused
        case .paused: phase = .recording
        default: break
        }
    }

    /// Stops the fake recorder, adds a lecture to the library and opens its processing view.
    public func stopRecording() {
        guard isRecordingActive else { return }
        ticker?.invalidate()
        phase = .idle
        // Recordings in the demo are scaled up so a few seconds read like a real class.
        let duration = max(elapsed * 60, 45)
        let id = store.addRecordedLecture(title: lectureTitle, duration: duration)
        lectureTitle = ""
        showsEmptyLibrary = false
        sidebar = .library
        openLectureID = id
    }

    private func failRecording() {
        ticker?.invalidate()
        phase = .idle
        lastRecordingFailed = true
        sidebar = .library
        openLectureID = nil
    }

    // MARK: Navigation helpers

    public func open(_ lecture: Lecture, tab: DetailTab = .notes) {
        sidebar = .library
        detailTab = tab
        openLectureID = lecture.id
    }

    public func showPlans() {
        openLectureID = nil
        sidebar = .plans
    }

    /// Starting an AI job without credits shows the upgrade sheet instead of failing.
    public func requestAIJob(for lectureID: UUID) {
        if store.account.isOut {
            showUpgradeSheet = true
        } else {
            store.account.creditsLeft -= 1
            toast = ToastMessage("Regenerating notes with AI. 1 credit used.", kind: .info)
        }
    }

    public func show(_ message: String, kind: Toast.Kind = .success) {
        toast = ToastMessage(message, kind: kind)
    }
}

public enum DetailTab: String, CaseIterable, Identifiable {
    case notes, reels, video
    public var id: String { rawValue }
}

public struct ToastMessage: Identifiable, Equatable {
    public let id = UUID()
    public let text: String
    public let kind: Toast.Kind
    public init(_ text: String, kind: Toast.Kind) {
        self.text = text
        self.kind = kind
    }
    public static func == (a: ToastMessage, b: ToastMessage) -> Bool { a.id == b.id }
}
