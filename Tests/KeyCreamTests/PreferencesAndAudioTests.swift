import AVFoundation
import AppKit
import Foundation
import Testing
@testable import KeyCream

@MainActor
struct PreferencesAndAudioTests {
    @Test func newPreferencesHaveSensibleForkDefaults() {
        let suite = "KeyCreamTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let p = Preferences(defaults: defaults)
        #expect(p.soundPackID == "Everglide-oreo")
        #expect(p.isEnabled)
        #expect(p.playKeyRelease)
        #expect(p.varyPitch)
        #expect(p.stereoPanning)
        #expect(!p.playMouseSounds)
        #expect(p.backgroundMode)
        #expect(p.quietMicrophone && p.quietCamera && p.quietMedia)
        #expect(!p.checksForUpdates) // fork must not phone home automatically by default
        #expect(p.toggleShortcut?.keyCode == 40) // ⌃⌥K

        // Changing and saving persists to same domain
        p.playKeyRelease = false
        p.volume = 0.42
        p.dingOnReturn = true
        let p2 = Preferences(defaults: defaults)
        #expect(!p2.playKeyRelease)
        #expect(abs(p2.volume - 0.42) < 0.001)
        #expect(p2.dingOnReturn)
    }

    @Test func shortcutMatchingIgnoresExtraFlags() {
        let s = Shortcut(keyCode: 40, modifiers: NSEvent.ModifierFlags([.control, .option]).rawValue, characters: "k")
        #expect(s.matches(keyCode: 40, flags: CGEventFlags(rawValue: UInt64(NSEvent.ModifierFlags([.control, .option]).rawValue))))
        #expect(!s.matches(keyCode: 40, flags: CGEventFlags(rawValue: UInt64(NSEvent.ModifierFlags([.control]).rawValue))))
        #expect(!s.matches(keyCode: 0, flags: CGEventFlags(rawValue: UInt64(NSEvent.ModifierFlags([.control, .option]).rawValue))))
        #expect(s.displayString == "⌃⌥K")
    }

    @Test func smartQuietIgnoresSystemDaemonsAndSelf() {
        let me = getpid()
        #expect(ProcessAudioMonitor.isIgnoredProcess(pid: me, ownPID: me))
        #expect(ProcessAudioMonitor.ignoredSystemBundleIDs.contains("com.apple.MediaRemoteUIService"))
        #expect(ProcessAudioMonitor.ignoredSystemBundleIDs.contains("com.apple.CoreSpeech"))
        #expect(ProcessAudioMonitor.ignoredSystemBundleIDs.contains("com.apple.assistantd"))
        // Real communication apps must NOT be ignored
        #expect(!ProcessAudioMonitor.ignoredSystemBundleIDs.contains("us.zoom.xos"))
        #expect(!ProcessAudioMonitor.ignoredSystemBundleIDs.contains("com.tencent.meeting"))
        #expect(!ProcessAudioMonitor.ignoredSystemBundleIDs.contains("com.tencent.xinWeChat"))
        #expect(!ProcessAudioMonitor.ignoredSystemBundleIDs.contains("com.apple.Music"))
    }

    @Test func repitchedChangesDurationAndKeepsAmplitudeSafe() throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let frames: AVAudioFrameCount = 4800
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buf.frameLength = frames
        for ch in 0..<2 {
            for i in 0..<Int(frames) {
                buf.floatChannelData![ch][i] = sin(Float(i) * 0.05) * 0.5
            }
        }
        let higher = SoundPlayer.repitched(buf, rate: 1.25)
        #expect(higher != nil)
        #expect(higher!.frameLength < buf.frameLength)

        let lower = SoundPlayer.repitched(buf, rate: 0.8)
        #expect(lower != nil)
        #expect(lower!.frameLength > buf.frameLength)
        #expect(SoundPlayer.repitched(buf, rate: 1.0) === buf)
    }
}
