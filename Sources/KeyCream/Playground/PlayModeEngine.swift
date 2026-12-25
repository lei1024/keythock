import AVFoundation
import AppKit
import CoreAudio
import SwiftUI

/** Manages all Playground modes, floating overlays and menubar animation state. */
@MainActor @Observable
final class PlayModeEngine {
    private(set) var activeMode: PlayMode = .normal
    private(set) var meritCount: Int = 0
    private(set) var meritToday: Int = 0

    func seedMerit(total: Int, today: Int) {
        meritCount = total
        meritToday = today
    }
    private(set) var arcadeUntil: Date?
    private(set) var isArcadeTemporary = false
    private(set) var floatingMeritText: String = ""
    private(set) var floatingMeritKey: Int = 0
    private(set) var toastText: String = ""
    private(set) var toastKey: Int = 0
    private(set) var morseDecodedText: String = ""

    /** Bongo Cat animation state (left paw angle offset and right paw offset). */
    private(set) var leftPawPress: CGFloat = 0
    private(set) var rightPawPress: CGFloat = 0
    private var bongoLeft = true
    private var beatTimer: Timer?
    private var decayTimer: Timer?
    private var overlayWindow: NSWindow?
    private var overlayModel = OverlayState()
    private var overlaySyncTimer: Timer?

    // Sound buffers (pre-generated once, lazily on first use)
    private var fishSounds: [AVAudioPCMBuffer] = []
    private var bellSound: AVAudioPCMBuffer?
    private var mahjongSounds: [AVAudioPCMBuffer] = []
    private var abacusSounds: [AVAudioPCMBuffer] = []
    private var prayerBeadsSounds: [AVAudioPCMBuffer] = []
    private var typewriterBank: (down: [AVAudioPCMBuffer], space: AVAudioPCMBuffer?, returnCarriage: AVAudioPCMBuffer?, bell: AVAudioPCMBuffer?)?
    private var arcadeBank: (letter: [AVAudioPCMBuffer], space: AVAudioPCMBuffer?, jump: AVAudioPCMBuffer?, oneUp: AVAudioPCMBuffer?, coin: AVAudioPCMBuffer?, step: AVAudioPCMBuffer?)?
    private var arcadeFall: AVAudioPCMBuffer?
    private var arcadeLaser: AVAudioPCMBuffer?
    private var morseDotBuffer: AVAudioPCMBuffer?
    private var morseDashBuffer: AVAudioPCMBuffer?
    private var lofiKick: AVAudioPCMBuffer?
    private var lofiSnare: AVAudioPCMBuffer?
    private var lofiHatOpen: AVAudioPCMBuffer?
    private var lofiHatClosed: AVAudioPCMBuffer?
    private var lofiChords: [AVAudioPCMBuffer] = []
    private var lofiNotes: [Int64: AVAudioPCMBuffer] = [:]

    // Runtime state machines
    private var rageDetector = RageBackspaceDetector()
    private var konami = KonamiDetector()
    private var cursorPan = CursorPanModel()
    private var typewriterColumn = 0
    private let typewriterLineWidth = 58

    // Morse telegraph state

    // Lo-Fi beat scheduling state
    private var beatStep = 0
    private var nextBeatTime: Date?
    private let bpm: Double = 92
    private var lofiIdleWork: DispatchWorkItem?

    var meritOnScreen: Int { meritCount }
    var onMeritChanged: ((_ total: Int, _ today: Int) -> Void)?

    func loadSoundBanksIfNeeded(for mode: PlayMode? = nil) {
        let target = mode ?? activeMode
        // Load only what the active mode actually uses (instant switching, no UI freeze)
        if target == .woodenFish || target == .normal {
            if fishSounds.isEmpty { fishSounds = SoundForge.woodenFishVariants() }
            if bellSound == nil { bellSound = SoundForge.templeBell() }
        }
        if target == .mahjong {
            if mahjongSounds.isEmpty { mahjongSounds = SoundForge.mahjongVariants() }
        }
        if target == .abacus {
            if abacusSounds.isEmpty { abacusSounds = SoundForge.abacusVariants() }
        }
        if target == .beads {
            if prayerBeadsSounds.isEmpty { prayerBeadsSounds = SoundForge.prayerBeadsVariants() }
        }
        if target == .typewriter, typewriterBank == nil {
            typewriterBank = SoundForge.typewriterBank()
        }
        if target == .arcade, arcadeBank == nil {
            arcadeBank = SoundForge.arcadeBank()
            arcadeFall = SoundForge.arcadeFallSweep()
            arcadeLaser = SoundForge.arcadeLaser()
        }
        if target == .morse, morseDotBuffer == nil {
            morseDotBuffer = SoundForge.sineTone(freq: 700, duration: 0.062, volume: 0.3)
            morseDashBuffer = SoundForge.sineTone(freq: 700, duration: 0.185, volume: 0.3)
        }
        if target == .lofi, lofiKick == nil {
            lofiKick = SoundForge.lofiKick()
            lofiSnare = SoundForge.lofiSnare(seed: 17)
            lofiHatOpen = SoundForge.lofiHat(open: true)
            lofiHatClosed = SoundForge.lofiHat(open: false)
            lofiChords = [
                SoundForge.lofiChord(freqs: [174.61, 220.0, 261.63, 329.63], duration: 1.2),
                SoundForge.lofiChord(freqs: [164.81, 196.0, 246.94, 293.66], duration: 1.2),
                SoundForge.lofiChord(freqs: [146.83, 220.0, 261.63, 329.63], duration: 1.2),
                SoundForge.lofiChord(freqs: [130.81, 196.0, 246.94, 329.63], duration: 1.2),
            ].compactMap { $0 }
        }
    }

    func setMode(_ mode: PlayMode) {
        if activeMode == .woodenFish && mode != .woodenFish {
            stopMeritOverlayTimer()
        }
        activeMode = mode
        isArcadeTemporary = false
        arcadeUntil = nil
        typewriterColumn = 0
        cursorPan = CursorPanModel()
        resetMorsePractice()
        lofiIdleWork?.cancel()
        lofiIdleWork = nil
        nextBeatTime = nil
        beatStep = 0
        loadSoundBanksIfNeeded(for: mode)
        startDecayTimer()
        showToast(String(format: Localization.string("playmode_changed_hint"), Localization.string(mode.titleKey)))
    }

    func addMerit(_ amount: Int = 1) {
        loadSoundBanksIfNeeded()
        meritCount += amount
        meritToday += amount
        if meritToday >= 999_999_999 { meritToday = 0 }
        floatingMeritText = "功德 +\(amount)"
        floatingMeritKey += 1
        overlayModel.meritCount = meritCount
        overlayModel.meritToday = meritToday
        showMeritOverlay(amount: amount)
        onMeritChanged?(meritCount, meritToday)
    }

    func resetMerit() {
        meritToday = 0
        meritCount = 0
        floatingMeritText = ""
        overlayModel.meritText = ""
        overlayModel.meritCount = 0
        overlayModel.meritToday = 0
        onMeritChanged?(0, 0)
    }

    // MARK: - Bongo Cat tap (for menubar click)

    func tapBongoPaw() {
        loadSoundBanksIfNeeded(for: activeMode)
        loadSoundBanksIfNeeded(for: .mahjong)
        loadSoundBanksIfNeeded(for: .woodenFish)
        if activeMode == .woodenFish {
            if let buf = fishSounds.randomElement() { playBuffer(buf, gain: 1.0) }
            addMerit(1)
        } else {
            let s = mahjongSounds.randomElement() ?? fishSounds.first
            if let s { playBuffer(s, gain: 0.8) }
            if let note = lofiNotes.values.randomElement() { playBuffer(note, gain: 0.5) }
        }
        triggerPawPress()
    }

    // MARK: - Input routing from AppController

    func handleKeyEvent(keyCode: Int64, isDown: Bool, isRepeat: Bool, flagsRaw: UInt64 = 0, gainMultiplier: Float = 1, pitchMultiplier: Float = 1) -> Bool {
        // Returns true if event was consumed by a play mode (caller should skip default key sound).

        // 1. Always listen for Konami sequence on non-repeat keyDowns (except while telegraph recording)
        if isDown && !isRepeat {
            if konami.feed(keyCode: keyCode) {
                triggerKonamiArcade()
                return activeMode != .normal
            }
        }

        // Temporary Konami arcade expiry check
        if isArcadeTemporary, let until = arcadeUntil, Date() > until {
            isArcadeTemporary = false
            arcadeUntil = nil
            activeMode = .normal
            showToast(Localization.string("konami_end"))
        }

        // Bongo Cat reacts to every physical keystroke in EVERY mode (including normal mechanical!)
        if isDown && !isRepeat { triggerPawPress() }

        if isDown && isRepeat { triggerPawPress() }
        guard activeMode != .normal else {
            return false
        }

        loadSoundBanksIfNeeded(for: activeMode)

        switch activeMode {
        case .normal:
            return false

        case .woodenFish:
            guard isDown else { return true }
            // Backspace rage check
            if keyCode == 51, !isRepeat {
                if rageDetector.feedBackspace(now: Date().timeIntervalSince1970) {
                    if let bell = bellSound { playBuffer(bell, gain: 0.9) }
                    addMerit(10)
                    showToast(Localization.string("merit_rage_quote"))
                    rageDetector.reset()
                    return true
                }
            }
            if let fish = fishSounds.randomElement() {
                let fade = isRepeat ? max(0.45, gainMultiplier) : 1.0
                playBuffer(fish, gain: fade)
            }
            if !isRepeat { addMerit(1) }
            return true

        case .mahjong:
            guard isDown, !isRepeat else { return isDown }
            if let s = mahjongSounds.randomElement() { playBuffer(s, gain: 1.0) }
            return true

        case .abacus:
            guard isDown, !isRepeat else { return isDown }
            if let s = abacusSounds.randomElement() { playBuffer(s, gain: 0.95) }
            return true

        case .beads:
            guard isDown, !isRepeat else { return isDown }
            if let s = prayerBeadsSounds.randomElement() { playBuffer(s, gain: 1.0) }
            return true

        case .morse:
            return handleMorseEvent(keyCode: keyCode, isDown: isDown, isRepeat: isRepeat, flagsRaw: flagsRaw)

        case .lofi:
            guard isDown else { return true }
            handleLofiKey(keyCode: keyCode, isRepeat: isRepeat, gainScale: gainMultiplier)
            return true

        case .arcade:
            guard isDown else { return true }
            handleArcadeKey(keyCode: keyCode, isRepeat: isRepeat)
            return true

        case .typewriter:
            return handleTypewriterEvent(keyCode: keyCode, isDown: isDown, isRepeat: isRepeat)
        }
    }

    func handleMouseClickPlayMode() {
        loadSoundBanksIfNeeded(for: activeMode)
        if activeMode == .woodenFish {
            if let fish = fishSounds.randomElement() { playBuffer(fish, gain: 0.85) }
        } else if activeMode == .mahjong {
            loadSoundBanksIfNeeded()
            if let m = mahjongSounds.randomElement() { playBuffer(m, gain: 0.8) }
        }
        if activeMode != .normal { triggerPawPress() }
    }

    // MARK: - Konami arcade temporary mode

    private func triggerKonamiArcade() {
        loadSoundBanksIfNeeded()
        activeMode = .arcade
        isArcadeTemporary = true
        arcadeUntil = Date().addingTimeInterval(300) // 5 minutes
        // Update Preferences externally via callback if needed (playground keeps authoritative temporary override)
        if let buf = arcadeBank?.oneUp { _ = buf }
        if let oneUp = arcadeBank?.oneUp { playBuffer(oneUp, gain: 1.0) }
        showToast("🎮 KONAMI! " + Localization.string("konami_active"))
    }

    private func handleArcadeKey(keyCode: Int64, isRepeat: Bool) {
        if let bank = arcadeBank {
            if keyCode == 49 { // Space = coin!
                if let coin = bank.coin { playBuffer(coin, gain: 0.95) }
            } else if keyCode == 36 || keyCode == 76 { // Return = power chord chord
                if let jump = bank.jump { playBuffer(jump, gain: 1.0) }
            } else if keyCode == 51 { // Backspace = 8-bit fall
                if let fall = arcadeFall { playBuffer(fall, gain: 0.85) }
            } else if [123, 124, 125, 126].contains(keyCode) { // Arrows = 8-bit laser/step
                if keyCode == 124 || keyCode == 126, let l = arcadeLaser {
                    playBuffer(l, gain: 0.55)
                } else if let s = bank.step { playBuffer(s, gain: 0.8) }
            } else if let notes = Optional(bank.letter), !notes.isEmpty {
                let idx = Int(keyCode) % notes.count
                playBuffer(notes[abs(idx)], gain: 0.85)
            }
        }
        _ = isRepeat
    }

    // MARK: - Typewriter with bell & carriage return

    private func handleTypewriterEvent(keyCode: Int64, isDown: Bool, isRepeat: Bool) -> Bool {
        guard isDown, !isRepeat else { return true }
        guard let bank = typewriterBank else { return true }

        if keyCode == 36 || keyCode == 76 { // Return: carriage return zip + reset column
            if let carriage = bank.returnCarriage { playBuffer(carriage, gain: 0.95) }
            typewriterColumn = 0
            return true
        }
        if keyCode == 51 { // Backspace: lever click, column back
            if let d = bank.down.first { playBuffer(d, gain: 0.6, pitchRate: 0.75) }
            typewriterColumn = max(0, typewriterColumn - 1)
            return true
        }

        if keyCode == 49 { // Spacebar: platen thud
            if let space = bank.space { playBuffer(space, gain: 1.0) }
            typewriterColumn += 1
        } else {
            let pan = Float(min(max(Double(typewriterColumn) / Double(typewriterLineWidth), 0), 1)) * 0.6 - 0.3
            if let s = bank.down.randomElement() { playBuffer(s, gain: 1.0, pitchRate: Double.random(in: 0.95...1.05), pan: pan) }
            typewriterColumn += 1
        }

        // Margin bell rings 8 characters before end of line (like a real typewriter warning bell!)
        if typewriterColumn == typewriterLineWidth - 8 {
            if let bell = bank.bell {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
                    self?.playBuffer(bell, gain: 0.75)
                }
            }
        } else if typewriterColumn >= typewriterLineWidth {
            typewriterColumn = 0
        }
        return true
    }

    // MARK: - Morse Telegraph (two modes: type letters to spell Morse, or hold Option to use manual telegraph key)

    private var optionKeyHeld = false
    private var keyerBuffer = ""
    private var keyerCommittedText = ""
    private var telegraphQueue: [(on: Bool, ms: Double)] = []
    private var isTelegraphPlaying = false
    private var telegraphKeyDownAt: Date?
    private var lastKeyerTapAt: Date? = nil

    private func handleMorseEvent(keyCode: Int64, isDown: Bool, isRepeat: Bool, flagsRaw: UInt64 = 0) -> Bool {
        let optionFlag = (flagsRaw & 0x80000) != 0 // kCGEventFlagMaskAlternate
        if keyCode == 58 || keyCode == 61 {
            if isDown {
                optionKeyHeld = true
            } else if !optionFlag {
                optionKeyHeld = false
            }
            return true
        }
        guard !isRepeat else { return true }

        // Track Option via current event flags OR cached state
        let inKeyer = optionKeyHeld || optionFlag

        // MODE A: Option held -> keyboard acts as a manual telegraph key (press duration = dot/dash)
        if inKeyer {
            if isDown {
                telegraphKeyDownAt = Date()
            } else {
                let heldMs = telegraphKeyDownAt.map { Date().timeIntervalSince($0) * 1000 } ?? 80
                let isDash = heldMs >= 210
                if let tone = isDash ? morseDashBuffer : morseDotBuffer {
                    playBuffer(tone, gain: 0.9)
                }
                keyerBuffer += isDash ? "-" : "."
                morseDecodedText = keyerCommittedText + keyerBuffer
                scheduleMorseAutoDecode()
            }
            return true
        }

        // MODE B: Normal typing -> spells each letter in Morse audio and displays letters as typed
        if isDown {
            if keyCode == 53 { // Esc clears decoder
                resetMorsePractice()
                return true
            }
            if keyCode == 36 || keyCode == 49 { // Return / Space = word space
                if !keyerCommittedText.hasSuffix(" ") {
                    keyerCommittedText += " "
                    morseDecodedText = keyerCommittedText
                }
                telegraphQueue.append((on: false, ms: 320))
                startTelegraphIfNeeded()
                return true
            }
            guard let ch = MorseTable.char(forKeyCode: keyCode), let code = MorseTable.map[ch] else { return true }
            for e in code {
                telegraphQueue.append((on: true, ms: e == "." ? 65 : 195))
                telegraphQueue.append((on: false, ms: 65))
            }
            if telegraphQueue.last?.on == false { telegraphQueue.removeLast() }
            telegraphQueue.append((on: false, ms: 195))
            keyerCommittedText = String((keyerCommittedText + String(ch)).suffix(32))
            morseDecodedText = keyerCommittedText
            startTelegraphIfNeeded()
        }
        return true
    }

    private func scheduleMorseAutoDecode() {
        lastKeyerTapAt = Date()
    }

    func resetMorsePractice() {
        telegraphQueue.removeAll()
        keyerBuffer = ""
        keyerCommittedText = ""
        morseDecodedText = ""
        isTelegraphPlaying = false
        lastKeyerTapAt = nil
        telegraphQueue.removeAll()
    }

    private func startTelegraphIfNeeded() {
        guard !isTelegraphPlaying, !telegraphQueue.isEmpty else { return }
        isTelegraphPlaying = true
        telegraphTick()
    }

    private func telegraphTick() {
        guard !telegraphQueue.isEmpty, activeMode == .morse else {
            isTelegraphPlaying = false
            return
        }
        let segment = telegraphQueue.removeFirst()
        if segment.on {
            let buf = segment.ms > 120 ? morseDashBuffer : morseDotBuffer
            if let buf { playBuffer(buf, gain: 0.85) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + segment.ms / 1000.0) { [weak self] in
            self?.telegraphTick()
        }
    }

    // MARK: - Lo-Fi TypeBeat

    private func handleLofiKey(keyCode: Int64, isRepeat: Bool, gainScale: Float) {
        loadSoundBanksIfNeeded(for: .lofi)
        let now = Date()
        // Quantize to 16th-note grid of 92 BPM (16th note = 60 / (92*4) = 0.163s)
        let stepDuration = 60.0 / (bpm * 4)
        let nextStepTime: Date
        if let scheduled = nextBeatTime, scheduled.timeIntervalSince(now) > -0.04 {
            nextStepTime = scheduled
            beatStep += 1
            nextBeatTime = scheduled.addingTimeInterval(stepDuration)
        } else {
            nextStepTime = now.addingTimeInterval(0.012) // immediate start
            beatStep = 1
            nextBeatTime = now.addingTimeInterval(stepDuration)
        }

        let step = beatStep % 16
        let delayMs = max(0, nextStepTime.timeIntervalSince(now) * 1000)

        // Schedule percussion groove + note on beat
        let schedulePlay: (AVAudioPCMBuffer?, Float) -> Void = { [weak self] buf, gain in
            guard let self, let buf else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + delayMs / 1000.0) { [weak self] in
                guard let self, self.activeMode == .lofi else { return }
                self.playBuffer(buf, gain: gain)
            }
        }

        if keyCode == 49 { // Space: snare + warm chord stab
            schedulePlay(lofiSnare, 0.95)
            let chord = lofiChords[(beatStep / 16) % max(1, lofiChords.count)]
            schedulePlay(chord, 0.9)
        } else if keyCode == 36 || keyCode == 76 { // Return: full chord progression advance + hat open
            let chord = lofiChords[(beatStep / 4) % max(1, lofiChords.count)]
            schedulePlay(chord, 1.0)
            schedulePlay(lofiHatOpen, 0.8)
        } else if keyCode == 51 { // Backspace: kick drop (filters out a note)
            schedulePlay(lofiKick, 1.0)
        } else {
            // Letter keys: pick note from scale on 16th grid, alternate kick & closed hats for groove
            if step % 8 == 0 {
                schedulePlay(lofiKick, 0.85)
            } else if step % 4 == 2 {
                schedulePlay(lofiSnare, 0.55)
            } else if step % 2 == 0 {
                schedulePlay(lofiHatClosed, 0.75)
            }
            if !isRepeat || step % 4 == 0 {
                if let note = lofiNotes[keyCode] ?? lofiNotes.values.randomElement() {
                    schedulePlay(note, Float.random(in: 0.45...0.75) * gainScale)
                }
            }
        }

        // Keep a gentle vinyl groove ticking for 4 beats after last keystroke, then fade out naturally
        lofiIdleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.lofiAutoGroove() }
        }
        lofiIdleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private var lofiAutoBars = 0
    private func lofiAutoGroove() {
        guard activeMode == .lofi else { return }
        loadSoundBanksIfNeeded(for: .lofi)
        if lofiAutoBars >= 4 {
            lofiAutoBars = 0
            nextBeatTime = nil
            beatStep = 0
            return
        }
        let stepDur = 60.0 / bpm
        let currentBar = lofiAutoBars
        for beat in 0..<4 {
            let offset = Double(beat) * stepDur
            DispatchQueue.main.asyncAfter(deadline: .now() + offset) { [weak self] in
                guard let self, self.activeMode == .lofi else { return }
                if beat % 2 == 0, let k = self.lofiKick { self.playBuffer(k, gain: Float(0.65 * (1.0 - Double(currentBar) * 0.2))) }
                if let h = self.lofiHatClosed { self.playBuffer(h, gain: 0.4) }
            }
        }
        if !lofiChords.isEmpty {
            let chord = lofiChords[currentBar % lofiChords.count]
            DispatchQueue.main.asyncAfter(deadline: .now()) { [weak self] in
                guard let self, self.activeMode == .lofi else { return }
                self.playBuffer(chord, gain: Float(0.6 * (1.0 - Double(currentBar) * 0.2)))
            }
        }
        lofiAutoBars += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + stepDur * 4) { [weak self] in
            self?.lofiAutoGroove()
        }
    }

    // MARK: - Cursor Pan helper

    func cursorPanFor(keyCode: Int64) -> Float {
        cursorPan.pan(forKeyCode: keyCode)
    }

    // MARK: - Speaker Guard (CoreAudio Transport Type)

    /** Returns true if current output is built-in speakers (or user-selected device is speakers) so we should mute. */
    nonisolated static func isExternalSpeakerOutput(activeDeviceID: AudioObjectID?) -> Bool {
        guard let dev = activeDeviceID, dev != kAudioObjectUnknown else {
            // Fall back to default system output
            var defaultDev = AudioObjectID(kAudioObjectUnknown)
            var size = UInt32(MemoryLayout<AudioObjectID>.size)
            var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &defaultDev) == noErr else { return false }
            return isExternalSpeakerOutput(activeDeviceID: defaultDev)
        }
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(dev, &address, 0, nil, &size, &transport) == noErr else { return false }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return true   // Internal speakers
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return true // Monitor speakers
        case kAudioDeviceTransportTypeAirPlay: return true    // AirPlay speaker
        default: return false                                 // Bluetooth / USB / Jack / Continuity => headphones or external DAC, safe to play
        }
    }

    // MARK: - Playback bridge into SoundPlayer's audio engine

    /// Set by AppController at startup so the engine schedules buffers directly on SoundPlayer's queue
    var bufferPlayer: ((_ buffer: AVAudioPCMBuffer, _ gain: Float, _ pitchRate: Double, _ pan: Float, _ duration: Double?) -> Void)?

    private func playBuffer(_ buffer: AVAudioPCMBuffer, gain: Float = 1.0, pitchRate: Double = 1.0, pan: Float = 0, loop: Bool = false, fixedDuration: Double? = nil) {
        _ = loop
        bufferPlayer?(buffer, gain, pitchRate, pan, fixedDuration)
    }

    // MARK: - Paw & Overlay management

    private func startDecayTimer() {
        if decayTimer != nil || decayTimerStarted { return }
        decayTimerStarted = true
        let timer = Timer(timeInterval: 1.0 / 45.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.decayPaws() }
        }
        RunLoop.main.add(timer, forMode: .common)
        decayTimer = timer
    }

    private var decayTimerStarted = false

    func ensureOverlayTimerRunning() {
        startDecayTimer()
        if overlaySyncTimer == nil {
            let t = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.syncOverlayState() }
            }
            RunLoop.main.add(t, forMode: .common)
            overlaySyncTimer = t
        }
        setupOverlayWindowIfNeeded()
    }

    func triggerPawPress() {
        startDecayTimer()
        if bongoLeft { leftPawPress = 1.0 } else { rightPawPress = 1.0 }
        bongoLeft.toggle()
    }

    private func decayPaws() {
        // Morse telegraph key auto-decode after 0.5s silence (synchronous on MainActor — zero race conditions)
        if !keyerBuffer.isEmpty, let lastTap = lastKeyerTapAt, Date().timeIntervalSince(lastTap) >= 0.5 {
            let symbol = keyerBuffer
            keyerBuffer = ""
            lastKeyerTapAt = nil
            let decoded = MorseTable.decode(symbol).map(String.init) ?? "?"
            keyerCommittedText = String((keyerCommittedText + decoded).suffix(32))
            morseDecodedText = keyerCommittedText
        }

        let hasWork = leftPawPress > 0 || rightPawPress > 0 || overlayModel.floatLife > 0 || overlayModel.toastLife > 0
            || overlayModel.meritCount != meritCount || overlayModel.meritToday != meritToday
            || overlayModel.syncedMode != activeMode || overlayModel.morseText != morseDecodedText
            || overlayModel.toast != toastText || overlayModel.isTemporaryArcade != isArcadeTemporary
        leftPawPress = max(0, leftPawPress - 0.12)
        rightPawPress = max(0, rightPawPress - 0.12)
        if activeMode == .woodenFish && meritCount != overlayModel.meritCount {
            overlayModel.meritCount = meritCount
            overlayModel.meritToday = meritToday
        }
        // Fade merit float
        if overlayModel.floatLife > 0 {
            overlayModel.floatLife = max(0, overlayModel.floatLife - 0.03)
            if overlayModel.floatLife == 0 { overlayModel.meritText = "" }
        }
        if overlayModel.toastLife > 0 {
            overlayModel.toastLife = max(0, overlayModel.toastLife - 0.008)
        }
        overlayModel.syncedMode = activeMode
        overlayModel.isTemporaryArcade = isArcadeTemporary
        overlayModel.pawL = leftPawPress
        overlayModel.pawR = rightPawPress
        overlayModel.morseText = morseDecodedText
        overlayModel.toast = toastText
    }

    private func syncOverlayState() {
        if activeMode != .normal || isArcadeTemporary || overlayModel.floatLife > 0 || overlayModel.toastLife > 0 {
            ensureOverlayWindowVisible()
        } else {
            overlayWindow?.orderOut(nil)
        }
    }

    private func stopMeritOverlayTimer() {
        overlayWindow?.orderOut(nil)
    }

    private func showMeritOverlay(amount: Int) {
        ensureOverlayWindowVisible()
        overlayModel.meritText = "功德 +\(amount)"
        overlayModel.floatLife = 1.0
        overlayModel.meritCount = meritCount
        overlayModel.meritToday = meritToday
        overlayModel.showMascot = true
        _ = amount
    }

    func showToastFromController(_ text: String) { showToast(text) }

    func simulateDemoTap() {
        loadSoundBanksIfNeeded()
        switch activeMode {
        case .woodenFish:
            if let f = fishSounds.first { playBuffer(f) }
            addMerit(1)
        case .mahjong:
            if let m = mahjongSounds.first { playBuffer(m) }
        case .abacus:
            if let a = abacusSounds.first { playBuffer(a) }
        case .beads:
            if let b = prayerBeadsSounds.first { playBuffer(b) }
        case .lofi:
            handleLofiKey(keyCode: 31, isRepeat: false, gainScale: 1)
        case .morse:
            // Demonstrate 'OK' in Morse
            telegraphQueue.removeAll()
            for ch in "OK" {
                guard let code = MorseTable.map[ch] else { continue }
                for e in code {
                    telegraphQueue.append((true, e == "." ? 60 : 180))
                    telegraphQueue.append((false, 60))
                }
                telegraphQueue.append((false, 150))
            }
            telegraphQueue.append((false, 150))
            startTelegraphIfNeeded()
        case .arcade:
            if let o = arcadeBank?.oneUp { playBuffer(o) }
        case .typewriter:
            _ = handleTypewriterEvent(keyCode: 40, isDown: true, isRepeat: false)
            if let bell = typewriterBank?.bell { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.playBuffer(bell) } }
        case .normal:
            break
        }
        triggerPawPress()
    }

    private func showToast(_ text: String) {
        toastText = text
        toastKey += 1
        overlayModel.toast = text
        overlayModel.toastLife = 1.0
        ensureOverlayWindowVisible()
        startDecayTimer()
    }

    private func setupOverlayWindowIfNeeded() {
        guard overlayWindow == nil else { return }
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 280, height: 130),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: MeritOverlayView(model: overlayModel))
        overlayWindow = panel
    }

    private func ensureOverlayWindowVisible() {
        ensureOverlayWindowIfNeeded()
        setupOverlayWindowIfNeeded()
        guard let panel = overlayWindow, let screen = NSScreen.main else { return }
        let frame = screen.visibleFrame
        // Position top-right below menu bar, clear of dock icons
        let origin = NSPoint(x: frame.maxX - 300, y: frame.maxY - 138)
        panel.setFrameOrigin(origin)
        if !panel.isVisible { panel.orderFront(nil) }
    }

    private func ensureOverlayWindowIfNeeded() {
        setupOverlayWindowIfNeeded()
    }

    var bongoLeftPress: CGFloat { leftPawPress }
    var bongoRightPress: CGFloat { rightPawPress }
}

/** Lightweight shared state object for the non-activating overlay (avoiding @Observable cross-thread issues). */
final class OverlayState: ObservableObject {
    @Published var meritText: String = ""
    @Published var meritCount: Int = 0
    @Published var meritToday: Int = 0
    @Published var floatLife: Double = 0
    @Published var toast: String = ""
    @Published var toastLife: Double = 0
    @Published var pawL: CGFloat = 0
    @Published var pawR: CGFloat = 0
    @Published var morseText: String = ""
    @Published var syncedMode: PlayMode = .normal
    @Published var isTemporaryArcade: Bool = false
    @Published var showMascot: Bool = false
}


struct MeritOverlayView: View {
    @ObservedObject var model: OverlayState

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.clear
            VStack(alignment: .trailing, spacing: 8) {
                // Wooden fish or mascot status card
                if model.syncedMode == .woodenFish {
                    HStack(spacing: 12) {
                        WoodenFishIconView(size: 54)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("今日功德 \(model.meritToday)").font(.system(size: 15, weight: .bold, design: .rounded))
                            Text("累计 \(model.meritCount)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(.ultraThinMaterial))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.orange.opacity(0.35)))
                }

                if model.floatLife > 0 && !model.meritText.isEmpty {
                    Text(model.meritText)
                        .font(.system(size: 22, weight: .heavy, design: .rounded))
                        .foregroundStyle(.orange)
                        .shadow(color: .white.opacity(0.8), radius: 2)
                        .opacity(model.floatLife)
                        .offset(y: -CGFloat((1 - model.floatLife) * 34))
                }

                if model.toastLife > 0 && !model.toast.isEmpty {
                    Text(model.toast)
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Capsule().fill(.ultraThinMaterial))
                        .overlay(Capsule().strokeBorder(Color.orange.opacity(0.4)))
                        .opacity(min(1, model.toastLife * 2))
                }

                if model.syncedMode == .morse && !model.morseText.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("MORSE 电文").font(.caption2.weight(.bold)).foregroundStyle(.orange)
                        Text(model.morseText).font(.system(size: 16, design: .monospaced).monospacedDigit())
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(.ultraThinMaterial))
                }
            }
            .padding(4)
        }
        .frame(width: 280, height: 130, alignment: .topTrailing)
        .allowsHitTesting(false)
    }
}

struct WoodenFishIconView: View {
    var size: CGFloat = 54
    var body: some View {
        ZStack {
            Circle().fill(Color(red: 0.66, green: 0.37, blue: 0.17)).frame(width: size * 0.82, height: size * 0.76)
            Ellipse().fill(Color(red: 0.86, green: 0.58, blue: 0.3)).frame(width: size * 0.76, height: size * 0.65).offset(y: -size * 0.04)
            RoundedRectangle(cornerRadius: 2).fill(Color(red: 0.32, green: 0.16, blue: 0.07))
                .frame(width: size * 0.34, height: size * 0.08).offset(y: size * 0.06)
        }
        .frame(width: size, height: size)
    }
}
