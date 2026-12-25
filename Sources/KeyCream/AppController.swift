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

        refreshLaunchAtLoginStatus()
        updateMonitoring()
        // The tap can only be created once Input Monitoring is granted, and macOS may turn it off later.
        healthTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateMonitoring() }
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
        case .soundPack: loadSelectedPack(force: true)
        case .outputDevice: applyOutputDevice()
        case .backgroundMode, .quietTriggers: applyQuietTriggers(); applyVolume()
        case .quietVolume: applyVolume()
        case .soundBehavior: applySoundSettings(); updateMonitoring()
        case .menuBarIcon: onMenuBarIconChange?()
        case .appearance: applyAppearance()
        case .language: onLanguageChange?(); reloadPacks(); applyVolume()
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
        player?.volume = preferences.volume * duck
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

    private func applyAppearance() {
        switch preferences.appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    @ObservationIgnored private var monitorIncludesMouse = false

    private func updateMonitoring() {
        let needsMonitor = preferences.isEnabled || preferences.toggleShortcut != nil || preferences.playMouseSounds
        if !needsMonitor || !KeyboardMonitor.hasPermission {
            monitor.stop()
            monitorIncludesMouse = false
        } else if !monitor.isHealthy || monitorIncludesMouse != preferences.playMouseSounds {
            monitor.stop()
            monitorIncludesMouse = preferences.playMouseSounds
            _ = monitor.start(mouseEnabled: preferences.playMouseSounds, callbacks: makeCallbacks())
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
        guard preferences.isEnabled else { return }

        // Favor mapped scan codes so all sound formats (Mechvibes scancodes & Kliq scancodes) share keys.
        let code = KeyCodeMap.mechvibesCode(for: event.keyCode)
            ?? KeyMapper.scanCode(for: event.keyCode).map(String.init)
        if event.isDown {
            guard !event.isRepeat, let code else { return }
            player?.play(code: code, isDown: true)
            if preferences.dingOnReturn, KeyMapper.isReturn(event.keyCode) {
                player?.playDing()
            }
        } else if preferences.playKeyRelease, let code {
            player?.play(code: code, isDown: false)
        }
    }

    private func handleMouse(button: Int, isDown: Bool) {
        guard preferences.isEnabled, preferences.playMouseSounds else { return }
        player?.playMouse(button: button, isDown: isDown)
    }

}
