import AVFoundation
import Foundation
import Testing
@testable import KeyCream

@MainActor
struct NewFeaturesTests {
    @Test func nightWindowHandlesCrossMidnightAndSameDay() {
        // 23:00 to 08:00 crosses midnight
        #expect(Preferences.hourInWindow(23, start: 23, end: 8))
        #expect(Preferences.hourInWindow(0, start: 23, end: 8))
        #expect(Preferences.hourInWindow(7, start: 23, end: 8))
        #expect(!Preferences.hourInWindow(8, start: 23, end: 8))
        #expect(!Preferences.hourInWindow(12, start: 23, end: 8))

        // Same-day afternoon window 13:00 to 17:00
        #expect(Preferences.hourInWindow(13, start: 13, end: 17))
        #expect(Preferences.hourInWindow(16, start: 13, end: 17))
        #expect(!Preferences.hourInWindow(17, start: 13, end: 17))
        // start == end -> disabled (never 24h silence)
        #expect(!Preferences.hourInWindow(23, start: 23, end: 23))
    }

    @Test func newFeatureDefaultsAndAppBindingsPersist() {
        let suite = "KeyThockTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let p = Preferences(defaults: defaults)
        #expect(p.playKeyRepeat)
        #expect(p.wideKeyTuning)
        #expect(p.wideKeyPitch < 1.0)
        #expect(p.wideKeyGain > 1.0)
        #expect(!p.nightQuietEnabled)
        #expect(p.nightStartHour == 23 && p.nightEndHour == 8)
        #expect(p.ambientKind == .off)

        p.setBinding(bundleID: "com.microsoft.VSCode", packID: "CherryMX-blue-pbt")
        p.setBinding(bundleID: "com.tencent.xinWeChat", packID: "NovelKeys-cream")
        p.nightQuietEnabled = true
        p.ambientKind = .rain
        p.ambientVolume = 0.2

        let p2 = Preferences(defaults: defaults)
        #expect(p2.appBindings["com.microsoft.VSCode"] == "CherryMX-blue-pbt")
        #expect(p2.appBindings["com.tencent.xinWeChat"] == "NovelKeys-cream")
        #expect(p2.nightQuietEnabled)
        #expect(p2.ambientKind == .rain)
        #expect(abs(p2.ambientVolume - 0.2) < 0.001)

        p2.setBinding(bundleID: "com.microsoft.VSCode", packID: nil)
        #expect(p2.appBindings["com.microsoft.VSCode"] == nil)
    }

    @Test func ambientGeneratorProducesNonSilentSeamlessLoopsForAllKinds() {
        for kind in AmbientKind.allCases where kind != .off {
            let buf = AmbientGenerator.makeLoop(kind, sampleRate: 48_000)
            #expect(buf != nil, "Expected loop for \(kind)")
            guard let b = buf, let ch0 = b.floatChannelData?[0] else { continue }
            #expect(b.frameLength == 48_000 * 16)
            var rms: Float = 0
            for i in 0..<Int(b.frameLength) { rms += ch0[i] * ch0[i] }
            rms = sqrt(rms / Float(b.frameLength))
            #expect(rms > 0.01, "Loop for \(kind) must not be silence (rms=\(rms))")
            // Seamless loop boundary: difference between last and first sample should be modest
            let jump = abs(ch0[0] - ch0[Int(b.frameLength) - 1])
            #expect(jump < 0.4, "Loop boundary jump too large for \(kind): \(jump)")
        }
        #expect(AmbientGenerator.makeLoop(.off, sampleRate: 48_000) == nil)
    }

    @Test func typingStatsCountsOnlyCountsAndTracksPeak() {
        let s = TypingStatsManager()
        let before = s.todayPresses
        s.resetAll()
        #expect(s.todayPresses == 0)
        #expect(s.snapshot.totalPresses == 0)

        let base = Date(timeIntervalSince1970: 1_800_000_000)
        // Simulate 10 keys within 10 seconds -> ~60 KPM window count
        for i in 0..<10 {
            s.recordKeyDown(keyCode: 0, isRepeat: i >= 6, isChord: i == 9, now: base.addingTimeInterval(Double(i)))
        }
        // Indices 6..9 were repeats, index 9 was a chord -> 6 valid typing presses
        #expect(s.todayPresses == 6)
        #expect(s.snapshot.keyCounts["0"] == 6)
        #expect(TypingStatsManager.keyLabel(for: 55) == "⌘")
        #expect(TypingStatsManager.keyLabel(for: 54) == "⌘")
        #expect(s.intensity(forKeyCode: 0) == 1.0)
        #expect(s.intensity(forKeyCode: 1) == 0)
        #expect(s.snapshot.peakKPM == 6)
        #expect(s.estimatedKPM > 0)
        s.resetAll()
    }

    @Test func wideKeyPlayAcceptsMultipliers() throws {
        let player = try SoundPlayer(playerCount: 2)
        let emptyPack = SoundPackConfig(name: "t", keyDefineType: .multi, sound: "", defines: ["57": .file("x.wav")])
        let _ = emptyPack
        // Calling play with custom multipliers must not crash or trap even when empty
        player.play(code: "57", isDown: true, gainMultiplier: 1.15, pitchMultiplier: 0.92)
        player.play(code: "57", isDown: true, gainMultiplier: 0.7, pitchMultiplier: 0.96)
    }
}
