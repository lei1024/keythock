import AppKit
import CoreAudio
import CoreMediaIO
import Foundation

/** Decides whether key sounds should duck (quiet down) or mute based on real activity rather than open apps.
 *  Trigger logic inspired by Kliq (microphone, camera, now-playing) with per-process audio output detection
 *  so browser videos and local music players also count while notification pings do not. */
@MainActor
final class SmartQuietManager {
    enum Trigger: String, CaseIterable {
        case microphone, call, remote, camera, media

        var reasonKey: String {
            switch self {
            case .microphone: return "quiet_reason_microphone"
            case .call: return "quiet_reason_call"
            case .remote: return "quiet_reason_remote"
            case .camera: return "quiet_reason_camera"
            case .media: return "quiet_reason_media"
            }
        }
    }

    var onChange: (() -> Void)?

    /** Externally visible active triggers (includes release grace-period hold so volume never flaps). */
    private(set) var active: Set<Trigger> = []
    private var rawActive: Set<Trigger> = []
    private var releaseTimers: [Trigger: Timer] = [:]
    private var enabled: Set<Trigger> = []
    private var ignored = false
    private var callAppName: String?
    private var remoteAppName: String?

    /** True when key sounds are currently ducking. */
    var isQuiet: Bool { !ignored && !active.isEmpty }
    var isIgnoringActiveTriggers: Bool { ignored && !active.isEmpty }

    /** Human-readable list of reasons in the current UI language, for menus/settings. */
    var reasonTexts: [String] {
        var texts: [String] = []
        for trigger in Trigger.allCases where active.contains(trigger) {
            switch trigger {
            case .call:
                if let name = callAppName, !name.isEmpty {
                    texts.append(String(format: Localization.string("quiet_reason_call_with_name"), name))
                } else {
                    texts.append(Localization.string(trigger.reasonKey))
                }
            case .remote:
                if let name = remoteAppName, !name.isEmpty {
                    texts.append(String(format: Localization.string("quiet_reason_remote_with_name"), name))
                } else {
                    texts.append(Localization.string(trigger.reasonKey))
                }
            default:
                texts.append(Localization.string(trigger.reasonKey))
            }
        }
        return texts
    }

    private let microphone = ProcessAudioMonitor(kind: .input)
    private let mediaOutput = ProcessAudioMonitor(kind: .output)
    private let callDetector = CallDetector()
    private let remoteDetector = RemoteSessionDetector()
    private var cameraTimer: Timer?
    private var musicPlayingIDs: Set<String> = []
    private var mediaSustained = false
    private var mediaStartDate: Date?
    private var observers: [NSObjectProtocol] = []

    private static let notificationPlayers: [(bundleID: String, notification: Notification.Name)] = [
        ("com.apple.Music", Notification.Name("com.apple.Music.playerInfo")),
        ("com.spotify.client", Notification.Name("com.spotify.client.PlaybackStateChanged")),
    ]

    init() {
        microphone.onChange = { [weak self] value in
            Task { @MainActor in self?.set(.microphone, value) }
        }
        mediaOutput.onChange = { [weak self] value in
            Task { @MainActor in self?.evaluateMediaOutput(running: value) }
        }
        callDetector.onChange = { [weak self] active, appName in
            self?.callAppName = appName
            self?.set(.call, active)
        }
        remoteDetector.onChange = { [weak self] active, appName in
            self?.remoteAppName = appName
            self?.set(.remote, active)
        }
    }

    func configure(microphoneEnabled: Bool, cameraEnabled: Bool, mediaEnabled: Bool, callEnabled: Bool = true, remoteEnabled: Bool = true) {
        let next: Set<Trigger> = [
            microphoneEnabled ? .microphone : nil,
            cameraEnabled ? .camera : nil,
            mediaEnabled ? .media : nil,
            callEnabled ? .call : nil,
            remoteEnabled ? .remote : nil,
        ].compactMap { $0 }.reduce(into: Set<Trigger>()) { $0.insert($1) }

        guard next != enabled else { return }
        let previous = enabled
        enabled = next

        // General microphone monitor ignores call apps when the dedicated Call trigger is on,
        // so a WeChat call reports just "通话中（WeChat）" instead of two overlapping reasons.
        microphone.excludeCallApps = callEnabled
        // Media output monitor never counts call audio as music/media (Call trigger owns that).
        mediaOutput.excludeCallApps = true

        if enabled.contains(.microphone) { microphone.start() } else { microphone.stop() }
        if !enabled.contains(.media) {
            mediaOutput.stop()
            stopObservingPlayers()
            mediaSustained = false
            mediaStartDate = nil
            musicPlayingIDs.removeAll()
            clearTrigger(.media)
        } else {
            mediaOutput.start()
            startObservingPlayers()
        }
        if enabled.contains(.call) { callDetector.start() } else { callDetector.stop(); clearTrigger(.call) }
        if enabled.contains(.remote) { remoteDetector.start() } else { remoteDetector.stop(); clearTrigger(.remote) }

        if !previous.contains(.call) && !enabled.contains(.call) { clearTrigger(.microphone) }
        updateCameraObservation()
        recompute()
    }

    /** Temporarily ignores current quiet triggers until they all clear. */
    func ignoreCurrent() {
        guard isQuiet else { return }
        ignored = true
        recompute()
    }

    private func clearTrigger(_ trigger: Trigger) {
        releaseTimers[trigger]?.invalidate()
        releaseTimers[trigger] = nil
        rawActive.remove(trigger)
        active.remove(trigger)
    }

    /** Grace period (seconds) after a trigger stops before restoring full volume, so brief pauses
     *  in speech or between songs don't cause sudden volume jumps. */
    static func releaseDelay(for trigger: Trigger) -> TimeInterval {
        switch trigger {
        case .microphone, .call, .remote: return 5
        case .camera, .media: return 3
        }
    }

    private func set(_ trigger: Trigger, _ on: Bool) {
        if on {
            releaseTimers[trigger]?.invalidate()
            releaseTimers[trigger] = nil
            rawActive.insert(trigger)
            if !active.contains(trigger) {
                active.insert(trigger)
                recompute()
            }
            return
        }

        rawActive.remove(trigger)
        guard active.contains(trigger), releaseTimers[trigger] == nil else { return }

        let delay = Self.releaseDelay(for: trigger)
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] t in
            t.invalidate()
            Task { @MainActor in
                guard let self else { return }
                self.releaseTimers[trigger] = nil
                if !self.rawActive.contains(trigger) {
                    self.active.remove(trigger)
                    if trigger == .call { self.callAppName = nil }
                    if trigger == .remote { self.remoteAppName = nil }
                    self.recompute()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        releaseTimers[trigger] = timer
    }

    private func recompute() {
        if active.isEmpty { ignored = false }
        onChange?()
    }

    // MARK: - Media output detection

    private func startObservingPlayers() {
        stopObservingPlayers()
        let center = DistributedNotificationCenter.default()
        for player in Self.notificationPlayers {
            observers.append(center.addObserver(forName: player.notification, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    guard let self, let state = note.userInfo?["Player State"] as? String else { return }
                    if state == "Playing" { self.musicPlayingIDs.insert(player.bundleID) }
                    else { self.musicPlayingIDs.remove(player.bundleID) }
                    self.recomputeMedia()
                }
            })
        }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self,
                      let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      let bundleID = app.bundleIdentifier else { return }
                self.musicPlayingIDs.remove(bundleID)
                self.recomputeMedia()
            }
        })
    }

    private func stopObservingPlayers() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
    }

    private func evaluateMediaOutput(running: Bool) {
        if running {
            if mediaStartDate == nil {
                mediaStartDate = Date()
                // Re-evaluate once past the 2s threshold even if no further property changes fire.
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.1) { [weak self] in
                    self?.recomputeMedia()
                }
            }
        } else {
            mediaStartDate = nil
            mediaSustained = false
        }
        recomputeMedia()
    }

    private func recomputeMedia() {
        // Notification pings are < 2s: only treat non-player audio output as media if it persists 2 seconds.
        var sustained = mediaSustained
        if let started = mediaStartDate, Date().timeIntervalSince(started) >= 2 {
            sustained = true
        }
        let isMedia = !musicPlayingIDs.isEmpty || sustained
        set(.media, isMedia)
    }

    // MARK: - Camera activity (CoreMediaIO)

    private func updateCameraObservation() {
        if enabled.contains(.camera) {
            if cameraTimer == nil {
                let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
                    Task { @MainActor in self?.pollCamera() }
                }
                RunLoop.main.add(timer, forMode: .common)
                cameraTimer = timer
            }
            pollCamera()
        } else {
            cameraTimer?.invalidate()
            cameraTimer = nil
            set(.camera, false)
        }
    }

    private func pollCamera() {
        guard enabled.contains(.camera) else { return }
        let isRunning = Self.anyCameraRunning()
        set(.camera, isRunning)
    }

    nonisolated private static func anyCameraRunning() -> Bool {
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var size: UInt32 = 0
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return false }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &address, 0, nil, size, &used, &devices) == noErr else { return false }

        var runningAddress = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        for device in devices {
            var running: UInt32 = 0
            var used: UInt32 = 0
            let runningSize = UInt32(MemoryLayout<UInt32>.size)
            if CMIOObjectGetPropertyData(device, &runningAddress, 0, nil, runningSize, &used, &running) == noErr, running != 0 {
                return true
            }
        }
        return false
    }
}

/** Monitors whether any process other than this app is actively running audio input or output.
 *  Uses macOS CoreAudio process objects (kAudioHardwarePropertyProcessObjectList). */
final class ProcessAudioMonitor {
    enum Kind { case input, output }

    var onChange: ((Bool) -> Void)?
    private(set) var isActive = false

    private let kind: Kind
    var excludeCallApps = false
    private let queue = DispatchQueue(label: "com.lei1024.keycream.processaudio")
    private var running = false
    private var timer: DispatchSourceTimer?
    private var systemListener: AudioObjectPropertyListenerBlock?
    private var processListeners: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]

    private lazy var listAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyProcessObjectList,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    private lazy var selector: AudioObjectPropertySelector = kind == .input
        ? kAudioProcessPropertyIsRunningInput : kAudioProcessPropertyIsRunningOutput
    private lazy var address = AudioObjectPropertyAddress(
        mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
    )

    init(kind: Kind) {
        self.kind = kind
    }

    func start() {
        queue.async { [self] in
            guard !running else { return }
            running = true
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.refreshListeners()
                self?.evaluate()
            }
            systemListener = block
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &listAddress, queue, block)
            refreshListeners()
            // Poll fallback: process output flags can change without a property-list change.
            let source = DispatchSource.makeTimerSource(queue: queue)
            source.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(200))
            source.setEventHandler { [weak self] in self?.evaluate() }
            source.resume()
            timer = source
            evaluate()
        }
    }

    func stop() {
        queue.async { [self] in
            guard running else { return }
            running = false
            timer?.cancel()
            timer = nil
            if let systemListener {
                AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &listAddress, queue, systemListener)
            }
            systemListener = nil
            for (id, block) in processListeners {
                AudioObjectRemovePropertyListenerBlock(id, &address, queue, block)
            }
            processListeners.removeAll()
            update(false)
        }
    }

    private func refreshListeners() {
        let current = Set(Self.processObjects())
        for (id, block) in processListeners where !current.contains(id) {
            AudioObjectRemovePropertyListenerBlock(id, &address, queue, block)
            processListeners[id] = nil
        }
        for id in current where processListeners[id] == nil {
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.evaluate() }
            if AudioObjectAddPropertyListenerBlock(id, &address, queue, block) == noErr {
                processListeners[id] = block
            }
        }
    }

    private func evaluate() {
        update(isAnyOtherProcessRunning())
    }

    private func isAnyOtherProcessRunning() -> Bool {
        let me = getpid()
        for object in Self.processObjects() {
            if Self.uint32Property(selector, of: object) != 1 { continue }
            let pid = Self.uint32Property(kAudioProcessPropertyPID, of: object).map(pid_t.init)
            if Self.isIgnoredProcess(pid: pid, ownPID: me) { continue }
            if excludeCallApps {
                // Resolve bundle id once (cheap; audio is running right now).
                if CallDetector.isCallBundleID(Self.bundleID(forPID: pid ?? 0)) { continue }
            }
            return true
        }
        return false
    }

    /** System background daemons hold mic input or audio routes open without the user being on a call
     *  or listening to media (observed on macOS 27: `com.apple.MediaRemoteUIService` keeps `IsRunningInput=1`
     *  persistently for headset button / media remote handling). */
    static let ignoredSystemBundleIDs: Set<String> = [
        // Media remote / headset button handling — keeps mic stream open almost permanently
        "com.apple.MediaRemoteUIService",
        "com.apple.mediaremoted",
        "com.apple.mediaremotemanager",
        "com.apple.mediaremoteagent",
        // Always-on voice / Siri wake-word listeners
        "com.apple.CoreSpeech",
        "com.apple.corespeechd",
        "com.apple.corespeechd_system",
        "com.apple.assistantd",
        "com.apple.siriinferenced",
        // System audio routing & accessory daemons
        "com.apple.audiomxd",
        "com.apple.audioaccessoryd",
        // System audio UI (volume OSD / sound effects / power chime)
        "com.apple.PowerChime",
        "com.apple.controlcenter",
        // Accessibility background services that hold audio endpoints open
        "com.apple.universalaccessd",
        "com.apple.accessibility.heard",
    ]

    static func isIgnoredProcess(pid: pid_t?, ownPID: pid_t) -> Bool {
        guard let pid else { return false }
        if pid == ownPID { return true }
        guard let app = NSRunningApplication(processIdentifier: pid) else {
            // Daemon / non-NSApplication: resolve bundle identifier via CoreAudio property
            return ignoredSystemBundleIDs.contains(Self.bundleID(forPID: pid) ?? "")
        }
        if let bundleID = app.bundleIdentifier, ignoredSystemBundleIDs.contains(bundleID) {
            return true
        }
        // Fallback check via CoreAudio's bundle id for non-bundled processes
        if let cbid = Self.bundleID(forPID: pid), ignoredSystemBundleIDs.contains(cbid) {
            return true
        }
        return false
    }

    /** Reads `kAudioProcessPropertyBundleID` from the CoreAudio process object matching `pid`. */
    static func bundleID(forPID targetPID: pid_t) -> String? {
        for object in processObjects() {
            guard let pid = uint32Property(kAudioProcessPropertyPID, of: object).map(pid_t.init), pid == targetPID else { continue }
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyBundleID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var value: CFString?
            var size = UInt32(MemoryLayout<CFString?>.size)
            let status = withUnsafeMutablePointer(to: &value) { ptr in
                AudioObjectGetPropertyData(object, &address, 0, nil, &size, ptr)
            }
            guard status == noErr, let value else { return nil }
            return value as String
        }
        return nil
    }

    private func update(_ value: Bool) {
        guard value != isActive else { return }
        isActive = value
        onChange?(value)
    }

    static func processObjects() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    static func uint32Property(_ selector: AudioObjectPropertySelector, of object: AudioObjectID) -> UInt32? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }
}
