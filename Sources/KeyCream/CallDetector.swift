import CoreAudio
import Foundation

/** Detects voice/video calls — WeChat voice/video, FaceTime, Zoom, Tencent Meeting, etc.
 *  Checks both microphone use and sustained voice output from known call apps, so a muted-mic call
 *  (when the other person is speaking) still lowers key sounds, while ignoring short chat pings. */
final class CallDetector {
    var onChange: ((Bool, String?) -> Void)?

    private let queue = DispatchQueue(label: "com.lei1024.keycream.call-detector", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var running = false
    private var outputSince: [pid_t: Date] = [:]
    private var lastReportedActive = false
    private var lastAppName: String?

    /** Call apps matched by Bundle ID prefix. Prefixes intentionally exclude music players
     *  (e.g. QQMusic `com.tencent.qqmusic` vs QQ `com.tencent.qq`). */
    static let callBundlePrefixes: [String] = [
        "com.tencent.xinwechat",              // WeChat + WeChatHelper
        "com.tencent.wework",                 // WeCom (企业微信)
        "us.zoom.",                           // Zoom
        "com.microsoft.teams",                // Microsoft Teams
        "com.skype.skype",                    // Skype
        "com.cisco.webex",                    // Webex
        "com.tencent.meeting",                // Tencent Meeting (腾讯会议)
        "com.tencent.voovmeeting",            // VooV Meeting
        "com.bytedance.lark",                 // Feishu / Lark
        "com.ss.lark",
        "com.alibaba.dingtalkmac",            // DingTalk (钉钉)
        "com.dingtalk",
        "com.tinyspeck.slackmacgap",          // Slack huddles
        "ru.keepcoder.telegram",              // Telegram macOS
        "org.telegram.desktop",               // Telegram Desktop
        "com.hnc.discord",                    // Discord
        "com.apple.facetime",                 // FaceTime
        "com.apple.avconferenced",            // FaceTime / Continuity Camera AVConference daemon
    ]

    static let callExactBundleIDs: Set<String> = [
        "com.tencent.qq",
        "com.tencent.qqmac",
    ]

    static func isCallBundleID(_ rawBundleID: String?) -> Bool {
        guard let raw = rawBundleID?.lowercased() else { return false }
        if callExactBundleIDs.contains(raw) { return true }
        return callBundlePrefixes.contains { raw.hasPrefix($0) }
    }

    /** Pure decision over a snapshot so it can be unit-tested without live audio.
     *  - Microphone running by a call app → call immediately.
     *  - Audio output by a call app continuously for `outputHoldSeconds` → call (other person talking).
     *  Short notification sounds (< `outputHoldSeconds`) clear without triggering. */
    static func evaluate(
        processes: [(pid: pid_t, bundleID: String?, input: Bool, output: Bool)],
        outputSince: inout [pid_t: Date],
        now: Date,
        outputHoldSeconds: TimeInterval = 1.5
    ) -> String? {
        var outputMatchedName: String?
        var livePIDs = Set<pid_t>()

        for p in processes where isCallBundleID(p.bundleID) {
            livePIDs.insert(p.pid)
            if p.input {
                return shortName(forBundleID: p.bundleID)
            }
            if p.output {
                let since = outputSince[p.pid] ?? now
                outputSince[p.pid] = since
                if now.timeIntervalSince(since) >= outputHoldSeconds, outputMatchedName == nil {
                    outputMatchedName = shortName(forBundleID: p.bundleID)
                }
            } else {
                outputSince[p.pid] = nil
            }
        }
        for key in Array(outputSince.keys) where !livePIDs.contains(key) {
            outputSince.removeValue(forKey: key)
        }
        return outputMatchedName
    }

    static func shortName(forBundleID bundleID: String?) -> String {
        guard let bid = bundleID?.lowercased() else { return Localization.string("call_default_name") }
        if bid.hasPrefix("com.tencent.xinwechat") { return "WeChat" }
        if bid.hasPrefix("com.tencent.wework") { return "WeCom" }
        if bid.hasPrefix("com.tencent.qq") { return "QQ" }
        if bid.hasPrefix("us.zoom.") { return "Zoom" }
        if bid.hasPrefix("com.microsoft.teams") { return "Teams" }
        if bid.contains("meeting") { return "Tencent Meeting" }
        if bid.contains("lark") { return "Lark" }
        if bid.contains("dingtalk") { return "DingTalk" }
        if bid.contains("facetime") || bid.contains("avconferenced") { return "FaceTime" }
        if bid.contains("telegram") { return "Telegram" }
        if bid.contains("skype") { return "Skype" }
        if bid.contains("discord") { return "Discord" }
        return Localization.string("call_default_name")
    }

    func start() {
        queue.async { [self] in
            guard !running else { return }
            running = true
            let source = DispatchSource.makeTimerSource(queue: queue)
            source.schedule(deadline: .now(), repeating: 1.0, leeway: .milliseconds(200))
            source.setEventHandler { [weak self] in self?.evaluate() }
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
            outputSince.removeAll()
            lastReportedActive = false
            lastAppName = nil
            DispatchQueue.main.async { [weak self] in self?.onChange?(false, nil) }
        }
    }

    private func evaluate() {
        let processes = Self.snapshotProcesses()
        let name = CallDetector.evaluate(processes: processes, outputSince: &outputSince, now: Date())
        let active = name != nil
        if active != lastReportedActive || name != lastAppName {
            lastReportedActive = active
            lastAppName = name
            DispatchQueue.main.async { [weak self] in self?.onChange?(active, name) }
        }
    }

    static func snapshotProcesses() -> [(pid: pid_t, bundleID: String?, input: Bool, output: Bool)] {
        let me = getpid()
        return ProcessAudioMonitor.processObjects().compactMap { object in
            let pid = ProcessAudioMonitor.uint32Property(kAudioProcessPropertyPID, of: object).map(pid_t.init) ?? 0
            guard pid != me, pid != 0 else { return nil }
            let input = ProcessAudioMonitor.uint32Property(kAudioProcessPropertyIsRunningInput, of: object) == 1
            let output = ProcessAudioMonitor.uint32Property(kAudioProcessPropertyIsRunningOutput, of: object) == 1
            guard input || output else { return nil }
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyBundleID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var value: CFString?
            var size = UInt32(MemoryLayout<CFString?>.size)
            let status = withUnsafeMutablePointer(to: &value) { ptr in
                AudioObjectGetPropertyData(object, &address, 0, nil, &size, ptr)
            }
            let bundleID = (status == noErr) ? (value as String?) : nil
            return (pid, bundleID, input, output)
        }
    }
}
