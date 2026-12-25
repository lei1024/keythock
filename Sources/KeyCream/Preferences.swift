import AppKit
import Observation

/** Settings shared by the menu and the settings window, saved as soon as they change. */
@MainActor @Observable
final class Preferences {
    enum Setting {
        case enabled, volume, soundPack, outputDevice, backgroundMode
        case toggleShortcut, menuBarIcon, appearance, checksForUpdates, language
        case soundBehavior, quietTriggers, quietVolume, handleOtherApps, playground
        case wideKey, repeatKey, nightQuiet, appProfiles, ambient
    }

    enum Appearance: String, CaseIterable {
        case system, light, dark

        var titleKey: String { "appearance_\(rawValue)" }
    }

    private enum Key {
        static let enabled = "enabled"
        static let volume = "volume"
        static let soundPack = "soundPack"
        static let outputDeviceUID = "outputDeviceUID"
        static let outputDeviceName = "outputDeviceName"
        static let backgroundMode = "backgroundMode"
        static let toggleShortcut = "toggleShortcut"
        static let showsNameInMenuBar = "showsNameInMenuBar"
        static let dimsMenuBarIcon = "dimsMenuBarIcon"
        static let appearance = "appearance"
        static let checksForUpdates = "checksForUpdates"
        static let playKeyRelease = "playKeyRelease"
        static let varyPitch = "varyPitch"
        static let stereoPanning = "stereoPanning"
        static let playMouseSounds = "playMouseSounds"
        static let dingOnReturn = "dingOnReturn"
        static let tonePitch = "tonePitch"
        static let quietMicrophone = "quietMicrophone"
        static let quietCall = "quietCall"
        static let quietRemote = "quietRemote"
        static let quietCamera = "quietCamera"
        static let quietMedia = "quietMedia"
        static let backgroundVolume = "backgroundVolume"
        static let autoManageKlack = "autoManageKlack"
        static let playKeyRepeat = "playKeyRepeat"
        static let wideKeyTuning = "wideKeyTuning"
        static let wideKeyPitch = "wideKeyPitch"
        static let wideKeyGain = "wideKeyGain"
        static let nightQuietEnabled = "nightQuietEnabled"
        static let nightStartHour = "nightStartHour"
        static let nightEndHour = "nightEndHour"
        static let nightVolume = "nightVolume"
        static let appBindingsJSON = "appBindingsJSON"
        static let ambientKind = "ambientKind"
        static let ambientVolume = "ambientVolume"
        static let playMode = "playMode"
        static let lubingConfigJSON = "lubingConfigJSON"
        static let lubingPresetsJSON = "lubingPresetsJSON"
        static let bongoCatEnabled = "bongoCatEnabled"
        static let cursorPanEnabled = "cursorPanEnabled"
        static let speakerGuardEnabled = "speakerGuardEnabled"
        static let meritCount = "meritTotalCount"
        static let meritToday = "meritTodayCount"
        static let meritTodayDate = "meritTodayDate"
        static let lubingJSON = "lubingConfigJSON"
        static let defaultShortcutConfigured = "defaultShortcutConfigured"    }

    /** Menu presets. Titles are string keys so they follow a language change made while the app runs. */
    static let volumeLevels: [(titleKey: String, value: Float)] = [
        ("volume_low", 0.3), ("volume_medium", 0.6), ("volume_high", 1.0),
    ]

    static let defaultVolume = volumeLevels[1].value

    @ObservationIgnored var onChange: ((Setting) -> Void)?
    @ObservationIgnored private let defaults: UserDefaults

    var isEnabled: Bool { didSet { save(isEnabled, Key.enabled, .enabled) } }
    var volume: Float { didSet { save(volume, Key.volume, .volume) } }
    var soundPackID: String { didSet { save(soundPackID, Key.soundPack, .soundPack) } }

    private(set) var outputDeviceUID: String?
    private(set) var outputDeviceName: String?

    /// Master switch for smart quieting during calls / camera / media.
    var backgroundMode: Bool { didSet { save(backgroundMode, Key.backgroundMode, .backgroundMode) } }
    var quietMicrophone: Bool { didSet { save(quietMicrophone, Key.quietMicrophone, .quietTriggers) } }
    var quietCall: Bool { didSet { save(quietCall, Key.quietCall, .quietTriggers) } }
    var quietRemote: Bool { didSet { save(quietRemote, Key.quietRemote, .quietTriggers) } }
    var quietCamera: Bool { didSet { save(quietCamera, Key.quietCamera, .quietTriggers) } }
    var quietMedia: Bool { didSet { save(quietMedia, Key.quietMedia, .quietTriggers) } }

    var toggleShortcut: Shortcut? { didSet {
        let data = toggleShortcut.flatMap { try? JSONEncoder().encode($0) }
        save(data, Key.toggleShortcut, .toggleShortcut)
    } }

    var showsNameInMenuBar: Bool { didSet { save(showsNameInMenuBar, Key.showsNameInMenuBar, .menuBarIcon) } }
    var dimsMenuBarIcon: Bool { didSet { save(dimsMenuBarIcon, Key.dimsMenuBarIcon, .menuBarIcon) } }
    var appearance: Appearance { didSet { save(appearance.rawValue, Key.appearance, .appearance) } }
    var checksForUpdates: Bool { didSet { save(checksForUpdates, Key.checksForUpdates, .checksForUpdates) } }

    var playKeyRelease: Bool { didSet { save(playKeyRelease, Key.playKeyRelease, .soundBehavior) } }
    var varyPitch: Bool { didSet { save(varyPitch, Key.varyPitch, .soundBehavior) } }
    var stereoPanning: Bool { didSet { save(stereoPanning, Key.stereoPanning, .soundBehavior) } }
    var playMouseSounds: Bool { didSet { save(playMouseSounds, Key.playMouseSounds, .soundBehavior) } }
    var dingOnReturn: Bool { didSet { save(dingOnReturn, Key.dingOnReturn, .soundBehavior) } }
    var tonePitch: Float { didSet { save(tonePitch, Key.tonePitch, .soundBehavior) } }
    var backgroundVolume: Float { didSet { save(backgroundVolume, Key.backgroundVolume, .quietVolume) } }
    var autoManageKlack: Bool { didSet { save(autoManageKlack, Key.autoManageKlack, .handleOtherApps) } }

    // 1. Key repeat
    var playKeyRepeat: Bool { didSet { save(playKeyRepeat, Key.playKeyRepeat, .repeatKey) } }
    // 2. Wide-key tuning
    var wideKeyTuning: Bool { didSet { save(wideKeyTuning, Key.wideKeyTuning, .wideKey) } }
    var wideKeyPitch: Float { didSet { save(wideKeyPitch, Key.wideKeyPitch, .wideKey) } }
    var wideKeyGain: Float { didSet { save(wideKeyGain, Key.wideKeyGain, .wideKey) } }
    // 3. Night quiet & per-app pack bindings
    var nightQuietEnabled: Bool { didSet { save(nightQuietEnabled, Key.nightQuietEnabled, .nightQuiet) } }
    var nightStartHour: Int { didSet { save(nightStartHour, Key.nightStartHour, .nightQuiet) } }
    var nightEndHour: Int { didSet { save(nightEndHour, Key.nightEndHour, .nightQuiet) } }
    var nightVolume: Float { didSet { save(nightVolume, Key.nightVolume, .nightQuiet) } }
    private(set) var appBindings: [String: String] {
        didSet {
            let data = (try? JSONEncoder().encode(appBindings)) ?? Data()
            defaults.set(data, forKey: Key.appBindingsJSON)
            onChange?(.appProfiles)
        }
    }
    // 5. Ambient sound
    var ambientKind: AmbientKind {
        didSet { save(ambientKind.rawValue, Key.ambientKind, .ambient) }
    }
    var ambientVolume: Float { didSet { save(ambientVolume, Key.ambientVolume, .ambient) } }

    var playMode: PlayMode {
        didSet {
            let newVal = oldValue
            save(playMode.rawValue, Key.playMode, .playground)
            _ = newVal
        }
    }
    private(set) var lubingConfig: LubingConfig {
        didSet {
            let data = (try? JSONEncoder().encode(lubingConfig)) ?? Data()
            defaults.set(data, forKey: Key.lubingConfigJSON)
            onChange?(.playground)
        }
    }
    private(set) var lubingPresets: [LubingPreset] {
        didSet {
            let data = (try? JSONEncoder().encode(lubingPresets)) ?? Data()
            defaults.set(data, forKey: Key.lubingPresetsJSON)
            onChange?(.playground)
        }
    }
    func saveLubingConfig(_ cfg: LubingConfig) { lubingConfig = cfg }
    func saveLubingPreset(name: String) {
        let preset = LubingPreset(id: UUID().uuidString, name: name, config: lubingConfig)
        var next = lubingPresets
        next.append(preset)
        lubingPresets = next
    }
    func deleteLubingPreset(id: String) {
        lubingPresets.removeAll { $0.id == id }
    }
    func applyLubingPreset(_ preset: LubingPreset) {
        lubingConfig = preset.config
    }

    var bongoCatEnabled: Bool { didSet { save(bongoCatEnabled, Key.bongoCatEnabled, .playground) } }
    var cursorPanEnabled: Bool { didSet { save(cursorPanEnabled, Key.cursorPanEnabled, .playground) } }
    var speakerGuardEnabled: Bool { didSet { save(speakerGuardEnabled, Key.speakerGuardEnabled, .playground) } }

    var meritTotalCount: Int {
        didSet { defaults.set(meritTotalCount, forKey: Key.meritCount) }
    }
    var meritTodayCount: Int {
        didSet { defaults.set(meritTodayCount, forKey: Key.meritToday) }
    }
    var meritDateString: String {
        didSet { defaults.set(meritDateString, forKey: Key.meritTodayDate) }
    }

    func setBinding(bundleID: String, packID: String?) {
        var next = appBindings
        if let packID { next[bundleID] = packID } else { next.removeValue(forKey: bundleID) }
        appBindings = next
    }

    /** True if `hour` (0...23) falls inside the night window [nightStartHour, nightEndHour). */
    func isNightHour(_ hour: Int) -> Bool {
        Self.hourInWindow(hour, start: nightStartHour, end: nightEndHour)
    }

    static func hourInWindow(_ hour: Int, start: Int, end: Int) -> Bool {
        let h = ((hour % 24) + 24) % 24
        let s = ((start % 24) + 24) % 24
        let e = ((end % 24) + 24) % 24
        if s == e { return false }
        if s < e { return h >= s && h < e }
        return h >= s || h < e
    }

    /** nil follows the system. */
    var language: String? { didSet {
        guard language != Localization.override else { return }
        Localization.override = language
        onChange?(.language)
    } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isEnabled = defaults.object(forKey: Key.enabled) as? Bool ?? true
        volume = defaults.object(forKey: Key.volume) as? Float ?? Self.defaultVolume
        soundPackID = defaults.string(forKey: Key.soundPack) ?? SoundPack.defaultID
        backgroundMode = defaults.object(forKey: Key.backgroundMode) as? Bool ?? true
        quietMicrophone = defaults.object(forKey: Key.quietMicrophone) as? Bool ?? true
        quietCall = defaults.object(forKey: Key.quietCall) as? Bool ?? true
        quietRemote = defaults.object(forKey: Key.quietRemote) as? Bool ?? true
        quietCamera = defaults.object(forKey: Key.quietCamera) as? Bool ?? true
        quietMedia = defaults.object(forKey: Key.quietMedia) as? Bool ?? true
        showsNameInMenuBar = defaults.bool(forKey: Key.showsNameInMenuBar)
        dimsMenuBarIcon = defaults.bool(forKey: Key.dimsMenuBarIcon)
        appearance = defaults.string(forKey: Key.appearance).flatMap(Appearance.init(rawValue:)) ?? .system
        // Only update from our own fork releases (manual check only by default).
        checksForUpdates = defaults.object(forKey: Key.checksForUpdates) as? Bool ?? false

        playKeyRelease = defaults.object(forKey: Key.playKeyRelease) as? Bool ?? true
        varyPitch = defaults.object(forKey: Key.varyPitch) as? Bool ?? true
        stereoPanning = defaults.object(forKey: Key.stereoPanning) as? Bool ?? true
        playMouseSounds = defaults.object(forKey: Key.playMouseSounds) as? Bool ?? false
        dingOnReturn = defaults.bool(forKey: Key.dingOnReturn)
        tonePitch = defaults.object(forKey: Key.tonePitch) as? Float ?? 0
        backgroundVolume = defaults.object(forKey: Key.backgroundVolume) as? Float ?? 0.05
        autoManageKlack = defaults.object(forKey: Key.autoManageKlack) as? Bool ?? true
        playKeyRepeat = defaults.object(forKey: Key.playKeyRepeat) as? Bool ?? true
        wideKeyTuning = defaults.object(forKey: Key.wideKeyTuning) as? Bool ?? true
        wideKeyPitch = defaults.object(forKey: Key.wideKeyPitch) as? Float ?? 0.92
        wideKeyGain = defaults.object(forKey: Key.wideKeyGain) as? Float ?? 1.15
        nightQuietEnabled = defaults.bool(forKey: Key.nightQuietEnabled)
        nightStartHour = defaults.object(forKey: Key.nightStartHour) as? Int ?? 23
        nightEndHour = defaults.object(forKey: Key.nightEndHour) as? Int ?? 8
        nightVolume = defaults.object(forKey: Key.nightVolume) as? Float ?? 0.3
        if let data = defaults.data(forKey: Key.appBindingsJSON),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            appBindings = decoded
        } else {
            appBindings = [:]
        }
        ambientKind = defaults.string(forKey: Key.ambientKind).flatMap(AmbientKind.init(rawValue:)) ?? .off
        ambientVolume = defaults.object(forKey: Key.ambientVolume) as? Float ?? 0.12
        playMode = defaults.string(forKey: Key.playMode).flatMap(PlayMode.init(rawValue:)) ?? .normal
        if let data = defaults.data(forKey: Key.lubingConfigJSON), let cfg = try? JSONDecoder().decode(LubingConfig.self, from: data) {
            lubingConfig = cfg
        } else {
            lubingConfig = .neutral
        }
        if let data = defaults.data(forKey: Key.lubingPresetsJSON), let list = try? JSONDecoder().decode([LubingPreset].self, from: data) {
            lubingPresets = list
        } else {
            lubingPresets = []
        }
        bongoCatEnabled = defaults.object(forKey: Key.bongoCatEnabled) as? Bool ?? false
        cursorPanEnabled = defaults.object(forKey: Key.cursorPanEnabled) as? Bool ?? false
        speakerGuardEnabled = defaults.bool(forKey: Key.speakerGuardEnabled)
        meritTotalCount = defaults.integer(forKey: Key.meritCount)
        let todayStr = TypingStatsManager.dayKey()
        if defaults.string(forKey: Key.meritTodayDate) == todayStr {
            meritTodayCount = defaults.integer(forKey: Key.meritToday)
        } else {
            meritTodayCount = 0
        }
        meritDateString = todayStr

        outputDeviceUID = defaults.string(forKey: Key.outputDeviceUID)
        outputDeviceName = defaults.string(forKey: Key.outputDeviceName)
        toggleShortcut = defaults.data(forKey: Key.toggleShortcut).flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
        // Sensible default global hotkey: Ctrl+Option+K (from Kliq), applied only on first launch.
        if !defaults.bool(forKey: Key.defaultShortcutConfigured) {
            toggleShortcut = Shortcut(keyCode: 40, modifiers: NSEvent.ModifierFlags([.control, .option]).rawValue, characters: "k")
            defaults.set(true, forKey: Key.defaultShortcutConfigured)
        }
        language = Localization.override
    }

    /** Effective duck ratio while quiet is active: 0 = fully silent. */
    var quietRatio: Float { min(max(backgroundVolume, 0), 1) }

    func selectOutputDevice(_ device: OutputDevice?) {
        outputDeviceUID = device?.uid
        outputDeviceName = device?.name
        defaults.set(device?.uid, forKey: Key.outputDeviceUID)
        defaults.set(device?.name, forKey: Key.outputDeviceName)
        onChange?(.outputDevice)
    }

    private func save(_ value: Any?, _ key: String, _ setting: Setting) {
        defaults.set(value, forKey: key)
        onChange?(setting)
    }
}
