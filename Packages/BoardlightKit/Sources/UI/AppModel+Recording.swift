import AppKit
import Capture
import Foundation
import Library

/// The real recorder: permissions, sources, class folders and saving.
extension AppModel {
    public var outputURL: URL {
        URL(fileURLWithPath: (outputFolder as NSString).expandingTildeInPath, isDirectory: true)
    }

    func connectRecorder() {
        microphones = []
        sources = []
        permissions = [:]
        if let script = defaults.string(forKey: "captionScript").flatMap(CaptionScript.init) { defaultScript = script }
        if let folder = defaults.string(forKey: "outputFolder") { outputFolder = folder }
        if defaults.object(forKey: "countdown") != nil { countdownEnabled = defaults.bool(forKey: "countdown") }
        // Never ask for the camera just by launching.
        webcamEnabled = defaults.bool(forKey: "webcam") && environment.permission(.camera) == .granted
        if let data = defaults.data(forKey: "recordShortcut"),
           let shortcut = try? JSONDecoder().decode(RecordShortcut.self, from: data) { recordShortcut = shortcut }
        selectedSourceID = defaults.string(forKey: "sourceID")
        selectedMicID = defaults.string(forKey: "microphoneID")
        if let choice = defaults.string(forKey: "whisperModel").flatMap(WhisperModel.init) { whisperModel = choice }
        if defaults.object(forKey: "speedUpFactor") != nil { speedUpFactor = defaults.double(forKey: "speedUpFactor") }
        if defaults.object(forKey: "captionSize") != nil { captionSize = defaults.double(forKey: "captionSize") }
        basicNotesOnly = defaults.bool(forKey: "basicNotesOnly")
        if defaults.object(forKey: "burnInCaptions") != nil { burnInCaptions = defaults.bool(forKey: "burnInCaptions") }
        if defaults.object(forKey: "cutFillers") != nil { cutFillers = defaults.bool(forKey: "cutFillers") }

        engine?.onUnexpectedStop = { [weak self] reason in
            self?.recordingStoppedByItself(reason)
        }
        microphones = environment.microphones()
        refreshPermissions()
        reloadLibrary()
    }

    public func reloadLibrary() {
        guard isLive, !showsSampleData else { return }
        store.showFolder(outputURL, recording: recordingFolder)
        updateFreeSpace()
    }

    func updateFreeSpace() {
        if let free = LiveRecordingEngine.freeBytes(at: outputURL) { freeDiskBytes = free }
    }

    /// Below this, a long class might not fit.
    public var isDiskAlmostFull: Bool {
        simulated.contains(.diskAlmostFull) || (isLive && freeDiskBytes < 5_000_000_000)
    }

    // MARK: Permissions and sources

    public func permission(_ permission: CapturePermission) -> PermissionState {
        permissions[permission] ?? .notAsked
    }

    public var needsScreenPermission: Bool {
        simulated.contains(.permissionMissing) || (isLive && permission(.screenRecording) != .granted)
    }

    public func refreshPermissions() {
        guard isLive else { return }
        let fresh = Dictionary(uniqueKeysWithValues: CapturePermission.allCases.map { ($0, environment.permission($0)) })
        if fresh != permissions { permissions = fresh }
    }

    /// The button beside a permission: the system prompt if macOS still offers one, else System Settings.
    public func allow(_ permission: CapturePermission) {
        if isLive && environment.permission(permission) == .notAsked {
            Task { @MainActor in
                _ = await environment.request(permission)
                refreshPermissions()
                await refreshSources()
            }
        } else {
            NSWorkspace.shared.open(Permissions.settingsURL(permission))
        }
    }

    public func refreshSources() async {
        guard isLive else { return }
        refreshPermissions()
        let found = environment.microphones()
        if found != microphones { microphones = found }
        // Listing the screen without permission would bring up the system prompt unasked.
        sources = permission(.screenRecording) == .granted ? await environment.sources() : []
        updateFreeSpace()
    }

    func askForCamera() {
        guard isLive, environment.permission(.camera) != .granted else { return }
        Task { @MainActor in
            let granted = await environment.request(.camera)
            refreshPermissions()
            if !granted {
                webcamEnabled = false
                show("Turn on Camera for Boardlight in System Settings to use the webcam.", kind: .error)
                NSWorkspace.shared.open(Permissions.settingsURL(.camera))
            }
        }
    }

    // MARK: Menu bar panel

    /// Listens to the microphone for the level meter only while the panel is open.
    public func panelDidOpen() {
        guard isLive else { return }
        Task { @MainActor in
            await refreshSources()
        }
        levelMonitor.start(deviceID: currentMicrophone?.id)
        panelTimer?.invalidate()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.phase == .idle else { return }
                self.micLevel = self.levelMonitor.level
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        panelTimer = timer
    }

    public func panelDidClose() {
        panelTimer?.invalidate()
        panelTimer = nil
        levelMonitor.stop()
    }

    public func chooseMicrophone(_ id: String) {
        selectedMicID = id
        if panelTimer != nil { levelMonitor.start(deviceID: id) }
    }

    // MARK: Start and stop

    /// Everything that has to be true before the countdown.
    func prepareToRecord() async -> Bool {
        refreshPermissions()
        if permission(.screenRecording) != .granted {
            if permission(.screenRecording) == .notAsked { _ = await environment.request(.screenRecording) }
            refreshPermissions()
            if permission(.screenRecording) != .granted {
                refuseForScreenPermission()
                return false
            }
        }
        if permission(.microphone) == .notAsked { _ = await environment.request(.microphone) }
        refreshPermissions()
        guard permission(.microphone) == .granted else {
            fail("Recording didn't start", "Boardlight can't hear you. Turn on Microphone for Boardlight in System Settings.")
            return false
        }
        // Ask once; recording works without it, only the pen log is missing.
        if permission(.inputMonitoring) == .notAsked { _ = await environment.request(.inputMonitoring) }
        refreshPermissions()
        await refreshSources()
        guard !sources.isEmpty else {
            fail("Recording didn't start", "Boardlight couldn't find a screen to record. If you just allowed Screen Recording, quit Boardlight and open it again.")
            return false
        }
        return true
    }

    func beginLiveRecording() async {
        guard let engine, let source = currentSource else { phase = .idle; return }
        phase = .starting
        levelMonitor.stop()
        let date = Date()
        let folder: URL
        do {
            folder = try LectureFolders.create(in: outputURL, date: date)
        } catch {
            fail("Recording didn't start", "Boardlight couldn't create a folder in \(outputFolder). Choose another folder in Settings.")
            phase = .idle
            return
        }
        let title = lectureTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        var meta = LectureMeta(title: title.isEmpty ? "Untitled class" : title, recordedAt: date,
                               script: defaultScript, source: source.name)
        if usesRealAccount { meta.creator = store.account.creator }
        do {
            try LectureFolders.write(meta, to: folder)
            var included: [CGWindowID] = []
            // A window recording only ever shows that window.
            if webcamEnabled && !source.isWindow, let window = await showWebcam?() { included = [window] }
            try await engine.start(RecordingRequest(
                sourceID: source.id, microphoneID: currentMicrophone?.id, folder: folder,
                excludedBundleID: Bundle.main.bundleIdentifier, includedWindowIDs: included,
                hidesPointer: permission(.inputMonitoring) == .granted))
        } catch {
            try? FileManager.default.removeItem(at: folder)
            phase = .idle
            startNextJob()
            fail("Recording didn't start", error.localizedDescription)
            return
        }
        recordingFolder = folder
        meta.inputLogged = permission(.inputMonitoring) == .granted
        // In case the app doesn't get to finish; corrected when it does.
        meta.pointerHidden = meta.inputLogged
        try? LectureFolders.write(meta, to: folder)
        phase = .recording
        startTicker(every: 0.1) { model in
            guard let engine = model.engine, model.isRecordingActive else { return }
            model.elapsed = engine.elapsed
            model.micLevel = model.phase == .paused ? 0 : engine.level
            model.penActive = engine.isPenActive
            if model.simulated.contains(.recordingFailed), model.elapsed >= 3 {
                model.recordingStoppedByItself("Simulated from the Debug menu.")
            }
        }
    }

    func finishLiveRecording() async {
        guard let engine, let folder = recordingFolder else { phase = .idle; return }
        var saved = false
        do {
            let result = try await engine.stop()
            if var meta = LectureFolders.meta(in: folder) {
                let title = lectureTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                if !title.isEmpty { meta.title = title }
                meta.duration = result.duration
                meta.state = .recorded
                meta.inputLogged = result.loggedInput
                meta.pointerHidden = result.pointerHidden
                try LectureFolders.write(meta, to: folder)
            }
            saved = true
            lectureTitle = ""
        } catch {
            fail("Recording wasn't saved", error.localizedDescription)
            // Keep anything that reached the disk; the library picks it up as an interrupted recording.
            let movie = folder.appending(path: LectureFolders.movieName)
            let size = (try? movie.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            if size == 0 { try? FileManager.default.removeItem(at: folder) }
        }
        recordingFolder = nil
        elapsed = 0
        penActive = false
        showsEmptyLibrary = false
        if showsSampleData { showsSampleData = false } else { reloadLibrary() }
        sidebar = .library
        openLectureID = nil
        let lecture = store.lectures.first { $0.folder?.lastPathComponent == folder.lastPathComponent }
        if saved && !lastRecordingFailed { openLectureID = lecture?.id }
        phase = .idle
        // Start on the transcript straight away, unless that would mean a surprise download.
        if saved, let lecture, let transcriber, transcriber.isDownloaded(model: whisperModel.repositoryName) {
            requestTranscript(lecture.id)
        } else {
            startNextJob()
        }
    }

    func recordingStoppedByItself(_ reason: String) {
        guard isRecordingActive else { return }
        fail("Recording stopped unexpectedly", "\(reason) We saved everything up to that moment.")
        stopRecording()
    }

    func fail(_ title: String, _ message: String) {
        failureTitle = title
        failureMessage = message
        lastRecordingFailed = true
        sidebar = .library
        openLectureID = nil
        attention += 1
    }

    // MARK: Quitting

    public var hasUnsavedRecording: Bool {
        isLive && (isRecordingActive || phase == .saving || phase == .starting)
    }

    /// Stops and saves before the app quits.
    public func saveBeforeQuitting() async {
        await startTask?.value
        if isRecordingActive { stopRecording() }
        await saveTask?.value
    }
}
