import AppKit
import Foundation
import Observation

/** Local-only typing statistics. Stores ONLY per-key press counts, daily totals and peak speed.
 *  Never records sequences, timestamps of individual keys, or any text. */
@MainActor @Observable
final class TypingStatsManager {
    struct Snapshot: Codable {
        var totalPresses: Int = 0
        var dailyTotals: [String: Int] = [:]
        var keyCounts: [String: Int] = [:] // keyed by macOS virtual keyCode string
        var peakKPM: Int = 0               // peak keystrokes per minute ever
        var bestDayTotal: Int = 0
        var currentStreakSeconds: Int = 0
        var longestSessionSeconds: Int = 0
        var lastKeyAt: TimeInterval = 0
    }

    private(set) var snapshot = Snapshot()
    private(set) var todayPresses: Int = 0
    private(set) var currentKPM: Int = 0
    private(set) var estimatedKPM: Int = 0

    /** Per-day KPM peaks keyed by date string. */
    private(set) var todayPeakKPM: Int = 0

    private var pressTimestamps: [TimeInterval] = [] // sliding 60s window for live KPM
    private var todayPeakDayKey: String = ""
    private var sessionStart: TimeInterval = 0
    private var sessionActiveUntil: TimeInterval = 0

    private let queue = DispatchQueue(label: "com.lei1024.keythock.stats", qos: .utility)
    private var dirty = false
    private var flushTimer: Timer?

    private static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("KeyCream/typing-stats.json")
    }

    static func dayKey(for date: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: date)
    }

    init() {
        load()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.periodicTick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        flushTimer = timer
    }

    func recordKeyDown(keyCode: Int64, now: Date = Date()) {
        let ts = now.timeIntervalSince1970
        let today = Self.dayKey(for: now)

        if snapshot.dailyTotals[today] == nil || todayPeakDayKey != today {
            // Day rollover (or first press today): today's presses come from persisted dailyTotals, peak resets for new day
            if todayPeakDayKey != today {
                todayPeakKPM = 0
                todayPeakDayKey = today
            }
        }

        snapshot.totalPresses += 1
        snapshot.dailyTotals[today, default: 0] += 1
        let k = String(keyCode)
        snapshot.keyCounts[k, default: 0] += 1
        todayPresses = snapshot.dailyTotals[today] ?? 0
        if todayPresses > snapshot.bestDayTotal { snapshot.bestDayTotal = todayPresses }

        // Sliding 60s window for KPM
        pressTimestamps.append(ts)
        let cutoff = ts - 60
        pressTimestamps.removeAll { $0 < cutoff }
        currentKPM = pressTimestamps.count
        // Smoothed KPM estimate: presses in last 15s * 4, only while actively typing
        let recent15 = pressTimestamps.filter { ts - $0 <= 15 }.count
        estimatedKPM = recent15 * 4
        if pressTimestamps.count > snapshot.peakKPM {
            snapshot.peakKPM = pressTimestamps.count
        }
        if pressTimestamps.count * 2 > todayPeakKPM {
            todayPeakKPM = max(todayPeakKPM, min(pressTimestamps.count, pressTimestamps.filter { ts - $0 <= 30 }.count * 2))
        }

        // Session tracking (gap > 120s starts a new session)
        if ts - snapshot.lastKeyAt > 120 || snapshot.lastKeyAt == 0 {
            sessionStart = ts
        }
        snapshot.lastKeyAt = ts
        sessionActiveUntil = ts
        let sessionLen = Int(ts - sessionStart)
        if sessionLen > snapshot.longestSessionSeconds {
            snapshot.longestSessionSeconds = sessionLen
        }

        dirty = true
        scheduleSaveIfNeeded()
    }

    private func periodicTick() {
        let now = Date().timeIntervalSince1970
        if now - snapshot.lastKeyAt > 4 {
            estimatedKPM = 0
        }
        if dirty { saveNow() }
    }

    private func scheduleSaveIfNeeded() {
        guard dirty else { return }
    }

    func saveNow() {
        guard dirty else { return }
        dirty = false
        let copy = snapshot
        queue.async {
            let url = Self.fileURL
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                let data = try JSONEncoder().encode(copy)
                try data.write(to: url, options: .atomic)
            } catch {
                print("Stats save failed: \(error)")
            }
        }
    }

    private func load() {
        do {
            let data = try Data(contentsOf: Self.fileURL)
            snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
        } catch {
            snapshot = Snapshot()
        }
        let today = Self.dayKey()
        todayPresses = snapshot.dailyTotals[today] ?? 0
        todayPeakDayKey = today
    }

    func resetAll() {
        snapshot = Snapshot()
        todayPresses = 0
        todayPeakKPM = 0
        currentKPM = 0
        estimatedKPM = 0
        pressTimestamps.removeAll()
        dirty = true
        saveNow()
    }

    /** Human-readable label for a macOS virtual key code (English legend, layout-independent). */
    nonisolated static func keyLabel(for keyCode: Int64) -> String {
        switch keyCode {
        case 0: return "A"; case 1: return "S"; case 2: return "D"; case 3: return "F"
        case 4: return "H"; case 5: return "G"; case 6: return "Z"; case 7: return "X"
        case 8: return "C"; case 9: return "V"; case 11: return "B"; case 12: return "Q"
        case 13: return "W"; case 14: return "E"; case 15: return "R"; case 16: return "Y"
        case 17: return "T"; case 18: return "1"; case 19: return "2"; case 20: return "3"
        case 21: return "4"; case 22: return "6"; case 23: return "5"; case 24: return "="
        case 25: return "9"; case 26: return "7"; case 27: return "-"; case 28: return "8"
        case 29: return "0"; case 30: return "]"; case 31: return "O"; case 32: return "U"
        case 33: return "["; case 34: return "I"; case 35: return "P"; case 36: return "↵"
        case 37: return "L"; case 38: return "J"; case 39: return "'"; case 40: return "K"
        case 41: return ";"; case 42: return "\\"; case 43: return ","; case 44: return "/"
        case 45: return "N"; case 46: return "M"; case 47: return "."; case 48: return "Tab"
        case 49: return "Space"; case 50: return "`"; case 51: return "⌫"; case 53: return "Esc"
        case 56: return "⇧L"; case 57: return "Caps"; case 58: return "⌥L"; case 59: return "⌃L"
        case 60: return "⇧R"; case 61: return "⌥R"; case 62: return "⌃R"
        case 123: return "←"; case 124: return "→"; case 125: return "↓"; case 126: return "↑"
        default: return "K\(keyCode)"
        }
    }

    /** Heatmap intensity 0...1 for a macOS virtual key code. */
    func intensity(forKeyCode keyCode: Int64) -> Double {
        let maxCount = Double(snapshot.keyCounts.values.max() ?? 1)
        guard maxCount > 0 else { return 0 }
        let c = Double(snapshot.keyCounts[String(keyCode)] ?? 0)
        // sqrt scale makes mid-frequency keys visible instead of everything looking dark next to E/Space
        return sqrt(c / maxCount)
    }
}
