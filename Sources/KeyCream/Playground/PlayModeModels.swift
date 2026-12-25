import CoreAudio
import Foundation

/** Main play modes. Exactly one is active at a time so sounds never clash. */
enum PlayMode: String, CaseIterable, Codable {
    case normal        // Mechanical key sounds (+ lubing if tuned)
    case woodenFish    // Wooden fish temple block + merit counter
    case mahjong       // Mahjong tile clacks
    case abacus        // Abacus beads clicking
    case beads         // Buddha prayer beads
    case lofi          // TypeBeat Lo-Fi beat-aligned keyboard
    case morse         // Morse code telegraph key
    case arcade        // 8-bit retro arcade sounds
    case typewriter    // Vintage typewriter with bell & carriage return

    var titleKey: String { "playmode_" + rawValue }
}

/** Keycap material along a continuous 0...1 axis: 0 = ABS crisp, 0.5 = PBT matte, 1 = Metal / heavy POM deep. */
struct LubingConfig: Codable, Equatable {
    var lubrication: Double = 0.5   // 0 = factory dry scratch, 0.5 = stock, 1 = thick 3204 lube
    var springPing: Double = 0.0    // 0...1 metallic spring resonance on wide keys
    var housing: Double = 0.3       // 0 = CNC aluminum tight, 1 = plastic hollow cavity
    var material: Double = 0.5      // 0 = ABS bright, 0.5 = PBT, 1 = POM/metal thocky

    static let neutral = LubingConfig()
    var isNeutral: Bool {
        abs(lubrication - 0.5) < 0.01 && springPing < 0.01 && abs(housing - 0.3) < 0.01 && abs(material - 0.5) < 0.01
    }
}

struct LubingPreset: Codable, Identifiable {
    var id: String
    var name: String
    var config: LubingConfig
}

/** Morse code International table and timing engine. */
enum MorseTable {
    static let map: [Character: String] = [
        "A": ".-", "B": "-...", "C": "-.-.", "D": "-..", "E": ".", "F": "..-.",
        "G": "--.", "H": "....", "I": "..", "J": ".---", "K": "-.-", "L": ".-..",
        "M": "--", "N": "-.", "O": "---", "P": ".--.", "Q": "--.-", "R": ".-.",
        "S": "...", "T": "-", "U": "..-", "V": "...-", "W": ".--", "X": "-..-",
        "Y": "-.--", "Z": "--..",
        "0": "-----", "1": ".----", "2": "..---", "3": "...--", "4": "....-",
        "5": ".....", "6": "-....", "7": "--...", "8": "---..", "9": "----.",
        ".": ".-.-.-", ",": "--..--", "?": "..--..", "!": "-.-.--",
        "/": "-..-.", "-": "-....-", ":": "---...", ";": "-.-.-.", "=": "-...-",
        "+": ".-.-.", "@": ".--.-.", "(": "-.--.", ")": "-.--.-", "'": ".----.",
        "\"": ".-..-.",
    ]

    private static let reverseMap: [String: Character] = {
        var d: [String: Character] = [:]
        for (k, v) in map { d[v] = k }
        return d
    }()

    static func decode(_ symbol: String) -> Character? {
        reverseMap[symbol]
    }

    /** Computes timing segments [(isOn, durationMs)] for a morse string (including inter-letter 3-unit spaces). */
    static func segments(for text: String, unitMs: Double = 55) -> [(on: Bool, ms: Double)] {
        var out: [(on: Bool, ms: Double)] = []
        let upper = text.uppercased()
        var firstSymbol = true
        for ch in upper {
            if ch == " " {
                if !out.isEmpty, out.last?.on != false {
                    out.append((on: false, ms: unitMs * 7))
                }
                continue
            }
            guard let code = map[ch] else { continue }
            if !firstSymbol {
                if let last = out.last, !last.on {
                    out.removeLast()
                }
                out.append((on: false, ms: unitMs * 3))
            }
            firstSymbol = false
            for (idx, elem) in code.enumerated() {
                if elem == "." { out.append((on: true, ms: unitMs)) }
                else { out.append((on: true, ms: unitMs * 3)) }
                if idx < code.count - 1 { out.append((on: false, ms: unitMs)) }
            }
        }
        return out
    }

    /** Mac virtual keyCode -> uppercased character for Morse telegraph key. */
    static func char(forKeyCode code: Int64) -> Character? {
        switch code {
        case 0: return "A"; case 1: return "S"; case 2: return "D"; case 3: return "F"
        case 4: return "H"; case 5: return "G"; case 6: return "Z"; case 7: return "X"
        case 8: return "C"; case 9: return "V"; case 11: return "B"; case 12: return "Q"
        case 13: return "W"; case 14: return "E"; case 15: return "R"; case 16: return "Y"
        case 17: return "T"; case 18: return "1"; case 19: return "2"; case 20: return "3"
        case 21: return "4"; case 22: return "6"; case 23: return "5"; case 24: return "="
        case 25: return "9"; case 26: return "7"; case 27: return "-"; case 28: return "8"
        case 29: return "0"; case 30: return "]"; case 31: return "O"; case 32: return "U"
        case 33: return "["; case 34: return "I"; case 35: return "P"; case 36: return " "
        case 37: return "L"; case 38: return "J"; case 39: return "'"; case 40: return "K"
        case 41: return ";"; case 43: return ","; case 44: return "/"; case 45: return "N"
        case 46: return "M"; case 47: return "."; case 49: return " "
        default: return nil
        }
    }

    /** Morses longest-key: press duration >= thresholdMs counts as dash, else dot. */
    static func symbolForDuration(_ ms: Double, thresholdMs: Double = 210) -> String {
        ms >= thresholdMs ? "-" : "."
    }
}

/** Stateful Morse practice decoder: feed dots/dashes, flush letter on pause. */
struct MorsePracticeDecoder {
    private(set) var currentBuffer: String = ""
    private(set) var decodedText: String = ""

    mutating func push(symbol: String, flushPause: Bool = false) -> String {
        if !symbol.isEmpty { currentBuffer.append(symbol) }
        if flushPause { flushLetter() }
        return currentDisplay
    }

    mutating func tick(deltaMs: Double) -> String {
        _ = deltaMs
        return currentDisplay
    }

    mutating func flushLetter() {
        guard !currentBuffer.isEmpty else { return }
        if let ch = MorseTable.decode(currentBuffer) {
            decodedText.append(ch)
        } else {
            decodedText.append("?")
        }
        currentBuffer = ""
        if decodedText.count > 60 {
            decodedText = String(decodedText.suffix(60))
        }
    }

    var currentDisplay: String { decodedText + currentBuffer }
}

/** Konami code detector: Up Up Down Down Left Right Left Right B A. */
struct KonamiDetector {
    static let sequence: [Int64] = [126, 126, 125, 125, 123, 124, 123, 124, 11, 0]
    private var progress = 0

    mutating func feed(keyCode: Int64) -> Bool {
        if keyCode == Self.sequence[progress] {
            progress += 1
            if progress == Self.sequence.count {
                progress = 0
                return true
            }
            return false
        }
        // Allow restart if the new key is the first key of sequence
        progress = (keyCode == Self.sequence[0]) ? 1 : 0
        return false
    }
}

/** SpeakerGuard: decides whether current output is speakers (duck/mute) or headphones (allow full). */
enum SpeakerGuard {
    static func isSpeakerOutput(deviceName: String?, deviceUID: String?) -> Bool {
        let name = (deviceName ?? "").lowercased()
        let uid = (deviceUID ?? "").lowercased()
        let combined = name + " " + uid

        // Explicit headphone / BT / external audio indicators
        let headphoneKeywords = ["airpods", "headphone", "headset", "earbuds", "earphone", "buds", "耳机",
                                 "bluetooth", "usb audio", "usb dac", "dac", "amplifier", "audient", "fiio",
                                 "schiit", "focusrite", "scarlett", "sony wh", "sony wf", "xm4", "xm5", "bose",
                                 "beats", "huawei freebuds", "marshall", "sonos", "blackhole", "soundflower"]
        for k in headphoneKeywords where combined.contains(k) {
            return false
        }
        // Built-in Mac speakers
        let speakerKeywords = ["speaker", "macbook", "built-in output", "speakers", "扬声器", "喇叭", "imac", "mac mini", "mac studio", "mac pro"]
        for k in speakerKeywords where combined.contains(k) {
            return true
        }
        // Unknown output device -> assume headphone/safe (don't accidentally mute user)
        return false
    }
}

/** Virtual cursor column tracker for Cursor Pan (no Accessibility permission required).
 *  Maps column position 0...maxCols to stereo pan -0.75 ... +0.75. */
struct CursorPanModel {
    var maxColumn: Double = 75
    var column: Double

    init(maxColumn: Double = 75) {
        self.maxColumn = maxColumn
        self.column = maxColumn * 0.5 // Start in the center, like a centered text caret
    }

    mutating func pan(forKeyCode code: Int64) -> Float {
        switch code {
        case 36, 76: // Return: carriage snaps back to left margin
            let old = panValue
            column = 0
            _ = old
            return -0.7 // Audible snap to left on Return itself
        case 51: // Backspace moves cursor left
            column = max(0, column - 1.2)
        case 123: // Left arrow
            column = max(0, column - 2.5)
        case 124: // Right arrow
            column = min(maxColumn, column + 2.5)
        case 115: // Home
            column = 0
        case 119: // End
            column = maxColumn
        case 53: // Esc resets
            column = 0
        default:
            // Typing advances cursor rightward
            column = min(maxColumn, column + 1.5)
        }
        return panValue
    }

    var panValue: Float {
        let ratio = Float(min(max(column / maxColumn, 0), 1))
        return (ratio * 2 - 1) * 0.75
    }

    mutating func mouseClicked() {
        // Re-anchor on click without jumping too far
        column = min(maxColumn, column * 0.5)
    }
}

/** Smart Backspace Rage detector for Wooden Fish temple bell: fast repeated backspaces ring the bell. */
struct RageBackspaceDetector {
    private var timestamps: [TimeInterval] = []

    mutating func feedBackspace(now: TimeInterval) -> Bool {
        timestamps = timestamps.filter { now - $0 < 1.8 }
        timestamps.append(now)
        return timestamps.count >= 7
    }

    mutating func reset() {
        timestamps.removeAll()
    }
}
