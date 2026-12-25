import AVFoundation
import Foundation

/** Physically-modelled procedural sound synthesizer for KeyThock's Playground.
 *  All buffers are synthesized at sampleRate 48kHz stereo and cached up front,
 *  so playing a sound during typing is pure scheduling with zero DSP on the hot path. */
enum SoundForge {
    static let sampleRate: Double = 48_000
    static let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!

    private struct LCG {
        var s: UInt64
        init(_ seed: UInt64) { s = seed == 0 ? 12345 : seed }
        mutating func next() -> Double {
            s = s &* 6364136223846793005 &+ 1442695040888963407
            return Double((s >> 11) & 0xFFFFFF) / Double(0xFFFFFF) * 2 - 1
        }
    }

    /** Builds a stereo PCM buffer from two float arrays. */
    static func makeBuffer(left: [Float], right: [Float]) -> AVAudioPCMBuffer? {
        let frames = min(left.count, right.count)
        guard frames > 0, let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { return nil }
        buf.frameLength = AVAudioFrameCount(frames)
        left.withUnsafeBufferPointer { buf.floatChannelData![0].update(from: $0.baseAddress!, count: frames) }
        right.withUnsafeBufferPointer { buf.floatChannelData![1].update(from: $0.baseAddress!, count: frames) }
        return buf
    }

    /** Mixes modal resonators (frequency Hz, decay seconds, relative amplitude, pan -1...1) + noise transient. */
    static func modalSound(
        duration: Double,
        modes: [(hz: Double, decay: Double, amp: Double)],
        noiseAmp: Double = 0.0,
        noiseDecay: Double = 0.004,
        noiseCutoff: Double = 5000,
        seed: UInt64 = 1,
        pan: Float = 0
    ) -> AVAudioPCMBuffer? {
        let count = Int(duration * sampleRate)
        var left = [Float](repeating: 0, count: count)
        var right = [Float](repeating: 0, count: count)
        var rng = LCG(seed)
        var lpState: Double = 0
        let alpha = min(1, exp(-2 * Double.pi * noiseCutoff / sampleRate))
        let panL = Float(0.5 * (1 - Double(pan) * 0.6))
        let panR = Float(0.5 * (1 + Double(pan) * 0.6))

        for i in 0..<count {
            let t = Double(i) / sampleRate
            // 0.6ms attack ramp to avoid click DC offset
            let attack = min(1.0, t / 0.0006)
            var sample = 0.0
            for m in modes {
                sample += m.amp * exp(-t / m.decay) * sin(2 * Double.pi * m.hz * t)
            }
            if noiseAmp > 0 {
                let w = rng.next()
                lpState = (1 - alpha) * w + alpha * lpState
                sample += noiseAmp * exp(-t / noiseDecay) * lpState * 1.6
            }
            sample *= attack
            left[i] = Float(sample * Double(panL))
            right[i] = Float(sample * Double(panR))
        }
        return makeBuffer(left: left, right: right)
    }

    /** Concatenates / overlays multiple sub-buffers into one timeline (each item has start offset in seconds and gain). */
    static func composite(duration: Double, events: [(offset: Double, gain: Float, buffer: AVAudioPCMBuffer)]) -> AVAudioPCMBuffer? {
        let count = Int(duration * sampleRate)
        var left = [Float](repeating: 0, count: count)
        var right = [Float](repeating: 0, count: count)
        for e in events {
            guard let src = e.buffer.floatChannelData else { continue }
            let start = max(0, Int(e.offset * sampleRate))
            let frames = Int(e.buffer.frameLength)
            for j in 0..<frames {
                let idx = start + j
                guard idx < count else { break }
                left[idx] += src[0][j] * e.gain
                right[idx] += src[1][j] * e.gain
            }
        }
        return makeBuffer(left: left, right: right)
    }

    /** Square wave / pulse wave generator for 8-bit NES sounds (duty cycle 0.25 gives classic NES pulse timbre). */
    static func pulseTone(freq: Double, duration: Double, duty: Double = 0.25, decay: Double = 0.0, endFreq: Double? = nil, volume: Double = 0.22, pan: Float = 0) -> AVAudioPCMBuffer? {
        let count = Int(duration * sampleRate)
        var out = [Float](repeating: 0, count: count)
        var phase: Double = 0
        for i in 0..<count {
            let t = Double(i) / sampleRate
            let f = endFreq.map { freq + ($0 - freq) * (t / duration) } ?? freq
            phase += f / sampleRate
            phase -= floor(phase)
            let raw: Double = (phase < duty) ? 1 : -1
            let env = (decay > 0) ? exp(-t / decay) : 1.0
            // Tiny 2ms edge smoothing to soften harsh click without losing square character
            let smooth = min(1, t / 0.002) * min(1, (duration - t) / 0.003)
            out[i] = Float(raw * env * volume * smooth)
        }
        let p = 0.5 * (1 - Double(pan) * 0.4)
        return makeBuffer(left: out.map { $0 * Float(p) }, right: out.map { $0 * Float(1 - p) })
    }

    /** Sine wave with smooth envelope for Morse telegraph side-tone (700 Hz pure CW tone). */
    static func sineTone(freq: Double, duration: Double, volume: Double = 0.25) -> AVAudioPCMBuffer? {
        let count = Int(duration * sampleRate)
        var left = [Float](repeating: 0, count: count)
        var right = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let t = Double(i) / sampleRate
            // 5ms cosine ramp on/off eliminates key clicks
            let ramp = min(1, t / 0.005, (duration - t) / 0.005)
            let v = Float(sin(2 * Double.pi * freq * t) * volume * max(0, ramp))
            left[i] = v
            right[i] = v
        }
        return makeBuffer(left: left, right: right)
    }

    // MARK: - Prebuilt Playground Sound Banks

    static func woodenFishVariants() -> [AVAudioPCMBuffer] {
        let pitches: [Double] = [1.0, 0.97, 1.03, 1.06, 0.94]
        return pitches.compactMap { p in
            // Wood temple block: hollow cavity modes around 640Hz & 1080Hz, high damping
            modalSound(duration: 0.16, modes: [
                (640 * p, 0.045, 0.55), (1085 * p, 0.028, 0.28), (1720 * p, 0.012, 0.15),
            ], noiseAmp: 0.45, noiseDecay: 0.0015, noiseCutoff: 3500)
        }
    }

    static func templeBell() -> AVAudioPCMBuffer? {
        // Temple bell: deep fundamental + inharmonic partials with long beating decay
        modalSound(duration: 2.6, modes: [
            (182, 1.1, 0.32), (274, 0.85, 0.22), (367, 0.6, 0.18), (548, 0.35, 0.10), (735, 0.22, 0.06),
        ], noiseAmp: 0.25, noiseDecay: 0.006, noiseCutoff: 2000)
    }

    static func mahjongVariants() -> [AVAudioPCMBuffer] {
        // Melamine tile collision: dense high-Q partials + 8ms secondary clack against another tile/table
        var result: [AVAudioPCMBuffer] = []
        let bases: [Double] = [1.0, 1.07, 0.94, 1.12, 0.9, 1.03]
        for (idx, p) in bases.enumerated() {
            guard let clack = modalSound(duration: 0.05, modes: [
                (2180 * p, 0.012, 0.55), (3480 * p, 0.007, 0.32), (5120 * p, 0.004, 0.22), (920 * p, 0.018, 0.25),
            ], noiseAmp: 0.55, noiseDecay: 0.001, noiseCutoff: 8000, seed: UInt64(20 + idx)) else { continue }
            let pan = Float(idx % 2 == 0 ? -0.18 : 0.18)
            if let mix = composite(duration: 0.09, events: [
                (0.0, 1.0, clack), (0.0085, 0.45, clack),
            ]) {
                _ = pan
                result.append(mix)
            }
        }
        return result
    }

    static func abacusVariants() -> [AVAudioPCMBuffer] {
        // Abacus beads: crisp dry wooden bead knock, two micro-bounces per row
        let ratios: [Double] = [1.0, 1.09, 0.91]
        return ratios.compactMap { r in
            modalSound(duration: 0.055, modes: [
                (1450 * r, 0.006, 0.45), (2650 * r, 0.004, 0.3), (880 * r, 0.009, 0.3),
            ], noiseAmp: 0.35, noiseDecay: 0.0008, noiseCutoff: 6000)
        }
    }

    static func prayerBeadsVariants() -> [AVAudioPCMBuffer] {
        // Prayer beads: softer rounded wooden clack + gentle cord rustle
        let ratios: [Double] = [1.0, 1.05, 0.95]
        return ratios.compactMap { r in
            modalSound(duration: 0.12, modes: [
                (430 * r, 0.024, 0.5), (680 * r, 0.015, 0.22),
            ], noiseAmp: 0.18, noiseDecay: 0.035, noiseCutoff: 900, seed: UInt64(r * 1000))
        }
    }

    static func typewriterBank() -> (down: [AVAudioPCMBuffer], space: AVAudioPCMBuffer?, returnCarriage: AVAudioPCMBuffer?, bell: AVAudioPCMBuffer?) {
        // Typebar strike: metallic arm + slug hitting paper/ribbon with platen thud
        let pitches: [Double] = [1.0, 1.05, 0.96, 1.03, 0.98, 1.08]
        let downs: [AVAudioPCMBuffer] = pitches.compactMap { p in
            modalSound(duration: 0.11, modes: [
                (380 * p, 0.022, 0.42), (940 * p, 0.012, 0.35), (2100 * p, 0.006, 0.22),
            ], noiseAmp: 0.65, noiseDecay: 0.003, noiseCutoff: 5500)
        }
        let space = modalSound(duration: 0.09, modes: [(210, 0.025, 0.5), (520, 0.015, 0.25)], noiseAmp: 0.4, noiseDecay: 0.004, noiseCutoff: 3000)

        // Return carriage zip: series of ratchet clicks accelerating pan left-to-right
        var ratchetEvents: [(Double, Float, AVAudioPCMBuffer)] = []
        if let tick = modalSound(duration: 0.02, modes: [(1400, 0.004, 0.35)], noiseAmp: 0.5, noiseDecay: 0.0008, noiseCutoff: 4500) {
            var offset = 0.0
            for i in 0..<14 {
                let gap = 0.062 - Double(i) * 0.0032
                ratchetEvents.append((offset, Float(1 - Double(i) * 0.045), tick))
                offset += max(0.02, gap)
            }
        }
        let carriage = composite(duration: 0.85, events: ratchetEvents)

        // Typewriter margin bell: bright bronze bell (2150 Hz + 3225 Hz inharmonic)
        let bell = modalSound(duration: 1.5, modes: [
            (2150, 0.48, 0.42), (3225, 0.28, 0.24), (4820, 0.12, 0.12),
        ], noiseAmp: 0.2, noiseDecay: 0.001, noiseCutoff: 8000)
        return (downs, space, carriage, bell)
    }

    static func arcadeBank() -> (letter: [AVAudioPCMBuffer], space: AVAudioPCMBuffer?, jump: AVAudioPCMBuffer?, oneUp: AVAudioPCMBuffer?, coin: AVAudioPCMBuffer?, step: AVAudioPCMBuffer?) {
        // Coin sound: B5 (988Hz) -> E6 (1319Hz) classic pulse duty 0.25
        let b5 = pulseTone(freq: 987.77, duration: 0.085, duty: 0.25, volume: 0.22)
        let e6 = pulseTone(freq: 1318.51, duration: 0.36, duty: 0.25, volume: 0.22)
        var coinEvents: [(Double, Float, AVAudioPCMBuffer)] = []
        if let b5 { coinEvents.append((0, 1, b5)) }
        if let e6 { coinEvents.append((0.085, 1, e6)) }
        let coin = composite(duration: 0.5, events: coinEvents)

        // 1UP melody: E5-G5-E6-C6-D6-G6
        let freqs: [Double] = [659.25, 783.99, 1318.51, 1046.50, 1174.66, 1567.98]
        var oneUpEvents: [(Double, Float, AVAudioPCMBuffer)] = []
        for (i, f) in freqs.enumerated() {
            if let p = pulseTone(freq: f, duration: 0.11, duty: 0.25, volume: 0.22) {
                oneUpEvents.append((Double(i) * 0.11, 1.0, p))
            }
        }
        let oneUp = composite(duration: 0.8, events: oneUpEvents)

        // Jump sound: rising sweep
        let jump = pulseTone(freq: 220, duration: 0.18, duty: 0.5, endFreq: 880, volume: 0.2)
        // Power-down / backspace: falling sweep
        let fall = pulseTone(freq: 700, duration: 0.22, duty: 0.5, decay: 0.15, endFreq: 110, volume: 0.2)
        // Footstep / menu blip
        let step = pulseTone(freq: 180, duration: 0.045, duty: 0.25, volume: 0.16)

        // Pentatonic chiptune notes for letters
        let notes: [Double] = [523.25, 587.33, 659.25, 783.99, 880, 1046.5, 587.33, 659.25]
        let letters: [AVAudioPCMBuffer] = notes.compactMap { f in
            pulseTone(freq: f, duration: 0.07, duty: 0.125, decay: 0.05, volume: 0.18)
        }
        return (letters, space: coin, jump: jump, oneUp: oneUp, coin: coin, step: step)
        // Note: fall is used via arcadeDownSweep below
        _ = fall
    }

    static func arcadeFallSweep() -> AVAudioPCMBuffer? {
        pulseTone(freq: 700, duration: 0.22, duty: 0.5, decay: 0.15, endFreq: 110, volume: 0.2)
    }

    static func arcadeLaser() -> AVAudioPCMBuffer? {
        pulseTone(freq: 1400, duration: 0.12, duty: 0.125, decay: 0.08, endFreq: 260, volume: 0.18)
    }

    static func morseKeyer() -> (on: AVAudioPCMBuffer?, off: AVAudioPCMBuffer?) {
        (sineTone(freq: 700, duration: 1.5, volume: 0.28), nil)
    }

    // MARK: - Lo-Fi TypeBeat Kit (Rhodes electric piano chords, soft kick, snare, vinyl hats)

    static func lofiKick() -> AVAudioPCMBuffer? {
        let count = Int(0.24 * sampleRate)
        var out = [Float](repeating: 0, count: count)
        var phase: Double = 0
        for i in 0..<count {
            let t = Double(i) / sampleRate
            let freq = 46 + 95 * exp(-t / 0.024)
            phase += freq / sampleRate
            let v = sin(2 * Double.pi * phase) * exp(-t / 0.11) * 0.5
            out[i] = Float(v)
        }
        return makeBuffer(left: out, right: out)
    }

    static func lofiSnare(seed: UInt64) -> AVAudioPCMBuffer? {
        let count = Int(0.18 * sampleRate)
        var rng = LCG(seed)
        var out = [Float](repeating: 0, count: count)
        var lp: Double = 0
        for i in 0..<count {
            let t = Double(i) / sampleRate
            let body = sin(2 * Double.pi * 185 * t) * exp(-t / 0.045) * 0.32
            lp = 0.65 * lp + 0.35 * rng.next()
            let noise = lp * exp(-t / 0.075) * 0.28
            out[i] = Float(body + noise)
        }
        return makeBuffer(left: out, right: out)
    }

    static func lofiHat(open: Bool = false) -> AVAudioPCMBuffer? {
        let dur = open ? 0.22 : 0.055
        let count = Int(dur * sampleRate)
        var rng = LCG(99)
        var out = [Float](repeating: 0, count: count)
        var prev = 0.0
        for i in 0..<count {
            let t = Double(i) / sampleRate
            let w = rng.next()
            let hp = w - prev // high-pass filter via difference
            prev = w
            out[i] = Float(hp * exp(-t / (open ? 0.07 : 0.016)) * 0.16)
        }
        return makeBuffer(left: out, right: out)
    }

    /** Rhodes-style electric piano chord (warm FM-ish tine harmonics with gentle tremolo and soft lowpass). */
    static func lofiChord(freqs: [Double], duration: Double = 1.2, seed: UInt64 = 7) -> AVAudioPCMBuffer? {
        let count = Int(duration * sampleRate)
        var mono = [Float](repeating: 0, count: count)
        for f in freqs {
            var phase1: Double = 0, phase2: Double = 0, phase4: Double = 0, phaseTrem: Double = 0
            let d1 = 2 * Double.pi * f / sampleRate
            let d2 = d1 * 2, d4 = d1 * 4
            let dTrem = 2 * Double.pi * 4.5 / sampleRate
            for i in 0..<count {
                let t = Double(i) / sampleRate
                let attack = 1 - exp(-t / 0.012)
                let env = attack * exp(-t / 1.1)
                let tine = sin(phase4) * exp(-t / 0.08) * 0.09
                let body = sin(phase1) * 0.7 + sin(phase2) * exp(-t / 0.4) * 0.18 + tine
                let trem = 1.0 + 0.08 * sin(phaseTrem)
                mono[i] += Float(body * env * trem * 0.11)
                phase1 += d1; phase2 += d2; phase4 += d4; phaseTrem += dTrem
            }
        }
        let norm = Float(1.0 / max(1, sqrt(Double(freqs.count))))
        for i in 0..<count { mono[i] *= norm }
        return makeBuffer(left: mono, right: mono)
    }

    static func lofiSingleNote(freq: Double) -> AVAudioPCMBuffer? {
        lofiChord(freqs: [freq], duration: 0.9)
    }

    // MARK: - Lubing DSP (applied at load time to pre-baked key buffers -> zero typing-time CPU)

    /** Applies mechanical key-feel modifications to a prepared key buffer.
     *  - lubrication: <0.5 adds dry switch friction grit; >0.5 rounds off sharp highs with warm damping
     *  - springPing: adds metallic stabilizer-spring resonance
     *  - housing: adds hollow plastic case cavity resonance
     *  - material: shifts overall brightness (ABS bright vs PBT warm vs POM/metal deep) */
    static func processLubing(_ input: AVAudioPCMBuffer, config: LubingConfig, isWide: Bool = false) -> AVAudioPCMBuffer? {
        guard !config.isNeutral else { return input }
        let frames = Int(input.frameLength)
        guard frames > 0, let src = input.floatChannelData else { return input }
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { return input }
        out.frameLength = input.frameLength
        guard let dst = out.floatChannelData else { return input }

        let brightTilt = Float(1.0 + (0.5 - config.material) * 1.1) // material 0 (ABS) -> 1.55x tilt, 1 (POM) -> 0.45x
        let lubeDamp = Float(max(0.25, 1.0 - config.lubrication * 0.65)) // lube 1.0 -> 0.35x highpass tilt
        let tiltCoef = max(0.15, min(1.6, brightTilt * lubeDamp))
        let cavityHz = 265.0
        let cavityDecay = 0.055
        let cavityGain = Float(config.housing) * 0.32
        let pingGain = Float(config.springPing) * (isWide ? 0.45 : 0.22)
        let gritGain = Float(max(0, (0.5 - config.lubrication) * 2)) * 0.3

        for ch in 0..<2 {
            var lp: Float = 0
            var prevX: Float = 0
            var hpOut: Float = 0
            let coefficient = 0.22 * tiltCoef // adaptive high-freq shelf blend
            let coeffClamped = min(0.85, max(0.04, coefficient))

            for i in 0..<frames {
                let x = src[ch][i]
                lp = lp + Float(0.16) * (x - lp)
                // High-pass difference for grit/damping adjustment
                hpOut = 0.82 * (hpOut + x - prevX)
                prevX = x
                dst[ch][i] = lp + (x - lp) * coeffClamped + hpOut * gritGain
            }

            // Add hollow housing cavity ring & spring ping (deterministic modal additions)
            var cavityPhase: Float = 0
            var pingPhase1: Float = 0, pingPhase2: Float = 0
            for i in 0..<frames {
                let t = Float(i) / Float(sampleRate)
                if cavityGain > 0.001 {
                    cavityPhase += Float(2 * Double.pi) * Float(cavityHz) / Float(sampleRate)
                    dst[ch][i] += sin(cavityPhase) * exp(-t / Float(cavityDecay)) * cavityGain * 0.08
                }
                if pingGain > 0.001 {
                    // Metallic spring modes 2.4kHz and 3.6kHz with slow decay (~0.22s)
                    let env = exp(-t / 0.22) * (1 - exp(-t / 0.0015)) * pingGain
                    pingPhase1 += Float(2 * Double.pi * 2380) / Float(sampleRate)
                    pingPhase2 += Float(2 * Double.pi * 3610) / Float(sampleRate)
                    dst[ch][i] += (sin(pingPhase1) * 0.65 + sin(pingPhase2) * 0.35) * env * 0.06
                }
            }
        }
        return out
    }
}
