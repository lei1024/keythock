import AppKit
import AVFoundation

MainActor.assumeIsolated {
    // Headless self-test: verifies every bundled pack and user pack loads and decodes samples
    // without touching permissions, login items or producing sound. Usage: KeyCream --self-test
    if CommandLine.arguments.contains("--self-test") {
        let packs = SoundPack.allAvailable()
        print("Self-test: found \(packs.count) packs")
        guard !packs.isEmpty else {
            print("FAIL: no sound packs found")
            exit(1)
        }
        var failures = 0
        let player: SoundPlayer
        do {
            player = try SoundPlayer(playerCount: 4)
        } catch {
            print("FAIL: SoundPlayer init failed: \(error)")
            exit(1)
        }
        for pack in packs {
            do {
                try player.load(pack)
                // Give the async load closure on audioQueue a moment to swap state, then verify every common key resolves.
                Thread.sleep(forTimeInterval: 0.05)
                let missing = player.selfTestMissingKeys()
                if !missing.isEmpty {
                    print("  FAIL \(pack.id) missing playable keys: \(missing)")
                    failures += 1
                } else {
                    print("  OK \(pack.id) (\(pack.switchName)) all common keys playable")
                }
            } catch {
                print("  FAIL \(pack.id): \(error.localizedDescription)")
                failures += 1
            }
        }
        // Also test pitch-shifted playback buffer generation
        let sampleFormat = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
        if let buf = AVAudioPCMBuffer(pcmFormat: sampleFormat, frameCapacity: 4800) {
            buf.frameLength = 4800
            for rate: Float in [0.9, 1.1, 1.25] {
                if SoundPlayer.repitched(buf, rate: rate) == nil { failures += 1 }
            }
        }
        print(failures == 0 ? "SELF-TEST PASSED" : "SELF-TEST FAILED (\(failures) errors)")
        exit(failures == 0 ? 0 : 1)
    }

    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
