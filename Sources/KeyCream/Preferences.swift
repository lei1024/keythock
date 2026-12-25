import AppKit
import Observation

/** Settings shared by the menu and the settings window, saved as soon as they change. */
@MainActor @Observable
final class Preferences {
    enum Setting {
        case enabled, volume, soundPack, outputDevice, backgroundMode
        case toggleShortcut, menuBarIcon, appearance, checksForUpdates, language
        case soundBehavior, quietTriggers, quietVolume, handleOtherApps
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
        static let defaultShortcutConfigured = "defaultShortcutConfigured"
    }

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
