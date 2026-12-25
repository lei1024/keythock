import AppKit
import ServiceManagement

/** Holds the app's state and applies each preference change to audio, keyboard monitoring and the menu bar. */
@MainActor @Observable
final class AppController {
    let preferences: Preferences
    private(set) var packs: [SoundPack] = []
    private(set) var loadedPackID: String?
    private(set) var outputDevices: [OutputDevice] = []
    private(set) var isMonitoring = false
    private(set) var isRecordingShortcut = false
    private(set) var launchAtLoginStatus = SMAppService.mainApp.status
    private(set) var updateState = Updater.State.idle
    /** Localized reasons why key sounds are currently quieted (empty when playing at full volume). */
    private(set) var quietReasonTexts: [String] = []
    private(set) var quietIgnored = false
    private(set) var isNightQuietActive = false
    private(set) var activeProfilePackName: String? = nil
    private(set) var lastExternalApp: (bundleID: String, name: String)? = nil
    private(set) var detectedOtherSoundApps: [String] = []

    @ObservationIgnored var onMenuBarIconChange: (() -> Void)?
    @ObservationIgnored var onLanguageChange: (() -> Void)?
    @ObservationIgnored var onPacksChanged: (() -> Void)?

    @ObservationIgnored private var player: SoundPlayer?
    @ObservationIgnored private let devices = OutputDevices()
    @ObservationIgnored private let monitor = KeyboardMonitor()
    @ObservationIgnored private let quiet = SmartQuietManager()
    @ObservationIgnored private let updater = Updater()
    @ObservationIgnored private var healthTimer: Timer?
    @ObservationIgnored private var otherAppsTimer: Timer?
    @ObservationIgnored private var shortcutRecorder: Any?
    @ObservationIgnored private var lastToggle = Date.distantPast
    let stats = TypingStatsManager()
    let playground = PlayModeEngine()
    private(set) var isSpeakerGuardSilenced = false
    @ObservationIgnored private var speakerGuardTimer: Timer?
    @ObservationIgnored private var repeatCounts: [Int64: Int] = [:]
    @ObservationIgnored private var nightActive = false
    @ObservationIgnored private var activeAppBundleID: String?
    @ObservationIgnored private var profilePackID: String?
    @ObservationIgnored private var workspaceObserver: NSObjectProtocol?
    private(set) var isAppBindingPaused = false
    @ObservationIgnored private var manualOverrideForCurrentApp = false

    private static let launchAtLoginConfiguredKey = "launchAtLoginConfigured"

    init(preferences: Preferences? = nil) {
        self.preferences = preferences ?? Preferences()
    }

    /** nil while the chosen device is unplugged, so sounds go to the system default until it is back. */
    var chosenOutputDevice: OutputDevice? {
        preferences.outputDeviceUID.flatMap { uid in outputDevices.first { $0.uid == uid } }
    }

    var isLaunchAtLoginOn: Bool {
        launchAtLoginStatus == .enabled || launchAtLoginStatus == .requiresApproval
    }

    func start(skipPermissionPrompt: Bool = false) {
        packs = SoundPack.allAvailable()
        outputDevices = devices.all
        do {
            let p = try SoundPlayer()
            player = p
            applySoundSettings()
        } catch {
            print("Failed to start audio: \(error)")
        }

        preferences.onChange = { [weak self] setting in self?.apply(setting) }
        quiet.onChange = { [weak self] in
            guard let self else { return }
            self.quietReasonTexts = self.quiet.reasonTexts
            self.quietIgnored = self.quiet.isIgnoringActiveTriggers
            self.applyVolume()
        }
        devices.onChange = { [weak self] in
            guard let self else { return }
            self.outputDevices = devices.all
            self.applyOutputDevice()
        }
        updater.onStateChange = { [weak self] in
            guard let self else { return }
            self.updateState = updater.state
        }

        applyOutputDevice()
        applyQuietTriggers()
        applyVolume()
        loadSelectedPack(force: true)
        applyAppearance()
        applyAmbient()
        applyNightMode()
        applyAmbientLoopIfNightChanges()
        setupPlayground()
        startSpeakerGuardMonitoring()

        // Per-app sound pack bindings
        activeAppBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if let front = NSWorkspace.shared.frontmostApplication, let bid = front.bundleIdentifier, bid != Bundle.main.bundleIdentifier {
            lastExternalApp = (bid, front.localizedName ?? bid)
        }
        applyActiveAppProfile(force: true)
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self else { return }
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                self.activeAppBundleID = app?.bundleIdentifier
                if let bid = app?.bundleIdentifier, bid != Bundle.main.bundleIdentifier, !bid.isEmpty {
                    self.lastExternalApp = (bid, app?.localizedName ?? bid)
                }
                self.manualOverrideForCurrentApp = false
                self.applyActiveAppProfile(force: false)
            }
        }

        refreshLaunchAtLoginStatus()
        updateMonitoring()
        // The tap can only be created once Input Monitoring is granted, and macOS may turn it off later.
        healthTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateMonitoring()
                self?.applyNightMode()
            }
        }
        refreshOtherSoundApps()
        otherAppsTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshOtherSoundApps() }
        }
    }

    // MARK: - Actions

    func toggleEnabled() {
        guard Date().timeIntervalSince(lastToggle) > 0.3 else { return }
        lastToggle = Date()
        preferences.isEnabled.toggle()
    }

    func playPreview() {
        player?.playPreview()
    }

    func reloadPacks() {
        packs = SoundPack.allAvailable()
        loadSelectedPack(force: true)
        onPacksChanged?()
    }

    /** Imports a Mechvibes ZIP / folder or a Kliq-style folder into Application Support. Returns error text or nil. */
    func importSoundPack(from url: URL) -> String? {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: SoundPack.userDirectory, withIntermediateDirectories: true)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
                return Localization.string("import_invalid_pack")
            }

            var sourceFolder = url
            var tempDir: URL?
            defer { if let tempDir { try? fm.removeItem(at: tempDir) } }

            if !isDir.boolValue {
                guard url.pathExtension.lowercased() == "zip" else {
                    return Localization.string("import_invalid_pack")
                }
                let tmp = fm.temporaryDirectory.appendingPathComponent("KeyCreamImport-\(UUID().uuidString)")
                try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
                tempDir = tmp
                let task = Process()
                task.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                task.arguments = ["-x", "-k", url.path, tmp.path]
                try task.run()
                task.waitUntilExit()
                guard task.terminationStatus == 0 else { return Localization.string("import_invalid_pack") }
                // ZIPs often wrap a single top-level folder; unwrap it if needed.
                let entries = (try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                if entries.count == 1, let first = entries.first,
                   (try? first.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    sourceFolder = first
                } else {
                    sourceFolder = tmp
                }
            }

            let folderName = url.deletingPathExtension().lastPathComponent
            let destination = SoundPack.userDirectory.appendingPathComponent(folderName, isDirectory: true)
            if fm.fileExists(atPath: destination.path) {
                try fm.removeItem(at: destination)
            }

            if fm.fileExists(atPath: sourceFolder.appendingPathComponent("config.json").path) {
                guard SoundPack.makeMechvibesPack(from: sourceFolder, source: .user) != nil else {
                    return Localization.string("import_invalid_pack")
                }
                try fm.copyItem(at: sourceFolder, to: destination)
                reloadPacks()
                preferences.soundPackID = "user-\(folderName)"
                return nil
            } else if SoundPack.keycapFolderIfValid(directory: sourceFolder, displayName: folderName, source: .user) != nil {
                try fm.copyItem(at: sourceFolder, to: destination)
                reloadPacks()
                preferences.soundPackID = "user-keycap-\(folderName)"
                return nil
            } else {
                return Localization.string("import_invalid_pack")
            }
        } catch {
            return "\(Localization.string("import_failed")): \(error.localizedDescription)"
        }
    }

    func openSoundPacksFolder() {
        try? FileManager.default.createDirectory(at: SoundPack.userDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(SoundPack.userDirectory)
    }

    func openFileImporter() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.folder, .zip]
        panel.title = Localization.string("import_sound_pack")
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url {
            importLastResultError = importSoundPack(from: url)
        }
    }

    private(set) var importLastResultError: String?

    func setLaunchAtLogin(_ isOn: Bool) {
        let service = SMAppService.mainApp
        do {
            if isOn { try service.register() } else { try service.unregister() }
        } catch {
            print("Launch at login change failed: \(error)")
        }
        if service.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
        refreshLaunchAtLoginStatus()
    }

    func refreshLaunchAtLoginStatus() {
        launchAtLoginStatus = SMAppService.mainApp.status
    }

    func checkForUpdates() {
        updater.check(userInitiated: true)
    }

    func openPermissionSettings() {
        // Asking once registers the app in the Input Monitoring list so it appears for toggling.
        if !KeyboardMonitor.hasPermission {
            _ = KeyboardMonitor.requestPermission()
        }
        // Give macOS a beat to insert the row before opening the pane.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func ignoreQuietForNow() {
        quiet.ignoreCurrent()
    }

    /** Finds other keyboard sound apps currently running (e.g. Klack) so they can be paused in one click. */
    func refreshOtherSoundApps() {
        let known: [(bundleID: String, name: String)] = [
            ("com.henrikruscon.Klack", "Klack"),
        ]
        let running = NSWorkspace.shared.runningApplications
        detectedOtherSoundApps = known.compactMap { entry in
            running.contains { $0.bundleIdentifier == entry.bundleID && !$0.isTerminated } ? entry.name : nil
        }
    }

    /** Terminates conflicting key-sound apps (regular SIGTERM quit, no Accessibility or automation prompt needed). */
    func quitOtherSoundApps() {
        let running = NSWorkspace.shared.runningApplications
        for app in running where app.bundleIdentifier == "com.henrikruscon.Klack" {
            app.terminate()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.refreshOtherSoundApps()
        }
    }

    // MARK: - Shortcut recording

    func startRecordingShortcut() {
        guard shortcutRecorder == nil else { return }
        isRecordingShortcut = true
        shortcutRecorder = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.record(event) }
            return nil
        }
    }

    func stopRecordingShortcut() {
        if let shortcutRecorder {
            NSEvent.removeMonitor(shortcutRecorder)
        }
        shortcutRecorder = nil
        isRecordingShortcut = false
    }

    private func record(_ event: NSEvent) {
        let hasModifiers = !event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
        switch event.keyCode {
        case 53 where !hasModifiers:
            stopRecordingShortcut()
        case 51 where !hasModifiers, 117 where !hasModifiers:
            preferences.toggleShortcut = nil
            stopRecordingShortcut()
        default:
            guard let shortcut = Shortcut(event: event) else {
                NSSound.beep()
                return
            }
            preferences.toggleShortcut = shortcut
            stopRecordingShortcut()
        }
    }

    // MARK: - Applying preferences

    private func apply(_ setting: Preferences.Setting) {
        switch setting {
        case .enabled, .toggleShortcut: updateMonitoring()
        case .volume: applyVolume()
        case .soundPack: noteManualPackSelection(); loadSelectedPack(force: true)
        case .outputDevice: applyOutputDevice()
        case .backgroundMode, .quietTriggers: applyQuietTriggers(); applyVolume()
        case .quietVolume: applyVolume()
        case .soundBehavior: applySoundSettings(); updateMonitoring()
        case .menuBarIcon: onMenuBarIconChange?()
        case .appearance: applyAppearance()
        case .language: onLanguageChange?(); reloadPacks(); applyVolume()
        case .wideKey, .repeatKey: break
        case .nightQuiet: applyNightMode(); applyVolume()
        case .appProfiles: applyActiveAppProfile(force: false)
        case .ambient: applyAmbient()
        case .playground: applyPlaygroundSettings(); updateMonitoring()
        case .checksForUpdates, .handleOtherApps: break
        }
    }

    private func applySoundSettings() {
        guard let player else { return }
        player.varyPitch = preferences.varyPitch
        player.stereoPanning = preferences.stereoPanning
        player.playKeyRelease = preferences.playKeyRelease
        player.playMouseSounds = preferences.playMouseSounds
        player.dingOnReturn = preferences.dingOnReturn
        player.tonePitch = preferences.tonePitch
    }

    private func applyQuietTriggers() {
        let on = preferences.backgroundMode
        quiet.configure(
            microphoneEnabled: on && preferences.quietMicrophone,
            cameraEnabled: on && preferences.quietCamera,
            mediaEnabled: on && preferences.quietMedia,
            callEnabled: on && preferences.quietCall,
            remoteEnabled: on && preferences.quietRemote
        )
        quietReasonTexts = preferences.backgroundMode ? quiet.reasonTexts : []
        quietIgnored = false
    }

    private func applyVolume() {
        let duck = preferences.backgroundMode && quiet.isQuiet ? preferences.quietRatio : 1
        let nightDuck = preferences.nightQuietEnabled && isNightQuietActive ? preferences.nightVolume : 1
        let guardDuck: Float = isSpeakerGuardSilenced ? 0.0 : 1.0
        player?.volume = preferences.volume * duck * nightDuck * guardDuck
        quietReasonTexts = quiet.reasonTexts
        quietIgnored = preferences.backgroundMode && quiet.isIgnoringActiveTriggers
    }

    private func applyOutputDevice() {
        player?.setOutputDevice(chosenOutputDevice?.id)
    }

    private func loadSelectedPack(force: Bool = false) {
        let id = preferences.soundPackID
        guard force || id != loadedPackID else { return }
        if load(id) { return }
        if loadedPackID == nil, id != SoundPack.defaultID {
            load(SoundPack.defaultID)
        }
        if let loadedPackID, loadedPackID != id {
            preferences.soundPackID = loadedPackID
        }
    }

    @discardableResult
    private func load(_ id: String) -> Bool {
        guard let player, let pack = packs.first(where: { $0.id == id }) else { return false }
        do {
            try player.load(pack)
            loadedPackID = pack.id
            return true
        } catch {
            print("Failed to load sound pack \(id): \(error)")
            return false
        }
    }

    // MARK: - New features (repeat fade, wide keys, night quiet, app profiles, ambient)

    private func applyAmbient() {
        player?.setAmbient(kind: preferences.ambientKind, volume: preferences.ambientVolume)
    }

    private func applyAmbientLoopIfNightChanges() {
        applyAmbient()
    }

    private func applyNightMode() {
        let hour = Calendar.current.component(.hour, from: Date())
        let inWindow = preferences.nightQuietEnabled && preferences.isNightHour(hour)
        if inWindow != isNightQuietActive {
            isNightQuietActive = inWindow
            applyVolume()
        }
    }

    /** Load a pack for profile override without changing the user's chosen default `soundPackID`. */
    private func applyActiveAppProfile(force: Bool) {
        guard let bundleID = activeAppBundleID, !isAppBindingPaused else {
            if !manualOverrideForCurrentApp { restoreDefaultPackIfOverridden() }
            return
        }
        if manualOverrideForCurrentApp {
            activeProfilePackName = nil
            profilePackID = nil
            return
        }
        // Never switch packs in response to our own app's frontmost state unless explicitly bound
        guard let targetPackID = preferences.appBindings[bundleID],
              targetPackID != loadedPackID || force,
              packs.contains(where: { $0.id == targetPackID }) else {
            // If we are currently on an override pack and this app has no binding, restore user's default
            if activeProfilePackName != nil {
                restoreDefaultPackIfOverridden()
            } else if force {
                // Nothing to do; default already loaded
            }
            return
        }
        if load(targetPackID) {
            profilePackID = targetPackID
            activeProfilePackName = packs.first(where: { $0.id == targetPackID })?.switchName
        }
    }

    private func restoreDefaultPackIfOverridden() {
        guard profilePackID != nil || activeProfilePackName != nil else { return }
        let defaultID = preferences.soundPackID
        if packs.contains(where: { $0.id == defaultID }) {
            _ = load(defaultID)
        } else if !packs.isEmpty {
            _ = load(packs[0].id)
        }
        profilePackID = nil
        activeProfilePackName = nil
    }

    /** Manual pack choice overrides profile for current app until focus changes. */
    private func noteManualPackSelection() {
        profilePackID = nil
        activeProfilePackName = nil
        manualOverrideForCurrentApp = true
    }

    /** Temporarily pause per-app profile switching without losing bindings. */
    func setAppBindingPaused(_ paused: Bool) {
        isAppBindingPaused = paused
        manualOverrideForCurrentApp = false
        if paused {
            restoreDefaultPackIfOverridden()
        } else {
            applyActiveAppProfile(force: true)
        }
    }

    private func applyWideKey(gain: inout Float, pitch: inout Float, for keyCode: Int64) {
        guard preferences.wideKeyTuning else { return }
        // Wide keys on a keyboard: Space (49), Return (36, 76), Delete (51), Tab (48), Caps (57), Shifts (56,60)
        switch keyCode {
        case 49: gain *= preferences.wideKeyGain; pitch *= preferences.wideKeyPitch // Space: deepest & thockiest
        case 36, 76, 51: gain *= (1 + (preferences.wideKeyGain - 1) * 0.7); pitch *= pow(preferences.wideKeyPitch, 0.8) // Return & Backspace
        case 48: pitch *= pow(preferences.wideKeyPitch, 0.6) // Tab
        default: break
        }
    }


    // MARK: - Playground & Speaker Guard

    private func setupPlayground() {
        playground.seedMerit(total: preferences.meritTotalCount, today: preferences.meritTodayCount)
        playground.onMeritChanged = { [weak self] total, today in
            guard let self else { return }
            self.preferences.meritTotalCount = total
            self.preferences.meritTodayCount = today
        }
        playground.bufferPlayer = { [weak self] buf, gain, rate, pan, duration in
            self?.player?.playCustomBuffer(buf, gain: gain, pitchRate: rate, pan: pan, fixedDuration: duration)
        }
        applyPlaygroundSettings()
        playground.ensureOverlayTimerRunning()
    }

    @ObservationIgnored private var lubingReloadWork: DispatchWorkItem?

    private func applyPlaygroundSettings() {
        if playground.activeMode != preferences.playMode {
            playground.setMode(preferences.playMode)
        }
        // Debounce pack reload by 0.35s so dragging lubing sliders stays buttery smooth
        lubingReloadWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.player?.lubingConfig = self.preferences.lubingConfig
            self.load(self.loadedPackID ?? self.preferences.soundPackID)
            self.applyVolume()
        }
        lubingReloadWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func startSpeakerGuardMonitoring() {
        speakerGuardTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshSpeakerGuard() }
        }
        refreshSpeakerGuard()
    }

    private func refreshSpeakerGuard() {
        guard preferences.speakerGuardEnabled else {
            if isSpeakerGuardSilenced {
                isSpeakerGuardSilenced = false
                applyVolume()
            }
            return
        }
        let isSpeaker = PlayModeEngine.isExternalSpeakerOutput(activeDeviceID: chosenOutputDevice?.id)
        if isSpeaker != isSpeakerGuardSilenced {
            isSpeakerGuardSilenced = isSpeaker
            applyVolume()
            if isSpeaker {
                playground.showToastFromController(Localization.string("speaker_guard_toast"))
            }
        }
    }

    func previewPlayMode(_ mode: PlayMode) {
        playground.loadSoundBanksIfNeeded()
        playground.setMode(mode)
        preferences.playMode = mode
        switch mode {
        case .woodenFish: playground.simulateDemoTap()
        case .mahjong, .abacus, .beads: playground.simulateDemoTap()
        case .arcade, .lofi, .typewriter, .morse: playground.simulateDemoTap()
        case .normal: break
        }
    }

    func resetMerit() {
        playground.resetMerit()
        preferences.meritTotalCount = 0
        preferences.meritTodayCount = 0
    }

    func playLubingAudition() {
        lubingReloadWork?.cancel()
        player?.lubingConfig = preferences.lubingConfig
        if let current = loadedPackID { load(current) }
        for (i, code) in ["30", "31", "57", "28"].enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65 + 0.14 * Double(i)) { [weak self] in
                self?.player?.play(code: code, isDown: true)
            }
        }
    }

    private func applyAppearance() {
        switch preferences.appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    @ObservationIgnored private var monitorIncludesMouse = false

    private func updateMonitoring() {
        let wantsMouseEvents = preferences.playMouseSounds || preferences.playMode == .woodenFish || preferences.playMode == .mahjong || preferences.bongoCatEnabled
        let needsMonitor = preferences.isEnabled || preferences.toggleShortcut != nil || wantsMouseEvents || preferences.playMode != .normal
        if !needsMonitor || !KeyboardMonitor.hasPermission {
            monitor.stop()
            monitorIncludesMouse = false
        } else if !monitor.isHealthy || monitorIncludesMouse != wantsMouseEvents {
            monitor.stop()
            monitorIncludesMouse = wantsMouseEvents
            _ = monitor.start(mouseEnabled: wantsMouseEvents, callbacks: makeCallbacks())
        }
        isMonitoring = monitor.isRunning
    }

    private func makeCallbacks() -> KeyboardMonitor.Callbacks {
        KeyboardMonitor.Callbacks(
            onKey: { [weak self] event in
                Task { @MainActor [weak self] in self?.handleKey(event) }
            },
            onMouse: { [weak self] button, isDown in
                Task { @MainActor [weak self] in self?.handleMouse(button: button, isDown: isDown) }
            }
        )
    }

    private func handleKey(_ event: RawKeyEvent) {
        let flags = event.flags
        if event.isDown && !event.isRepeat, !isRecordingShortcut,
           preferences.toggleShortcut?.matches(keyCode: event.keyCode, flags: flags) == true {
            toggleEnabled()
            return
        }

        let modifierKeys: Set<Int64> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]
        let isChord = !modifierKeys.contains(event.keyCode)
            && !event.flags.intersection([.maskCommand, .maskControl, .maskAlternate]).isEmpty
        if event.isDown {
            stats.recordKeyDown(keyCode: event.keyCode, isRepeat: event.isRepeat, isChord: isChord)
        } else {
            // Release: clear repeat counter for that physical key
            repeatCounts[event.keyCode] = 0
        }

        // Bongo cat reacts to paws on physical presses even while quiet-muted
        guard preferences.isEnabled || playground.activeMode != .normal else { return }

        let consumedByPlayground = playground.handleKeyEvent(
            keyCode: event.keyCode, isDown: event.isDown, isRepeat: event.isRepeat, flagsRaw: event.flags.rawValue, gainMultiplier: 1.0, pitchMultiplier: 1.0
        )
        if consumedByPlayground {
            return
        }
        guard preferences.isEnabled else { return }
        if isSpeakerGuardSilenced { return }

        let code = KeyCodeMap.mechvibesCode(for: event.keyCode)
            ?? KeyMapper.scanCode(for: event.keyCode).map(String.init)

        if event.isDown {
            guard let code else { return }
            var gain: Float = 1
            var pitch: Float = 1

            if event.isRepeat {
                guard preferences.playKeyRepeat else { return }
                let count = (repeatCounts[event.keyCode] ?? 0) + 1
                repeatCounts[event.keyCode] = count
                // Smooth decay per repeat: 1 -> 0.88 -> 0.77 -> 0.68 ... floor at 0.42
                gain = max(0.42, pow(0.88, Float(count)))
                // Slight pitch softening as finger pressure settles during long hold
                pitch = max(0.9, 1 - Float(count) * 0.006)
            } else {
                repeatCounts[event.keyCode] = 0
            }

            applyWideKey(gain: &gain, pitch: &pitch, for: event.keyCode)
            let customPan: Float? = preferences.cursorPanEnabled ? playground.cursorPanFor(keyCode: event.keyCode) : nil
            player?.play(code: code, isDown: true, gainMultiplier: gain, pitchMultiplier: pitch, customPan: customPan)
            if !event.isRepeat, preferences.dingOnReturn, KeyMapper.isReturn(event.keyCode) {
                player?.playDing()
            }
        } else if preferences.playKeyRelease, let code {
            player?.play(code: code, isDown: false)
        }
    }

    private func handleMouse(button: Int, isDown: Bool) {
        guard isDown else {
            if preferences.isEnabled, preferences.playMouseSounds, !isSpeakerGuardSilenced {
                player?.playMouse(button: button, isDown: false)
            }
            return
        }
        // Play mode clicks (wooden fish / mahjong) or Bongo paw taps
        if preferences.playMode == .woodenFish || preferences.playMode == .mahjong {
            playground.handleMouseClickPlayMode()
            return
        } else if preferences.bongoCatEnabled {
            playground.tapBongoPaw()
        }
        if preferences.playMode != .normal { return }
        guard preferences.isEnabled, preferences.playMouseSounds, !isSpeakerGuardSilenced else { return }
        player?.playMouse(button: button, isDown: true)
    }

}
