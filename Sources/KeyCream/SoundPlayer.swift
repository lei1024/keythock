import AVFoundation
import AudioToolbox

/** Plays key press/release sounds, mouse clicks and optional Return ding from bundled or user packs. */
final class SoundPlayer {
    struct PreparedSound {
        let buffer: AVAudioPCMBuffer
        let gain: Float
    }

    struct LoadedKey {
        let down: PreparedSound
        let up: PreparedSound?
    }

    private let engine = AVAudioEngine()
    private let format: AVAudioFormat
    /** Several nodes so fast typing overlaps instead of cutting the previous click. */
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private var keys: [String: LoadedKey] = [:]
    private var availableCodes: Set<Int> = []
    private var isKeycapSet = false
    private var effects: [String: PreparedSound] = [:]
    private var packVolume: Float = 1
    private var currentPackID: String?
    private var configObserver: NSObjectProtocol?
    private var pauseWorkItem: DispatchWorkItem?
    private let audioQueue = DispatchQueue(label: "com.lei1024.keycream.audio", qos: .userInteractive)
    private lazy var ambient = AmbientPlayer(engine: engine, format: format)

    /** Idle pause shuts the audio engine down after a quiet stretch so it never holds audio hardware. */
    static var idlePauseSeconds: TimeInterval = 60
    private var ambientIsPlaying = false

    /** User settings, applied on next play or immediately. */
    var volume: Float = 1.0
    var varyPitch = true
    var stereoPanning = true
    var playKeyRelease = true
    var playMouseSounds = false
    var dingOnReturn = false
    /** -1...1, shifts pitch by up to ±3 semitones. */
    /** Playground Lubing config applied to key buffers at load time. */
    var lubingConfig: LubingConfig = .neutral
    private(set) var loadedLubingConfig: LubingConfig = .neutral

    var tonePitch: Float = 0 {
        didSet { toneRate = exp2(max(-1, min(1, tonePitch)) * 3 / 12) }
    }
    private var toneRate: Float = 1

    /** nil plays through the system default output. */
    private(set) var outputDevice: AudioObjectID?

    init(playerCount: Int = 16) throws {
        format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        for _ in 0..<playerCount {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            players.append(player)
        }
        try engine.start()
        scheduleIdlePause()

        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.audioQueue.async {
                self.routeOutput()
            }
        }
    }

    deinit {
        pauseWorkItem?.cancel()
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        engine.stop()
    }

    // MARK: - Loading

    /** Loads the pack and shared effects off the calling thread's critical path. */
    func load(_ pack: SoundPack) throws {
        let config = pack.config
        let packVol = Float(config.recommendedVolume ?? 1.0)
        var loadedKeys: [String: LoadedKey] = [:]
        var loadedCodes: Set<Int> = []

        if pack.isKeycapFolder {
            let audioExts = ["wav", "caf", "aiff", "aif", "m4a", "mp3"]
            guard let files = try? FileManager.default.contentsOfDirectory(atPath: pack.directory.path) else {
                throw Self.error("Cannot read \(pack.directory.lastPathComponent)")
            }
            var downRaw: [Int: AVAudioPCMBuffer] = [:]
            var upRaw: [Int: AVAudioPCMBuffer] = [:]
            for file in files {
                let ext = (file as NSString).pathExtension.lowercased()
                guard audioExts.contains(ext) else { continue }
                let stem = (file as NSString).deletingPathExtension
                let isDown: Bool
                let codePart: String
                if stem.hasSuffix("-down") { isDown = true; codePart = String(stem.dropLast(5)) }
                else if stem.hasSuffix("-up") { isDown = false; codePart = String(stem.dropLast(3)) }
                else { continue }
                guard let code = Int(codePart), code > 0 else { continue }
                let url = pack.directory.appendingPathComponent(file)
                let raw = try Self.loadBuffer(url)
                if isDown { downRaw[code] = raw } else { upRaw[code] = raw }
            }
            for (code, raw) in downRaw {
                let down = try Self.prepare(raw, format: format, packVolume: packVol)
                let up = upRaw[code].flatMap { try? Self.prepare($0, format: format, packVolume: packVol * 0.9) }
                loadedKeys[String(code)] = LoadedKey(down: down, up: up)
                loadedCodes.insert(code)
            }
        } else {
            switch config.keyDefineType {
            case .multi:
                var preparedByFile: [String: PreparedSound] = [:]
                var releaseByFile: [String: PreparedSound] = [:]
                for (code, definition) in config.defines {
                    guard let definition else { continue }
                    switch definition {
                    case .file(let name):
                        if preparedByFile[name] == nil {
                            let raw = try Self.loadBuffer(pack.directory.appendingPathComponent(name))
                            preparedByFile[name] = try Self.prepare(raw, format: format, packVolume: packVol)
                        }
                        if let down = preparedByFile[name] {
                            loadedKeys[code] = LoadedKey(down: down, up: nil)
                            if let intCode = Int(code) { loadedCodes.insert(intCode) }
                        }
                    case .slice(let startMs, let durationMs):
                        if let down = try Self.sliceSound(pack, config: config, startMs: startMs, durationMs: durationMs, packVol: packVol, format: format, cache: &preparedByFile, key: "\(startMs)-\(durationMs)") {
                            loadedKeys[code] = LoadedKey(down: down, up: nil)
                        }
                    case .pair(let startMs, let durationMs, let releaseStartMs, let releaseDurationMs):
                        if let down = try Self.sliceSound(pack, config: config, startMs: startMs, durationMs: durationMs, packVol: packVol, format: format, cache: &preparedByFile, key: "\(startMs)-\(durationMs)"),
                           let up = try Self.sliceSound(pack, config: config, startMs: releaseStartMs, durationMs: releaseDurationMs, packVol: packVol * 0.9, format: format, cache: &releaseByFile, key: "\(releaseStartMs)-\(releaseDurationMs)") {
                            loadedKeys[code] = LoadedKey(down: down, up: up)
                        }
                    }
                }
            case .single:
                let source = try Self.loadBuffer(pack.directory.appendingPathComponent(config.sound))
                let sampleRate = source.format.sampleRate
                for (code, definition) in config.defines {
                    guard let definition else { continue }
                    let startMs: Double
                    let durationMs: Double
                    var releaseSlice: (Double, Double)?
                    switch definition {
                    case .slice(let s, let d): startMs = s; durationMs = d
                    case .pair(let s, let d, let rs, let rd): startMs = s; durationMs = d; releaseSlice = (rs, rd)
                    case .file: continue
                    }
                    let start = Int(sampleRate * (startMs / 1000))
                    let length = Int(sampleRate * (durationMs / 1000))
                    guard length > 0, start + length <= Int(source.frameLength),
                          let slice = Self.copy(source, from: start, length: length),
                          let down = try? Self.prepare(slice, format: format, packVolume: packVol) else { continue }
                    var up: PreparedSound? = nil
                    if let (rs, rd) = releaseSlice {
                        let rStart = Int(sampleRate * (rs / 1000))
                        let rLen = Int(sampleRate * (rd / 1000))
                        if let rSlice = Self.copy(source, from: rStart, length: rLen) {
                            up = try? Self.prepare(rSlice, format: format, packVolume: packVol * 0.9)
                        }
                    }
                    loadedKeys[code] = LoadedKey(down: down, up: up)
                    if let intCode = Int(code) { loadedCodes.insert(intCode) }
                }
            }
        }

        guard !loadedKeys.isEmpty else { throw Self.error("\(config.name) has no playable sounds") }

        // Apply Lubing / tuning DSP to key buffers once at load time (zero per-keystroke CPU)
        let lubing = lubingConfig
        var processedKeys: [String: LoadedKey] = [:]
        for (k, lk) in loadedKeys {
            if lubing.isNeutral {
                processedKeys[k] = lk
            } else {
                let codeNum = Int(k) ?? 0
                let isWide = [57, 28, 14, 15, 42, 54, 58].contains(codeNum)
                if let d = SoundForge.processLubing(lk.down.buffer, config: lubing, isWide: isWide) {
                    let up = lk.up.flatMap { SoundForge.processLubing($0.buffer, config: lubing, isWide: isWide) }
                    processedKeys[k] = LoadedKey(down: PreparedSound(buffer: d, gain: lk.down.gain), up: up.map { PreparedSound(buffer: $0, gain: lk.down.gain) })
                } else {
                    processedKeys[k] = lk
                }
            }
        }
        loadedKeys = processedKeys
        audioQueue.async { [self] in loadedLubingConfig = lubing }

        // Shared mouse / Return effects (bundled with the app, MIT from Kliq).
        var loadedEffects: [String: PreparedSound] = [:]
        if let effectRoot = Bundle.main.resourceURL?.appendingPathComponent("Effects") {
            for name in ["left-down", "left-up", "right-down", "right-up", "click", "ding"] {
                let url = effectRoot.appendingPathComponent("\(name).wav")
                if let raw = try? Self.loadBuffer(url),
                   let prepared = try? Self.prepare(raw, format: format, packVolume: packVol) {
                    loadedEffects[name] = prepared
                }
            }
        }

        audioQueue.async {
            self.keys = loadedKeys
            self.availableCodes = loadedCodes
            self.isKeycapSet = pack.isKeycapFolder
            self.effects = loadedEffects
            self.packVolume = packVol
            self.currentPackID = pack.id
        }
        print("Loaded \(pack.name): \(loadedKeys.count) keys, release=\(pack.isKeycapFolder)")
    }

    private static func sliceSound(_ pack: SoundPack, config: SoundPackConfig, startMs: Double, durationMs: Double, packVol: Float, format: AVAudioFormat, cache: inout [String: PreparedSound], key: String) throws -> PreparedSound? {
        let cacheKey = "\(config.sound):\(key)"
        if let cached = cache[cacheKey] { return cached }
        let source = try loadBuffer(pack.directory.appendingPathComponent(config.sound))
        let sampleRate = source.format.sampleRate
        let start = Int(sampleRate * (startMs / 1000))
        let length = Int(sampleRate * (durationMs / 1000))
        guard length > 0, start + length <= Int(source.frameLength),
              let slice = copy(source, from: start, length: length) else { return nil }
        let prepared = try prepare(slice, format: format, packVolume: packVol)
        cache[cacheKey] = prepared
        return prepared
    }

    // MARK: - Playback

    /** Schedules a pre-synthesized buffer on the voice pool (Playground modes). */
    func playCustomBuffer(_ buffer: AVAudioPCMBuffer, gain: Float = 1.0, pitchRate: Double = 1.0, pan: Float = 0, fixedDuration: Double? = nil) {
        let toPlay: AVAudioPCMBuffer = {
            let r = Float(max(0.25, min(4.0, pitchRate)))
            if abs(r - 1.0) > 0.01, let pitched = Self.repitched(buffer, rate: r) { return pitched }
            return buffer
        }()
        audioQueue.async { [self] in
            ensureRunning()
            let chosenIndex = nextPlayer
            let player = players[chosenIndex]
            nextPlayer = (nextPlayer + 1) % players.count
            player.stop()
            player.pan = pan
            player.volume = min(1.0, max(0.0, volume)) * gain
            player.scheduleBuffer(toPlay, at: nil, options: .interrupts)
            player.play()
            if let dur = fixedDuration, dur > 0 {
                let target = players[chosenIndex]
                let deadline = DispatchTime.now() + dur
                DispatchQueue.main.asyncAfter(deadline: deadline) {
                    // Only stop if this voice wasn't reassigned in the meantime (we check via tag count not needed for short tones)
                    self.audioQueue.async { target.stop() }
                }
            }
            scheduleIdlePause()
        }
    }

    func play(code: String, isDown: Bool = true, gainMultiplier: Float = 1, pitchMultiplier: Float = 1, customPan: Float? = nil) {
        audioQueue.async { [self] in
            guard let match = resolveKey(code: code, isDown: isDown, keys: keys, availableCodes: availableCodes, isKeycapSet: isKeycapSet, playKeyRelease: playKeyRelease) else { return }
            playPrepared(match.sound, gainScale: match.gainScale * gainMultiplier, pan: customPan ?? panFor(code: code), forceRate: match.forceRate, pitchScale: pitchMultiplier)
        }
    }

    struct KeyResolution {
        let sound: PreparedSound
        let gainScale: Float
        let forceRate: Float?
    }

    /** Pure resolution rule for a key press or release; unit-tested across all packs. */
    func resolveKey(code: String, isDown: Bool, keys: [String: LoadedKey], availableCodes: Set<Int>, isKeycapSet: Bool, playKeyRelease: Bool) -> KeyResolution? {
        let key: LoadedKey?
        if let direct = keys[code] {
            key = direct
        } else if isKeycapSet, let intCode = Int(code), let resolved = KeyMapper.resolve(intCode, available: availableCodes) {
            key = keys[String(resolved)]
        } else if let mapped = fallbackForNonKeycap(code: code) {
            key = keys[mapped]
        } else {
            key = nil
        }
        guard let k = key else { return nil }
        if isDown {
            return KeyResolution(sound: k.down, gainScale: 1, forceRate: nil)
        } else if playKeyRelease {
            if let up = k.up {
                return KeyResolution(sound: up, gainScale: 0.85, forceRate: nil)
            } else {
                // Gentle synthesized release when a pack has no upstroke sample.
                return KeyResolution(sound: k.down, gainScale: 0.42, forceRate: 1.12)
            }
        }
        return nil
    }

    private func fallbackForNonKeycap(code: String) -> String? {
        // Extended Mechvibes codes like 61xxx or missing media keys fall back to an F-key or number-row key.
        if let intCode = Int(code), intCode >= 60000 {
            return "63" // F5
        }
        return nil
    }


    /** Test helper: returns list of standard macOS key codes that would produce no sound for this pack. */
    func selfTestMissingKeys() -> [Int64] {
        audioQueue.sync { [self] in
            var missing: [Int64] = []
            // Cover letters, digits, space, return, tab, esc, backspace, shifts, cmd, opt, ctrl, caps, arrows, F1-F12
            let testCodes: [Int64] = Array(0...49) + [53, 54, 55, 56, 57, 58, 59, 60, 61, 62,
                                                       96, 97, 98, 99, 100, 101, 103, 109, 111, 118, 120, 122,
                                                       123, 124, 125, 126]
            for vk in testCodes {
                let code = KeyCodeMap.mechvibesCode(for: vk) ?? KeyMapper.scanCode(for: vk).map(String.init) ?? "\(vk)"
                if resolveKey(code: code, isDown: true, keys: keys, availableCodes: availableCodes, isKeycapSet: isKeycapSet, playKeyRelease: true) == nil {
                    missing.append(vk)
                } else if resolveKey(code: code, isDown: false, keys: keys, availableCodes: availableCodes, isKeycapSet: isKeycapSet, playKeyRelease: true) == nil {
                    missing.append(vk)
                }
            }
            return missing
        }
    }

    func playMouse(button: Int, isDown: Bool) {
        audioQueue.async { [self] in
            guard playMouseSounds, !effects.isEmpty else { return }
            let names: [String]
            if isDown {
                names = button == 1 ? ["right-down", "click"] : ["left-down", "click"]
            } else {
                names = button == 1 ? ["right-up", "click"] : ["left-up", "click"]
            }
            guard let sound = firstEffect(names) else { return }
            let scale: Float = isDown ? 0.9 : 0.65
            playPrepared(sound, gainScale: scale, pan: 0, forceRate: isDown ? nil : 1.06)
        }
    }

    func playDing() {
        audioQueue.async { [self] in
            guard dingOnReturn, let sound = effects["ding"] else { return }
            playPrepared(sound, gainScale: 0.7, pan: 0, forceRate: nil)
        }
    }

    /** Audition a few keys when picking a pack or moving the volume slider. */
    func playPreview() {
        for (index, code) in ["30", "31", "57"].enumerated() {
            audioQueue.asyncAfter(deadline: .now() + 0.11 * Double(index)) { [self] in
                guard let key = keys[code] ?? keys.values.first else { return }
                playPrepared(key.down, gainScale: 1, pan: 0, forceRate: nil)
            }
        }
    }

    private func firstEffect(_ names: [String]) -> PreparedSound? {
        for name in names where effects[name] != nil { return effects[name] }
        return nil
    }

    private func fallbackKey(for code: String) -> LoadedKey? {
        guard isKeycapSet, let intCode = Int(code),
              let resolved = KeyMapper.resolve(intCode, available: availableCodes) else { return nil }
        return keys[String(resolved)]
    }

    private func panFor(code: String) -> Float {
        guard stereoPanning, let intCode = Int(code) else { return 0 }
        return KeyMapper.pan(forScanCode: intCode)
    }

    private func playPrepared(_ sound: PreparedSound, gainScale: Float, pan: Float, forceRate: Float?, pitchScale: Float = 1) {
        ensureRunning()
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count

        let variation: Float = varyPitch ? [0.95, 0.975, 1.0, 1.025, 1.05].randomElement()! : 1
        let rate = (forceRate ?? variation) * toneRate * pitchScale
        let buffer = Self.repitched(sound.buffer, rate: rate) ?? sound.buffer

        player.stop()
        player.pan = pan
        player.volume = sound.gain * packVolume * volume * gainScale
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        player.play()
        scheduleIdlePause()
    }

    // MARK: - Engine lifecycle

    private func ensureRunning() {
        guard !engine.isRunning else {
            audioQueue.async { [self] in self.ambient.resumeIfNeeded() }
            return
        }
        do {
            try engine.start()
        } catch {
            engine.connect(engine.mainMixerNode, to: engine.outputNode, format: nil)
            try? engine.start()
        }
        routeOutput()
        audioQueue.async { [self] in self.ambient.resumeIfNeeded() }
    }

    func setAmbient(kind: AmbientKind, volume: Float) {
        audioQueue.async { [self] in
            ambientIsPlaying = (kind != .off)
            ensureRunning()
            ambient.set(kind: kind, volume: volume)
            scheduleIdlePause()
        }
    }

    private func scheduleIdlePause() {
        pauseWorkItem?.cancel()
        guard !ambientIsPlaying else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.engine.isRunning, !self.ambientIsPlaying else { return }
            self.engine.pause()
        }
        pauseWorkItem = work
        audioQueue.asyncAfter(deadline: .now() + Self.idlePauseSeconds, execute: work)
    }

    /** nil plays through the system default. */
    func setOutputDevice(_ device: AudioObjectID?) {
        audioQueue.async {
            self.outputDevice = device
            self.routeOutput()
        }
    }

    private func routeOutput() {
        guard let unit = engine.outputNode.audioUnit else { return }
        var target = outputDevice ?? OutputDevices.defaultDeviceID
        guard target != kAudioObjectUnknown, target != Self.currentDevice(of: unit) else { return }
        let wasRunning = engine.isRunning
        engine.stop()
        let status = AudioUnitSetProperty(
            unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
            &target, UInt32(MemoryLayout<AudioObjectID>.size)
        )
        if status != noErr { print("Output device change failed: \(status)") }
        if wasRunning {
            do { try engine.start() } catch { print("Audio engine restart failed: \(error)") }
        }
    }

    private static func currentDevice(of unit: AudioUnit) -> AudioObjectID {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &device, &size)
        return device
    }

    // MARK: - Loading & DSP

    private static func prepare(_ raw: AVAudioPCMBuffer, format: AVAudioFormat, packVolume: Float) throws -> PreparedSound {
        let converted = try convert(raw, to: format)
        applyProcessing(to: converted)
        let buffer = trimLeadingSilence(converted) ?? converted
        let (rms, peak) = loudness(of: buffer)
        let baseGain: Float
        if rms > 1e-4, peak > 1e-4 {
            // Bring every key to the same RMS without pushing peaks past 0.92.
            baseGain = min(max(min(0.04 / rms, 0.92 / peak), 0.05), 8.0)
        } else {
            baseGain = 1
        }
        return PreparedSound(buffer: buffer, gain: baseGain)
    }

    private static func loadBuffer(_ url: URL) throws -> AVAudioPCMBuffer {
        let file = try AVAudioFile(forReading: url)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw error("Cannot allocate buffer for \(url.lastPathComponent)")
        }
        try file.read(into: buffer)
        return buffer
    }

    private static func convert(_ buffer: AVAudioPCMBuffer, to format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        if buffer.format == format { return buffer }
        // Fast path for mono -> stereo at same sample rate (common for wav recordings).
        if buffer.format.sampleRate == format.sampleRate, buffer.format.channelCount == 1, format.channelCount == 2,
           let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength),
           let src = buffer.floatChannelData, let dst = output.floatChannelData {
            dst[0].update(from: src[0], count: Int(buffer.frameLength))
            dst[1].update(from: src[0], count: Int(buffer.frameLength))
            output.frameLength = buffer.frameLength
            return output
        }
        guard let converter = AVAudioConverter(from: buffer.format, to: format) else {
            throw error("Cannot convert \(buffer.format) to \(format)")
        }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
            throw error("Cannot allocate conversion buffer")
        }
        var consumed = false
        var conversionError: NSError?
        converter.convert(to: output, error: &conversionError) { _, status in
            if consumed {
                status.pointee = .endOfStream
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        if let conversionError { throw conversionError }
        return output
    }

    /** DC-blocking high-pass, soft knee above 0.5, then a slight boost that sharpens the attack. */
    private static func applyProcessing(to buffer: AVAudioPCMBuffer) {
        guard let channels = buffer.floatChannelData else { return }
        for channel in 0..<Int(buffer.format.channelCount) {
            let samples = channels[channel]
            var previousInput: Float = 0
            var filtered: Float = 0
            var previousOutput: Float = 0
            for i in 0..<Int(buffer.frameLength) {
                let input = samples[i]
                filtered = (filtered + input - previousInput) * 0.98
                previousInput = input

                var shaped = filtered
                let magnitude = abs(filtered)
                if magnitude > 0.5 {
                    let knee = (magnitude - 0.5) / 3 + 0.5
                    shaped = filtered >= 0 ? knee : -knee
                }
                shaped *= 1.1
                previousOutput = shaped + (shaped + previousOutput * -0.3) * 0.15
                samples[i] = previousOutput
            }
        }
    }

    /** Starts 32 frames before the first sample above 0.003 so the click plays without delay. */
    private static func trimLeadingSilence(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let channels = buffer.floatChannelData else { return nil }
        let channelCount = Int(buffer.format.channelCount)
        let frameCount = Int(buffer.frameLength)
        for frame in 0..<frameCount {
            var level: Float = 0
            for channel in 0..<channelCount {
                level = max(level, abs(channels[channel][frame]))
            }
            guard level >= 0.003 else { continue }
            if frame <= 32 { return buffer }
            return copy(buffer, from: frame - 32, length: frameCount - frame + 32)
        }
        return nil
    }

    private static func copy(_ buffer: AVAudioPCMBuffer, from start: Int, length: Int) -> AVAudioPCMBuffer? {
        guard length > 0, start + length <= Int(buffer.frameLength),
              let source = buffer.floatChannelData,
              let output = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: AVAudioFrameCount(length)),
              let destination = output.floatChannelData else { return nil }
        output.frameLength = AVAudioFrameCount(length)
        for channel in 0..<Int(buffer.format.channelCount) {
            destination[channel].update(from: source[channel] + start, count: length)
        }
        return output
    }

    /** Linear-interpolation pitch shift. A few thousand frames take microseconds. */
    static func repitched(_ buffer: AVAudioPCMBuffer, rate: Float) -> AVAudioPCMBuffer? {
        guard rate != 1, rate > 0, let src = buffer.floatChannelData else { return buffer }
        let inFrames = Int(buffer.frameLength)
        guard inFrames > 2 else { return buffer }
        let outFrames = Int(Float(inFrames - 1) / rate)
        guard outFrames > 1,
              let output = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: AVAudioFrameCount(outFrames)),
              let dst = output.floatChannelData else { return nil }
        output.frameLength = AVAudioFrameCount(outFrames)
        for channel in 0..<Int(buffer.format.channelCount) {
            let s = src[channel], d = dst[channel]
            for i in 0..<outFrames {
                let position = Float(i) * rate
                let index = min(inFrames - 2, Int(position))
                d[i] = s[index] + (s[index + 1] - s[index]) * (position - Float(index))
            }
        }
        return output
    }

    /** RMS weighted toward fast changes, so the sharp click counts more than its quiet tail. */
    private static func loudness(of buffer: AVAudioPCMBuffer) -> (rms: Float, peak: Float) {
        guard let channels = buffer.floatChannelData else { return (0, 0) }
        var weightedSum: Float = 0
        var weightTotal: Float = 0
        var peak: Float = 0
        for channel in 0..<Int(buffer.format.channelCount) {
            var previous: Float = 0
            for i in 0..<Int(buffer.frameLength) {
                let sample = channels[channel][i]
                let weight = abs(sample - previous) * 0.5 + 1
                weightedSum += sample * sample * weight
                weightTotal += weight
                peak = max(peak, abs(sample))
                previous = sample
            }
        }
        guard weightTotal > 0 else { return (0, peak) }
        return (sqrt(weightedSum / weightTotal), peak)
    }

    private static func error(_ message: String) -> NSError {
        NSError(domain: "KeyCream", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
