import AVFoundation
import Testing
@testable import KeyCream

struct PlaygroundTests {
    @Test func konamiSequenceTriggersOnlyOnExactInput() {
        var k = KonamiDetector()
        var triggered = false
        for code in KonamiDetector.sequence {
            triggered = k.feed(keyCode: code)
        }
        #expect(triggered)

        var wrong = KonamiDetector()
        _ = wrong.feed(keyCode: 126)
        _ = wrong.feed(keyCode: 0) // wrong second key -> resets
        var wrongTriggered = false
        for code in KonamiDetector.sequence.dropFirst() {
            if wrong.feed(keyCode: code) { wrongTriggered = true }
        }
        #expect(!wrongTriggered)
    }

    @Test func morseTableAndKeyerDecoderWork() {
        #expect(MorseTable.map["S"] == "...")
        #expect(MorseTable.map["O"] == "---")
        #expect(MorseTable.decode("...") == "S")
        #expect(MorseTable.decode("---") == "O")
        #expect(MorseTable.symbolForDuration(80) == ".")
        #expect(MorseTable.symbolForDuration(350) == "-")

        var decoder = MorsePracticeDecoder()
        _ = decoder.push(symbol: ".")
        _ = decoder.push(symbol: ".")
        _ = decoder.push(symbol: ".")
        _ = decoder.push(symbol: "", flushPause: true)
        #expect(decoder.decodedText == "S")
        _ = decoder.push(symbol: "-")
        _ = decoder.push(symbol: "-")
        _ = decoder.push(symbol: "-")
        _ = decoder.push(symbol: "", flushPause: true)
        #expect(decoder.decodedText == "SO")

        let segs = MorseTable.segments(for: "S O")
        #expect(!segs.isEmpty)
        #expect(segs.contains { $0.on && $0.ms > 100 })
    }

    @Test func cursorPanMovesWithTypingAndReturnsOnBackspace() {
        var c = CursorPanModel()
        #expect(abs(c.panValue) < 0.01)
        let p1: Float = c.pan(forKeyCode: 14)
        #expect(p1 > 0)
        let p2: Float = c.pan(forKeyCode: 14)
        #expect(p2 > p1)
        _ = c.pan(forKeyCode: 51)
        let afterBackspace: Float = c.panValue
        #expect(afterBackspace < p2)
        let retPan: Float = c.pan(forKeyCode: 36)
        #expect(retPan < -0.5)
        #expect(abs(c.panValue + 0.75) < 0.01)
    }

    @Test func speakerGuardRecognizesBuiltInAndHeadphones() {
        #expect(SpeakerGuard.isSpeakerOutput(deviceName: "MacBook Pro 扬声器", deviceUID: "BuiltInSpeakerDevice"))
        #expect(SpeakerGuard.isSpeakerOutput(deviceName: "MacBook Air Speakers", deviceUID: "AppleHDAEngineOutput"))
        #expect(!SpeakerGuard.isSpeakerOutput(deviceName: "AirPods Pro", deviceUID: "BT-123"))
        #expect(!SpeakerGuard.isSpeakerOutput(deviceName: "Sony WH-1000XM5", deviceUID: "Bluetooth"))
        #expect(!SpeakerGuard.isSpeakerOutput(deviceName: "FiiO USB DAC", deviceUID: "USB"))
    }

    @Test func rageBackspaceDetectorTriggersAfterRapidBackspaces() {
        var r = RageBackspaceDetector()
        var fired = false
        let t0 = 1000.0
        for i in 0..<7 {
            fired = r.feedBackspace(now: t0 + Double(i) * 0.15)
            if fired { #expect(i == 6) }
        }
        #expect(fired)
        var slow = RageBackspaceDetector()
        var slowFired = false
        for i in 0..<7 {
            slowFired = slow.feedBackspace(now: t0 + Double(i) * 1.5)
        }
        #expect(!slowFired)
    }

    @Test func lubingConfigPresetsAndEquality() throws {
        var c = LubingConfig.neutral
        #expect(c.isNeutral)
        c.lubrication = 0.95
        #expect(!c.isNeutral)
        let preset = LubingPreset(id: "p1", name: "Custom01", config: c)
        let data = try JSONEncoder().encode(preset)
        let decoded = try JSONDecoder().decode(LubingPreset.self, from: data)
        #expect(decoded.name == "Custom01")
        #expect(decoded.config.lubrication == 0.95)
    }

    @Test func allSynthesizedSoundBanksAreNonSilent() {
        let fish = SoundForge.woodenFishVariants()
        #expect(fish.count == 5)
        for b in fish { assertAudible(b) }

        assertAudible(SoundForge.templeBell())

        let mahjong = SoundForge.mahjongVariants()
        #expect(mahjong.count == 6)
        for b in mahjong { assertAudible(b) }

        #expect(SoundForge.abacusVariants().count == 3)
        #expect(SoundForge.prayerBeadsVariants().count == 3)
        let tw = SoundForge.typewriterBank()
        #expect(tw.down.count == 6)
        assertAudible(tw.bell)
        assertAudible(tw.returnCarriage)

        let arc = SoundForge.arcadeBank()
        assertAudible(arc.coin)
        assertAudible(arc.oneUp)
        assertAudible(SoundForge.arcadeFallSweep())
        assertAudible(SoundForge.arcadeLaser())

        assertAudible(SoundForge.lofiKick())
        assertAudible(SoundForge.lofiChord(freqs: [261.63, 329.63, 392.0]))

        if let dot = SoundForge.sineTone(freq: 700, duration: 0.06) {
            #expect(abs(Double(dot.frameLength) / 48000.0 - 0.06) < 0.002)
        }
    }

    @Test func lubingProcessChangesWaveformWithoutClipping() {
        guard let base = SoundForge.modalSound(duration: 0.1, modes: [(800, 0.05, 0.5)], noiseAmp: 0.4, noiseDecay: 0.005) else {
            Issue.record("Base failed"); return
        }
        var cfg = LubingConfig.neutral
        cfg.springPing = 1.0
        cfg.lubrication = 0.9
        let processed = SoundForge.processLubing(base, config: cfg, isWide: true)
        #expect(processed != nil)
        #expect(SoundForge.processLubing(base, config: .neutral) === base)
        if let p = processed, let d = p.floatChannelData {
            var maxV: Float = 0
            for i in 0..<Int(p.frameLength) { maxV = max(maxV, abs(d[0][i])) }
            #expect(maxV > 0.01)
            #expect(maxV < 2.0)
        }
    }

    private func assertAudible(_ buf: AVAudioPCMBuffer?, source: String = #function) {
        guard let buf, let ch = buf.floatChannelData else {
            Issue.record("Nil buffer in \(source)"); return
        }
        var peak: Float = 0
        for i in 0..<Int(buf.frameLength) { peak = max(peak, abs(ch[0][i])) }
        #expect(peak > 0.05)
    }

    @Test @MainActor func playModeEngineRoutingConsumesCorrectModes() {
        let engine = PlayModeEngine()
        #expect(!engine.handleKeyEvent(keyCode: 0, isDown: true, isRepeat: false))
        engine.setMode(.woodenFish)
        #expect(engine.handleKeyEvent(keyCode: 0, isDown: true, isRepeat: false))
        #expect(engine.meritCount == 1)
        #expect(engine.handleKeyEvent(keyCode: 0, isDown: false, isRepeat: false))
        _ = engine.handleKeyEvent(keyCode: 0, isDown: true, isRepeat: true)
        #expect(engine.meritCount == 1)
        for code in KonamiDetector.sequence {
            _ = engine.handleKeyEvent(keyCode: code, isDown: true, isRepeat: false)
        }
        #expect(engine.activeMode == .arcade)
        #expect(engine.isArcadeTemporary)
    }

    @Test @MainActor func morseEngineDualModeDecodesOptionKeyPresses() {
        let engine = PlayModeEngine()
        engine.ensureOverlayTimerRunning()
        engine.setMode(.morse)
        _ = engine.handleKeyEvent(keyCode: 0, isDown: true, isRepeat: false)
        #expect(engine.morseDecodedText.contains("A"))
        let optFlags: UInt64 = 0x80000
        _ = engine.handleKeyEvent(keyCode: 58, isDown: true, isRepeat: false, flagsRaw: optFlags)
        _ = engine.handleKeyEvent(keyCode: 5, isDown: true, isRepeat: false, flagsRaw: optFlags)
        // Spin RunLoop briefly for <0.21s press
        let shortEnd = Date().addingTimeInterval(0.08)
        while Date() < shortEnd { RunLoop.current.run(mode: .default, before: shortEnd) }
        _ = engine.handleKeyEvent(keyCode: 5, isDown: false, isRepeat: false, flagsRaw: optFlags)
        // Spin RunLoop >0.5s for auto-decode to fire on the main timer
        let decodeEnd = Date().addingTimeInterval(0.65)
        while Date() < decodeEnd { RunLoop.current.run(mode: .default, before: decodeEnd) }
                #expect(engine.morseDecodedText.hasSuffix("E"))
        engine.resetMorsePractice()
        #expect(engine.morseDecodedText == "")
    }
}
