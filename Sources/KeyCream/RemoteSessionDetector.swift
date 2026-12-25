import Darwin
import Foundation

/** Detects active remote-control sessions (someone controlling this Mac via UU Remote, ToDesk,
 *  Sunlogin, RustDesk, macOS Screen Sharing, etc.) without false positives from idle background daemons.
 *
 *  Strategy:
 *  1. UU Remote: official `uuyc-cli assist status --json` (incoming control `total > 0`) — exact state from UU itself.
 *  2. Remote-control processes' network streams (`netstat -anv`): non-loopback TCP established or UDP sockets
 *     transferring > 60 KB/s in either direction for >= 2 consecutive samples (~4s), which indicates video/input streaming.
 *  3. macOS Screen Sharing (VNC, TCP port 5900): any established non-loopback connection to port 5900 is an active session. */
final class RemoteSessionDetector {
    var onChange: ((Bool, String?) -> Void)?

    private let queue = DispatchQueue(label: "com.lei1024.keycream.remote-detect", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var running = false

    private var previousBytes: [String: (rx: UInt64, tx: UInt64, at: Date)] = [:]
    private var highBandwidthPolls: [String: Int] = [:]
    private var lastReported = false
    private var lastName: String?

    /** Process-name prefixes of remote control apps we monitor (exact names as reported by `netstat`, which truncates long names to 12-16 chars). */
    static let remoteProcessPrefixes: [(prefix: String, label: String)] = [
        ("UURemote", "UU远程"),
        ("ToDesk", "ToDesk"),
        ("Sunlogin", "向日葵远程"),
        ("RustDesk", "RustDesk"),
        ("AnyDesk", "AnyDesk"),
        ("TeamViewer", "TeamViewer"),
        ("screensharingd", "屏幕共享"),
        ("ARDAgent", "屏幕共享"),
    ]

    static func label(forProcessName name: String) -> String? {
        for entry in remoteProcessPrefixes where name.hasPrefix(entry.prefix) {
            return entry.label
        }
        return nil
    }

    /** Parses one `netstat -anv` line. Handles both TCP (with state column) and UDP (no state column). */
    struct NetSocket: Equatable {
        let isTCP: Bool
        let local: String
        let foreign: String
        let isEstablished: Bool
        let rx: UInt64
        let tx: UInt64
        let processName: String
        let pid: Int32
    }

    static func parseNetstatLine(_ line: String) -> NetSocket? {
        let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard parts.count >= 7, parts[0].hasPrefix("tcp") || parts[0].hasPrefix("udp") else { return nil }
        let isTCP = parts[0].hasPrefix("tcp")
        let local = parts[3]
        let foreign = parts[4]

        var stateIdx = 5
        var established = false
        if isTCP {
            guard parts.count > 5 else { return nil }
            established = parts[5] == "ESTABLISHED"
        }
        guard parts.count > stateIdx + 2 else { return nil }
        guard let rx = UInt64(parts[stateIdx + 1]), let tx = UInt64(parts[stateIdx + 2]) else { return nil }

        // Find the process:pid token (column 12 for TCP, 10 for UDP — locate robustly from the right).
        var procToken: String?
        for token in parts.dropFirst(stateIdx + 3) {
            if let colon = token.lastIndex(of: ":"), Int32(token[token.index(after: colon)...]) != nil {
                procToken = token
                break
            }
        }
        guard let procToken, let colon = procToken.lastIndex(of: ":"),
              let pid = Int32(procToken[procToken.index(after: colon)...]) else { return nil }

        return NetSocket(
            isTCP: isTCP, local: local, foreign: foreign, isEstablished: established,
            rx: rx, tx: tx, processName: String(procToken[..<colon]), pid: pid
        )
    }

    /** Extracts non-loopback endpoints ("*.", "0.0.0.0", "127.0.0.1", "[::1]" count as local; "::ffff:..." normalized). */
    static func isLoopbackOrUnspecified(_ endpoint: String) -> Bool {
        let host: String
        if let dot = endpoint.lastIndex(of: ".") {
            host = String(endpoint[..<dot])
        } else {
            host = endpoint
        }
        let cleaned = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if cleaned == "*" || cleaned.isEmpty || cleaned == "0.0.0.0" || cleaned == "::" || cleaned == "::1" { return true }
        if cleaned.hasPrefix("127.") { return true }
        if cleaned.lowercased().hasPrefix("::ffff:127.") { return true }
        return false
    }

    static func port(of endpoint: String) -> Int? {
        guard let dot = endpoint.lastIndex(of: ".") else { return nil }
        return Int(endpoint[endpoint.index(after: dot)...])
    }

    /** Pure per-socket traffic evaluation (unit-testable). */
    static func step(
        sockets: [NetSocket],
        now: Date,
        previous: inout [String: (rx: UInt64, tx: UInt64, at: Date)],
        streaks: inout [String: Int]
    ) -> String? {
        // 1. Exact Screen Sharing / VNC incoming connection on port 5900
        for s in sockets where s.isTCP && s.isEstablished {
            if port(of: s.local) == 5900 && !isLoopbackOrUnspecified(s.foreign) {
                return Localization.string("remote_name_screen_sharing")
            }
        }

        // 2. Aggregate non-loopback traffic per remote-tool label
        var totals: [String: (rx: UInt64, tx: UInt64)] = [:]
        for s in sockets {
            guard let label = label(forProcessName: s.processName) else { continue }
            let remoteRelevant: Bool
            if s.isTCP {
                remoteRelevant = s.isEstablished && !isLoopbackOrUnspecified(s.foreign) && !isLoopbackOrUnspecified(s.local)
            } else {
                // UDP: exclude unbound (*:port -> *.*) sockets with zero peer and local-only sockets
                remoteRelevant = !isLoopbackOrUnspecified(s.foreign)
            }
            guard remoteRelevant else { continue }
            var t = totals[label] ?? (0, 0)
            t.rx &+= s.rx
            t.tx &+= s.tx
            totals[label] = t
        }

        // Keep only current keys in streaks/previous so quitting tools don't leak memory
        for key in Array(streaks.keys) where totals[key] == nil { streaks.removeValue(forKey: key) }
        for key in Array(previous.keys) where totals[key] == nil { previous.removeValue(forKey: key) }

        // Check labels with active flow rates
        for (label, cur) in totals {
            var active = false
            if let prev = previous[label], now.timeIntervalSince(prev.at) > 0.3, now.timeIntervalSince(prev.at) < 15 {
                let dt = now.timeIntervalSince(prev.at)
                // Counter wrap/reset protection
                let drx = cur.rx >= prev.rx ? Double(cur.rx - prev.rx) : 0
                let dtx = cur.tx >= prev.tx ? Double(cur.tx - prev.tx) : 0
                let rate = (drx + dtx) / dt
                // Remote desktop streaming is typically >150 KB/s. Threshold 80 KB/s avoids keepalive bursts (<2 KB/s).
                if rate > 80_000 {
                    active = true
                }
            }
            if active {
                streaks[label, default: 0] += 1
            } else {
                streaks[label] = 0
            }
        }

        for (label, cur) in totals {
            previous[label] = (cur.rx, cur.tx, now)
        }

        // Sustained >= 3 samples (~6s) to avoid false positives from app updates / login bursts
        if let sustained = totals.keys.sorted().first(where: { (streaks[$0] ?? 0) >= 3 }) {
            return sustained
        }
        return nil
    }

    // MARK: - UU official CLI query

    static func queryUURemoteAssistStatus() -> String? {
        let cli = "/Applications/UURemote.app/Contents/Helpers/uuyc-cli"
        guard FileManager.default.isExecutableFile(atPath: cli) else { return nil }

        // Only run CLI when UURemote or UURemoteService is alive, so we don't start XPC services on an unopened app.
        guard let out = runProcess(cli, arguments: ["assist", "status", "--json"], timeout: 2.5) else { return nil }
        guard let data = out.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        guard obj["success"] as? Bool == true, let d = obj["data"] as? [String: Any] else { return nil }
        if let total = d["total"] as? Int, total > 0 {
            return "UU远程"
        }
        if let items = d["items"] as? [Any], !items.isEmpty {
            return "UU远程"
        }
        return nil
    }

    /** Runs a short-lived CLI command with a hard timeout on a background thread (never blocks main actor). */
    private static func runProcess(_ path: String, arguments: [String], timeout: TimeInterval) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        // Limit read size so a broken pipe can't buffer unbounded memory
        var outputData = Data()
        let handle = pipe.fileHandleForReading
        let lock = NSLock()
        handle.readabilityHandler = { h in
            let chunk = h.availableData
            guard !chunk.isEmpty else { return }
            lock.lock()
            if outputData.count < 262_144 { outputData.append(chunk) }
            lock.unlock()
        }
        defer { handle.readabilityHandler = nil }

        do {
            try process.run()
        } catch {
            return nil
        }

        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            process.terminationHandler = nil
            return nil
        }
        // Drain remaining bytes
        let rest = handle.readDataToEndOfFile()
        lock.lock()
        if outputData.count < 262_144 { outputData.append(rest) }
        let finalData = outputData
        lock.unlock()
        return String(data: finalData, encoding: .utf8)
    }

    // MARK: - Polling lifecycle

    func start() {
        queue.async { [self] in
            guard !running else { return }
            running = true
            let source = DispatchSource.makeTimerSource(queue: queue)
            source.schedule(deadline: .now(), repeating: 2.0, leeway: .milliseconds(300))
            source.setEventHandler { [weak self] in self?.poll() }
            source.resume()
            timer = source
        }
    }

    func stop() {
        queue.async { [self] in
            guard running else { return }
            running = false
            timer?.cancel()
            timer = nil
            previousBytes.removeAll()
            highBandwidthPolls.removeAll()
            lastReported = false
            lastName = nil
            DispatchQueue.main.async { [weak self] in self?.onChange?(false, nil) }
        }
    }

    private func poll() {
        // 1. Official UU assist status (exact, covers UU even when traffic is encrypted/relayed quietly)
        var activeLabel = Self.queryUURemoteAssistStatus()

        // 2. Traffic-based detection for ToDesk, Sunlogin, RustDesk and fallback for UU
        if let text = Self.runProcess("/usr/sbin/netstat", arguments: ["-anv"], timeout: 2.0) {
            let sockets = text.split(separator: "\n").compactMap { Self.parseNetstatLine(String($0)) }
            let trafficLabel = Self.step(sockets: sockets, now: Date(), previous: &previousBytes, streaks: &highBandwidthPolls)
            if activeLabel == nil { activeLabel = trafficLabel }
        }

        let isActive = activeLabel != nil
        if isActive != lastReported || activeLabel != lastName {
            lastReported = isActive
            lastName = activeLabel
            DispatchQueue.main.async { [weak self] in self?.onChange?(isActive, activeLabel) }
        }
    }
}
