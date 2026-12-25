import AVFoundation
import Foundation

enum AmbientKind: String, CaseIterable {
    case off, rain, campfire, ocean, cafe, pinkNoise

    var titleKey: String { "ambient_" + rawValue }
}

/** Procedurally synthesized ambient loops. No external files, no network, small memory footprint. */
enum AmbientGenerator {
    /** Generates a seamless ~16s stereo loop at `sampleRate` with crossfaded loop boundaries. */
    static func makeLoop(_ kind: AmbientKind, sampleRate: Double) -> AVAudioPCMBuffer? {
        guard kind != .off else { return nil }
        let duration: Double = 16
        let crossfade: Double = 2.0
        let totalFrames = Int((duration + crossfade) * sampleRate)
        let crossSamples = Int(crossfade * sampleRate)
        let loopSamples = Int(duration * sampleRate)

        var left = [Float](repeating: 0, count: totalFrames)
        var right = [Float](repeating: 0, count: totalFrames)

        var rng = LCG(seed: UInt64(kind.rawValue.hashValue & 0xFFFFFFFF) | 0x9E37_79B9)
        func nextUniform() -> Double { Double(rng.next() & 0xFFFFFF) / Double(0xFFFFFF) }
        func nextWhite() -> Double { nextUniform() * 2 - 1 }

        // Pink noise state (Paul Kellet's refined filter)
        var b0L = 0.0, b1L = 0.0, b2L = 0.0, b3L = 0.0, b4L = 0.0, b5L = 0.0, b6L = 0.0
        var b0R = 0.0, b1R = 0.0, b2R = 0.0, b3R = 0.0, b4R = 0.0, b5R = 0.0, b6R = 0.0

        func pinkL(_ w: Double) -> Double {
            b0L = 0.99886 * b0L + w * 0.0555179
            b1L = 0.99332 * b1L + w * 0.0750759
            b2L = 0.96900 * b2L + w * 0.1538520
            b3L = 0.86650 * b3L + w * 0.3104856
            b4L = 0.55000 * b4L + w * 0.5329522
            b5L = -0.7616 * b5L - w * 0.0168980
            let out = b0L + b1L + b2L + b3L + b4L + b5L + b6L + w * 0.5362
            b6L = w * 0.115926
            return out * 0.11
        }
        func pinkR(_ w: Double) -> Double {
            b0R = 0.99886 * b0R + w * 0.0555179
            b1R = 0.99332 * b1R + w * 0.0750759
            b2R = 0.96900 * b2R + w * 0.1538520
            b3R = 0.86650 * b3R + w * 0.3104856
            b4R = 0.55000 * b4R + w * 0.5329522
            b5R = -0.7616 * b5R - w * 0.0168980
            let out = b0R + b1R + b2R + b3R + b4R + b5R + b6R + w * 0.5362
            b6R = w * 0.115926
            return out * 0.11
        }

        switch kind {
        case .pinkNoise:
            for i in 0..<totalFrames {
                left[i] = Float(pinkL(nextWhite()))
                right[i] = Float(pinkR(nextWhite()))
            }
            normalize(&left, loopSamples: loopSamples, targetRMS: 0.08)
            normalize(&right, loopSamples: loopSamples, targetRMS: 0.08)

        case .rain:
            // Layered pink-noise wash + occasional soft droplet impacts
            var lpL = 0.0, lpR = 0.0
            
            for i in 0..<totalFrames {
                let pl = pinkL(nextWhite())
                let pr = pinkR(nextWhite())
                lpL = lpL * 0.86 + pl * 0.14
                lpR = lpR * 0.86 + pr * 0.14
                let washL = (pl - lpL) * 0.32 + lpL * 0.9
                let washR = (pr - lpR) * 0.32 + lpR * 0.9
                left[i] = Float(washL)
                right[i] = Float(washR)
            }
            // Raindrop ticks (band-limited tiny decays)
            let drops = 1600
            for _ in 0..<drops {
                let start = Int(nextUniform() * Double(loopSamples))
                let pan = nextUniform() // 0=left, 1=right
                let len = Int(Double(sampleRate) * (0.002 + nextUniform() * 0.006))
                let amp = 0.08 + nextUniform() * 0.22
                let freq = 1800 + nextUniform() * 3800
                for k in 0..<len where start + k < totalFrames {
                    let t = Double(k) / sampleRate
                    let env = exp(-t / 0.0018) * sin(2 * .pi * freq * t)
                    let v = Float(env * amp)
                    left[start + k] += v * Float(1 - pan)
                    right[start + k] += v * Float(pan)
                }
            }
            // Recompute stereo width + normalize RMS to ~0.08
            normalize(&left, loopSamples: loopSamples, targetRMS: 0.08)
            normalize(&right, loopSamples: loopSamples, targetRMS: 0.08)


        case .campfire:
            // Warm low rumble + random crackles/pops
            var lp1L = 0.0, lp2L = 0.0, lp1R = 0.0, lp2R = 0.0
            for i in 0..<totalFrames {
                lp1L = lp1L * 0.985 + pinkL(nextWhite()) * 0.015
                lp2L = lp2L * 0.94 + lp1L * 0.06
                lp1R = lp1R * 0.985 + pinkR(nextWhite()) * 0.015
                lp2R = lp2R * 0.94 + lp1R * 0.06
                left[i] = Float(lp2L * 2.2)
                right[i] = Float(lp2R * 2.2)
            }
            for _ in 0..<520 {
                let start = Int(nextUniform() * Double(loopSamples))
                let pan = nextUniform()
                let len = Int(Double(sampleRate) * (0.002 + nextUniform() * 0.018))
                let amp = 0.06 + pow(nextUniform(), 2) * 0.38
                let decay = 0.0012 + nextUniform() * 0.008
                for k in 0..<len where start + k < totalFrames {
                    let t = Double(k) / sampleRate
                    let burst = nextWhite() * exp(-t / decay)
                    let v = Float(burst * amp)
                    left[start + k] += v * Float(1 - pan)
                    right[start + k] += v * Float(pan)
                }
            }
            normalize(&left, loopSamples: loopSamples, targetRMS: 0.07)
            normalize(&right, loopSamples: loopSamples, targetRMS: 0.07)

        case .ocean:
            // Slow rolling wave envelope: period of 8s (2 waves per 16s loop -> exact integer cycles for seamlessness!)
            var lpL = 0.0, lpR = 0.0, lpBassL = 0.0, lpBassR = 0.0
            for i in 0..<totalFrames {
                let t = Double(i % loopSamples) / Double(loopSamples)
                // 2 full wave cycles per loop so first and last sample match envelope phase
                let wavePhase = sin(2 * .pi * 2 * t)
                let crest = pow(max(0, (wavePhase + 1) * 0.5), 1.6) // slow swell, gentle retreat
                let env = 0.18 + 0.82 * crest

                let pl = pinkL(nextWhite())
                let pr = pinkR(nextWhite())
                lpL = lpL * 0.78 + pl * 0.22
                lpR = lpR * 0.78 + pr * 0.22
                lpBassL = lpBassL * 0.95 + pl * 0.05
                lpBassR = lpBassR * 0.95 + pr * 0.05

                // Bright foam only during crest, deep rumble throughout
                let foamL = (pl - lpL) * crest * 0.55 + lpL * env * 0.9
                let foamR = (pr - lpR) * crest * 0.55 + lpR * env * 0.9
                left[i] = Float(foamL * 0.9 + lpBassL * 1.1)
                right[i] = Float(foamR * 0.9 + lpBassR * 1.1)
            }
            normalize(&left, loopSamples: loopSamples, targetRMS: 0.08)
            normalize(&right, loopSamples: loopSamples, targetRMS: 0.08)

        case .cafe:
            // Crowd murmur: multiple overlapping formant bands modulated by slow pseudo-speech envelopes
            var bp1L = 0.0, bp2L = 0.0, bp1R = 0.0, bp2R = 0.0
            var murmurEnv1 = 0.5, murmurEnv2 = 0.5
            for i in 0..<totalFrames {
                let t = Double(i % loopSamples) / Double(loopSamples)
                // Periodic modulation (integer harmonics over loop -> exact seamlessness)
                murmurEnv1 = 0.55 + 0.25 * sin(2 * .pi * 7 * t) + 0.15 * sin(2 * .pi * 23 * t)
                murmurEnv2 = 0.55 + 0.25 * cos(2 * .pi * 5 * t + 1.3) + 0.15 * cos(2 * .pi * 19 * t)
                let pl = pinkL(nextWhite())
                let pr = pinkR(nextWhite())
                // Bandpass-ish around speech band (300-2000 Hz)
                bp1L = bp1L * 0.9 + pl * 0.1
                bp2L = bp2L * 0.6 + pl * 0.4
                bp1R = bp1R * 0.9 + pr * 0.1
                bp2R = bp2R * 0.6 + pr * 0.4
                let voiceBandL = (bp2L - bp1L) * murmurEnv1
                let voiceBandR = (bp2R - bp1R) * murmurEnv2
                left[i] = Float(voiceBandL * 1.2 + pl * 0.05)
                right[i] = Float(voiceBandR * 1.2 + pr * 0.05)
            }
            // Occasional clink of cup/cutlery
            for _ in 0..<28 {
                let start = Int(nextUniform() * Double(loopSamples))
                let pan = 0.15 + nextUniform() * 0.7
                let len = Int(Double(sampleRate) * 0.25)
                let freq = 3200 + nextUniform() * 3400
                let amp = 0.04 + nextUniform() * 0.05
                for k in 0..<len where start + k < totalFrames {
                    let t = Double(k) / sampleRate
                    let v = Float(sin(2 * .pi * freq * t) * exp(-t / 0.035) * amp)
                    left[start + k] += v * Float(1 - pan)
                    right[start + k] += v * Float(pan)
                }
            }
            normalize(&left, loopSamples: loopSamples, targetRMS: 0.075)
            normalize(&right, loopSamples: loopSamples, targetRMS: 0.075)

        case .off:
            return nil
        }

        // Crossfade the tail [loopSamples, loopSamples+crossSamples) with the head [0, crossSamples)
        // so sample at index `loopSamples` blends seamlessly back into sample 0.
        var outL = [Float](repeating: 0, count: loopSamples)
        var outR = [Float](repeating: 0, count: loopSamples)
        for i in 0..<loopSamples {
            outL[i] = left[i]
            outR[i] = right[i]
        }
        for k in 0..<crossSamples where k < loopSamples {
            let a = Float(k) / Float(crossSamples) // 0 -> 1
            let headWeight = 1 - a
            let tailWeight = a
            outL[k] = left[k] * headWeight + left[loopSamples + k] * tailWeight
            outR[k] = right[k] * headWeight + right[loopSamples + k] * tailWeight
        }

        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(loopSamples)) else { return nil }
        buffer.frameLength = AVAudioFrameCount(loopSamples)
        outL.withUnsafeBufferPointer { src in buffer.floatChannelData![0].update(from: src.baseAddress!, count: loopSamples) }
        outR.withUnsafeBufferPointer { src in buffer.floatChannelData![1].update(from: src.baseAddress!, count: loopSamples) }
        return buffer
    }

    private static func normalize(_ channel: inout [Float], loopSamples: Int, targetRMS: Float) {
        guard loopSamples > 0 else { return }
        var sum: Float = 0
        for i in 0..<loopSamples { sum += channel[i] * channel[i] }
        let rms = sqrt(sum / Float(loopSamples))
        guard rms > 1e-6 else { return }
        let gain = min(targetRMS / rms, 10)
        for i in 0..<channel.count { channel[i] *= gain }
    }

    private struct LCG {
        var state: UInt64
        init(seed: UInt64) { state = seed == 0 ? 1 : seed }
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state >> 11
        }
    }
}

/** Plays a continuous ambient loop through AVAudioEngine, with smooth volume ramps. */
final class AmbientPlayer {
    private let engine: AVAudioEngine
    private let format: AVAudioFormat
    private let playerNode = AVAudioPlayerNode()
    private var cachedBuffers: [AmbientKind: AVAudioPCMBuffer] = [:]
    private var currentKind: AmbientKind = .off
    private var userVolume: Float = 0.12

    init(engine: AVAudioEngine, format: AVAudioFormat) {
        self.engine = engine
        self.format = format
        engine.attach(playerNode)
        engine.connect(playerNode, to: engine.mainMixerNode, format: format)
    }

    func set(kind: AmbientKind, volume: Float) {
        userVolume = max(0, min(1, volume))
        if kind == currentKind {
            playerNode.volume = userVolume
            return
        }
        let wasPlaying = playerNode.isPlaying
        if wasPlaying { playerNode.stop() }
        currentKind = kind
        playerNode.volume = userVolume

        guard kind != .off else { return }
        let buffer: AVAudioPCMBuffer
        if let cached = cachedBuffers[kind] {
            buffer = cached
        } else if let made = AmbientGenerator.makeLoop(kind, sampleRate: format.sampleRate) {
            cachedBuffers[kind] = made
            buffer = made
        } else {
            return
        }
        playerNode.scheduleBuffer(buffer, at: nil, options: .loops)
        playerNode.play()
    }

    /** Keeps the loop playing after the engine restarts from idle pause or device change. */
    func resumeIfNeeded() {
        guard currentKind != .off, !playerNode.isPlaying else { return }
        if let buf = cachedBuffers[currentKind] {
            playerNode.scheduleBuffer(buf, at: nil, options: .loops)
        }
        playerNode.play()
    }

    func stopLoopAndClear() {
        playerNode.stop()
    }
}
