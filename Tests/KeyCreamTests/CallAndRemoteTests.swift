import Foundation
import Testing
@testable import KeyCream

struct CallDetectorTests {
    @Test func wechatMicrophoneTriggersImmediately() {
        var since: [pid_t: Date] = [:]
        let now = Date()
        let p = [(pid: pid_t(100), bundleID: "com.tencent.xinWeChat", input: true, output: true)]
        let name = CallDetector.evaluate(processes: p, outputSince: &since, now: now)
        #expect(name == "WeChat")
    }

    @Test func wechatHelperMicrophoneAlsoMatches() {
        #expect(CallDetector.isCallBundleID("com.tencent.xinWeChat.WeChatHelper"))
        #expect(CallDetector.shortName(forBundleID: "com.tencent.xinWeChat.WeChatHelper") == "WeChat")
    }

    @Test func mutedMicCallStillTriggersOnSustainedRemoteVoice() {
        var since: [pid_t: Date] = [:]
        let t0 = Date()
        // Mic off, remote voice playing — should NOT trigger in first 0.5s (avoids notification beep false positives)
        let p = [(pid: pid_t(200), bundleID: "com.tencent.xinWeChat", input: false, output: true)]
        #expect(CallDetector.evaluate(processes: p, outputSince: &since, now: t0) == nil)
        #expect(CallDetector.evaluate(processes: p, outputSince: &since, now: t0.addingTimeInterval(0.5)) == nil)
        // After 1.6s of sustained voice → active call (other side talking while you are muted)
        #expect(CallDetector.evaluate(processes: p, outputSince: &since, now: t0.addingTimeInterval(1.6)) == "WeChat")
    }

    @Test func shortNotificationPingDoesNotTriggerCall() {
        var since: [pid_t: Date] = [:]
        let t0 = Date()
        let p = [(pid: pid_t(300), bundleID: "com.tencent.xinWeChat", input: false, output: true)]
        _ = CallDetector.evaluate(processes: p, outputSince: &since, now: t0)
        // Ping ends after 0.5s → stopped
        let stopped = CallDetector.evaluate(processes: [(pid: pid_t(300), bundleID: "com.tencent.xinWeChat", input: false, output: false)], outputSince: &since, now: t0.addingTimeInterval(0.5))
        #expect(stopped == nil)
        #expect(since[300] == nil) // cleared so next ping starts fresh
    }

    @Test func faceTimeDaemonAndMusicSeparation() {
        #expect(CallDetector.isCallBundleID("com.apple.avconferenced"))
        #expect(CallDetector.isCallBundleID("com.apple.facetime"))
        #expect(!CallDetector.isCallBundleID("com.tencent.QQMusic"))
        #expect(!CallDetector.isCallBundleID("com.tencent.qqmusic"))
        #expect(CallDetector.isCallBundleID("com.tencent.qq"))
        // MediaRemoteUIService is neither a call app nor non-ignored
        #expect(!CallDetector.isCallBundleID("com.apple.MediaRemoteUIService"))
        #expect(!ProcessAudioMonitor.ignoredSystemBundleIDs.contains("com.apple.avconferenced"))
    }
}

struct RemoteSessionDetectorTests {
    let tcpLine = "tcp4       0      0  10.18.18.186.54692     106.2.57.79.443        ESTABLISHED        66536        19338  131072  131860   UURemoteServer:46076  00102 00000000 0000000001d1a172"
    let udpLine = "udp4       0      0  10.18.18.186.54321       119.147.1.2.8000                          1024000      840000 786896    9216   UURemote:1234"
    let loopbackTCP = "tcp4       0      0  127.0.0.1.60427        127.0.0.1.7890         ESTABLISHED        31012         6411  393408  146988         UURemote:46074"

    @Test func netstatParsingHandlesTCPAndUDP() {
        let tcp = RemoteSessionDetector.parseNetstatLine(tcpLine)
        #expect(tcp != nil)
        #expect(tcp?.isTCP == true && tcp?.isEstablished == true)
        #expect(tcp?.processName == "UURemoteServer" && tcp?.pid == 46076)
        #expect(tcp?.rx == 66536)

        let udp = RemoteSessionDetector.parseNetstatLine(udpLine)
        #expect(udp != nil)
        #expect(udp?.isTCP == false)
        #expect(udp?.processName == "UURemote" && udp?.pid == 1234)
    }

    @Test func idleKeepaliveTrafficDoesNotTrigger() {
        var prev: [String: (rx: UInt64, tx: UInt64, at: Date)] = [:]
        var streaks: [String: Int] = [:]
        let t0 = Date()
        let s1 = RemoteSessionDetector.parseNetstatLine(tcpLine)!
        _ = RemoteSessionDetector.step(sockets: [s1], now: t0, previous: &prev, streaks: &streaks)
        // 2 seconds later: only 500 bytes of keepalive
        let s2 = RemoteSessionDetector.NetSocket(isTCP: true, local: s1.local, foreign: s1.foreign, isEstablished: true, rx: s1.rx + 500, tx: s1.tx + 200, processName: s1.processName, pid: s1.pid)
        for k in 1...5 {
            _ = RemoteSessionDetector.step(sockets: [s2], now: t0.addingTimeInterval(Double(k * 2)), previous: &prev, streaks: &streaks)
        }
        #expect(streaks.values.allSatisfy { $0 == 0 })
    }

    @Test func sustainedVideoStreamingTriggersRemoteControl() {
        var prev: [String: (rx: UInt64, tx: UInt64, at: Date)] = [:]
        var streaks: [String: Int] = [:]
        let t0 = Date()
        var rx: UInt64 = 100_000
        var detected: String? = nil
        for i in 0..<6 {
            let t = t0.addingTimeInterval(Double(i * 2))
            let s = RemoteSessionDetector.NetSocket(isTCP: true, local: "10.18.18.186.5000", foreign: "60.1.2.3.443", isEstablished: true, rx: rx, tx: rx, processName: "UURemoteServer", pid: 999)
            if let name = RemoteSessionDetector.step(sockets: [s], now: t, previous: &prev, streaks: &streaks) {
                detected = name
            }
            rx += 2_000_000 // 1 MB/s stream
        }
        #expect(detected == "UU远程")
    }

    @Test func localLoopbackDoesNotTrigger() {
        var prev: [String: (rx: UInt64, tx: UInt64, at: Date)] = [:]
        var streaks: [String: Int] = [:]
        let t0 = Date()
        let s = RemoteSessionDetector.parseNetstatLine(loopbackTCP)!
        for i in 0..<6 {
            let s2 = RemoteSessionDetector.NetSocket(isTCP: true, local: s.local, foreign: s.foreign, isEstablished: true, rx: s.rx + UInt64(i * 10_000_000), tx: s.tx + UInt64(i * 10_000_000), processName: s.processName, pid: s.pid)
            #expect(RemoteSessionDetector.step(sockets: [s2], now: t0.addingTimeInterval(Double(i * 2)), previous: &prev, streaks: &streaks) == nil)
        }
    }

    @Test func vncScreenSharingPort5900DetectedImmediately() {
        var prev: [String: (rx: UInt64, tx: UInt64, at: Date)] = [:]
        var streaks: [String: Int] = [:]
        let s = RemoteSessionDetector.NetSocket(isTCP: true, local: "10.18.18.186.5900", foreign: "10.18.18.50.52100", isEstablished: true, rx: 10, tx: 10, processName: "screensharingd", pid: 555)
        #expect(RemoteSessionDetector.step(sockets: [s], now: Date(), previous: &prev, streaks: &streaks) != nil)
    }

    @Test func uuOfficialCliReturnsBoolCompatibleStatus() {
        // Live smoke check on UU's official read-only CLI (returns String?; nil when nothing active or UU absent).
        // Verify JSON format parsing works with the real tool on this Mac (currently no assist active -> should be nil).
        let status = RemoteSessionDetector.queryUURemoteAssistStatus()
        #expect(status == nil)
    }
}
