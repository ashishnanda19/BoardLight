import Accounts
import AppKit
import Capture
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
    /// Asking for access or waiting for the recorder to start.
    case starting
    case recording
    case paused
    /// Finishing the video file.
    case saving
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

public enum WhisperModel: String, CaseIterable, Identifiable {
    case small, largeV3
    public var id: String { rawValue }

    /// The model's name in the WhisperKit repository.
    public var repositoryName: String {
        switch self {
        case .small: "openai_whisper-small"
        case .largeV3: "openai_whisper-large-v3-v20240930_626MB"
        }
    }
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

/// App-wide UI state: navigation, the recorder and user preferences.
///
/// With a `RecordingEngine` it records for real and shows the class folders on disk. Without one
/// (screenshots, previews) the recorder and library are simulated.
@MainActor
public final class AppModel: ObservableObject {
    public let store: LectureStore
    let engine: (any RecordingEngine)?
    let environment: CaptureEnvironment
    let defaults: UserDefaults
    public var isLive: Bool { engine != nil }

    // Navigation
    @Published public var sidebar: SidebarItem = .library
    @Published public var openLectureID: UUID?
    @Published public var detailTab: DetailTab = .notes
    @Published public var settingsTab: SettingsTab = .general
    @Published public var showUpgradeSheet = false
    /// The class the upgrade sheet was raised for, so it can offer basic notes for it.
    public var upgradeLecture: UUID?

    // Account
    let accounts: AccountClient?
    @Published public var signIn: SignInState = .idle
    var basicOnlyJobs: Set<UUID> = []
    /// Set by tests; the app opens payment pages in the browser.
    var openPage: (URL) -> Void = { NSWorkspace.shared.open($0) }
    @Published public var toast: ToastMessage?
    /// Waiting for the user to confirm.
    @Published public var pendingDelete: DeleteRequest?
    /// Set by tests, so they don't fill the real Trash.
    var moveToTrash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    @Published public var showsEmptyLibrary = false

    // Onboarding
    @Published public var onboardingComplete: Bool {
        didSet { defaults.set(onboardingComplete, forKey: "onboardingComplete") }
    }
    @Published public var onboardingStep = 0

    // Recording
    @Published public var phase: RecordingPhase = .idle
    @Published public var elapsed: TimeInterval = 0
    @Published public var lectureTitle = ""
    @Published public var sources: [CaptureSourceInfo] = CaptureEnvironment.sampleSources
    @Published public var microphones: [MicrophoneInfo] = CaptureEnvironment.sampleMicrophones
    @Published public var selectedSourceID: String? { didSet { persist(selectedSourceID, "sourceID") } }
    @Published public var selectedMicID: String? { didSet { persist(selectedMicID, "microphoneID") } }
    @Published public var micLevel: Double = 0.55
    @Published public var penActive = false
    @Published public var permissions: [CapturePermission: PermissionState] = CaptureEnvironment.samplePermissions
    /// Shows the banner with `failureTitle` and `failureMessage`.
    @Published public var lastRecordingFailed = false
    @Published public var failureTitle = "Recording stopped unexpectedly"
    @Published public var failureMessage = "The screen you were recording was disconnected. We saved everything up to that moment."
    @Published public var freeDiskBytes: Int64 = 3_200_000_000

    // Preferences
    @Published public var defaultScript: CaptionScript = .hinglish { didSet { persist(defaultScript.rawValue, "captionScript") } }
    @Published public var outputFolder = "~/Movies/Boardlight" {
        didSet {
            persist(outputFolder, "outputFolder")
            if outputFolder != oldValue { reloadLibrary() }
        }
    }
    @Published public var launchAtLogin = false
    @Published public var typeScale: Double = 1.0
    @Published public var countdownEnabled = true { didSet { persist(countdownEnabled, "countdown") } }
    @Published public var webcamEnabled = false {
        didSet {
            persist(webcamEnabled, "webcam")
            if webcamEnabled && !oldValue { askForCamera() }
        }
    }
    @Published public var recordShortcut = RecordShortcut.standard {
        didSet { persist(try? JSONEncoder().encode(recordShortcut), "recordShortcut") }
    }
    /// True while the user is typing a new shortcut, so the old one doesn't start a recording.
    @Published public var isEditingShortcut = false
    @Published public var speedUpFactor: Double = 2.0 { didSet { persist(speedUpFactor, "speedUpFactor") } }
    @Published public var captionSize: Double = 1.0 { didSet { persist(captionSize, "captionSize") } }
    @Published public var basicNotesOnly = false { didSet { persist(basicNotesOnly, "basicNotesOnly") } }
    @Published public var whisperModel: WhisperModel = .largeV3 { didSet { persist(whisperModel.rawValue, "whisperModel") } }
    @Published public var burnInCaptions = true { didSet { persist(burnInCaptions, "burnInCaptions") } }
    @Published public var cutFillers = true { didSet { persist(cutFillers, "cutFillers") } }

    // Debug
    @Published public var simulated: Set<SimulatedState> = []
    @Published public var showsSampleData = false {
        didSet {
            openLectureID = nil
            if showsSampleData {
                store.showSampleData()
            } else {
                reloadLibrary()
                Task { await refreshAccount() }
            }
        }
    }

    /// Goes up when the library window should come forward, e.g. a recording couldn't start.
    @Published public var attention = 0

    /// Set by the app: puts the webcam bubble on screen and returns its window.
    public var showWebcam: (() async -> CGWindowID?)?

    // Transcription
    let transcriber: (any TranscriptionService)?
    @Published public var jobs: [UUID: TranscriptionJob] = [:]
    var jobQueue: [UUID] = []
    var runningJob: (id: UUID, task: Task<Void, Never>)?
    /// Set by the app: posts a system notification.
    public var transcriptReady: ((String) -> Void)?
    let notesService: (any NotesService)?
    public var notesReady: ((String) -> Void)?
    let reelService: (any ReelService)?
    public var reelsReady: ((String) -> Void)?
    @Published public var export: ExportJob?
    var exportTask: Task<Void, Never>?
    /// Shows exported files in Finder.
    public var revealFiles: (([URL]) -> Void)? = { NSWorkspace.shared.activateFileViewerSelecting($0) }

    var ticker: Timer?
    var startTask: Task<Void, Never>?
    var saveTask: Task<Void, Never>?
    var recordingFolder: URL?
    let levelMonitor = MicrophoneLevelMonitor()
    var panelTimer: Timer?
    var lastToggle = Date.distantPast

    public init(store: LectureStore? = nil, onboardingComplete: Bool? = nil, engine: (any RecordingEngine)? = nil,
                transcriber: (any TranscriptionService)? = nil, notes: (any NotesService)? = nil,
                reels: (any ReelService)? = nil, accounts: AccountClient? = nil,
                environment: CaptureEnvironment = .live, defaults: UserDefaults = .standard) {
        self.store = store ?? LectureStore(lectures: engine == nil ? nil : [])
        self.engine = engine
        self.transcriber = transcriber
        self.notesService = notes
        self.reelService = reels
        self.accounts = accounts
        self.environment = environment
        self.defaults = defaults
        self.onboardingComplete = onboardingComplete ?? defaults.bool(forKey: "onboardingComplete")
        if engine == nil {
            selectedSourceID = sources.first?.id
            selectedMicID = microphones.first?.id
        } else {
            connectRecorder()
        }
    }

    private func persist(_ value: Any?, _ key: String) {
        if isLive { defaults.set(value, forKey: key) }
    }

    /// The introduction before the sign-in screen has been seen since the app started.
    @Published var introShown = false

    public var visibleLectures: [Lecture] { showsEmptyLibrary ? [] : store.lectures }

    // MARK: Recording flow

    public var isRecordingActive: Bool { phase == .recording || phase == .paused }

    public var currentSource: CaptureSourceInfo? {
        sources.first { $0.id == selectedSourceID } ?? sources.first
    }

    public var currentMicrophone: MicrophoneInfo? {
        microphones.first { $0.id == selectedMicID }
            ?? microphones.first { $0.id == environment.defaultMicrophoneID() }
            ?? microphones.first
    }

    /// Record shortcut, menu bar button and library button all land here.
    public func toggleRecording() {
        // The global shortcut and the menu command can both report one key press.
        let now = Date()
        guard now.timeIntervalSince(lastToggle) > 0.4 else { return }
        lastToggle = now
        switch phase {
        case .idle: startRecording()
        case .countdown: cancelCountdown()
        case .recording, .paused: stopRecording()
        case .starting, .saving: break
        }
    }

    public func startRecording() {
        guard phase == .idle else { return }
        if requiresSignIn {
            showAccount()
            show("Sign in to record a class.", kind: .info)
            return
        }
        if simulated.contains(.permissionMissing) {
            refuseForScreenPermission()
            return
        }
        elapsed = 0
        lastRecordingFailed = false
        guard isLive else {
            guard countdownEnabled else { beginSimulatedRecording(); return }
            startTask = Task { @MainActor in
                guard await countDown() else { return }
                beginSimulatedRecording()
            }
            return
        }
        phase = .starting
        startTask = Task { @MainActor in
            guard await prepareToRecord() else { phase = .idle; return }
            if countdownEnabled {
                guard await countDown() else { return }
            }
            await beginLiveRecording()
        }
    }

    public func cancelCountdown() {
        startTask?.cancel()
        phase = .idle
    }

    private func countDown() async -> Bool {
        for n in stride(from: 3, through: 1, by: -1) {
            if Task.isCancelled { return false }
            phase = .countdown(n)
            try? await Task.sleep(for: .milliseconds(850))
        }
        return !Task.isCancelled
    }

    public func togglePause() {
        switch phase {
        case .recording:
            phase = .paused
            engine?.pause()
        case .paused:
            phase = .recording
            engine?.resume()
        default: break
        }
    }

    public func stopRecording() {
        guard isRecordingActive else { return }
        ticker?.invalidate()
        if isLive {
            phase = .saving
            saveTask = Task { @MainActor in await finishLiveRecording() }
        } else {
            finishSimulatedRecording()
        }
    }

    func refuseForScreenPermission() {
        sidebar = .library
        openLectureID = nil
        toast = ToastMessage("Boardlight needs Screen Recording permission first.", kind: .error)
        attention += 1
    }

    func startTicker(every interval: TimeInterval, _ tick: @escaping @MainActor (AppModel) -> Void) {
        ticker?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self { tick(self) }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    // MARK: Simulated recorder (screenshots and previews)

    private func beginSimulatedRecording() {
        phase = .recording
        startTicker(every: 0.25) { model in
            guard model.phase == .recording else { return }
            model.elapsed += 0.25
            model.micLevel = min(1, max(0.1, model.micLevel + Double.random(in: -0.18...0.18)))
            if Int(model.elapsed * 4) % 6 == 0 { model.penActive.toggle() }
            if model.simulated.contains(.recordingFailed), model.elapsed >= 3 {
                model.ticker?.invalidate()
                model.phase = .idle
                model.lastRecordingFailed = true
                model.sidebar = .library
                model.openLectureID = nil
            }
        }
    }

    /// Adds a sample lecture to the library and opens its processing view.
    private func finishSimulatedRecording() {
        phase = .idle
        // Recordings in the demo are scaled up so a few seconds read like a real class.
        let duration = max(elapsed * 60, 45)
        let id = store.addRecordedLecture(title: lectureTitle, duration: duration)
        lectureTitle = ""
        showsEmptyLibrary = false
        sidebar = .library
        openLectureID = id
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
