import AppKit
import CoreGraphics
import Foundation

struct RawKeyEvent: Sendable {
    let keyCode: Int64
    let isDown: Bool
    let isRepeat: Bool
    let flags: CGEventFlags
}

/** Listen-only event tap on its own thread so menu/UI work never delays key sounds.
 *  Reports key press/release, mouse down/up, and accurate modifier transitions. */
final class KeyboardMonitor {
    struct Callbacks: Sendable {
        var onKey: @Sendable (RawKeyEvent) -> Void
        var onMouse: @Sendable (_ button: Int, _ isDown: Bool) -> Void
    }

    private var callbacks: Callbacks?
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var thread: Thread?
    private var workerRunLoop: CFRunLoop?
    private let lock = NSLock()
    private var enabledFlags: CGEventMask = 0

    static var hasPermission: Bool { CGPreflightListenEventAccess() }

    @discardableResult
    static func requestPermission() -> Bool { CGRequestListenEventAccess() }

    var isRunning: Bool { lock.lock(); defer { lock.unlock() }; return tap != nil }
    var isHealthy: Bool { lock.lock(); defer { lock.unlock() }; return tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    /** Starts listening with keyboard (always), mouse (optional) and keeps modifiers tracked. */
    @discardableResult
    func start(mouseEnabled: Bool, callbacks: Callbacks) -> Bool {
        stop()
        self.callbacks = callbacks

        var mask: CGEventMask = CGEventMask(1 << CGEventType.keyDown.rawValue)
            | CGEventMask(1 << CGEventType.keyUp.rawValue)
            | CGEventMask(1 << CGEventType.flagsChanged.rawValue)
            | CGEventMask(1 << NSEvent.EventType.systemDefined.rawValue)
        if mouseEnabled {
            mask |= CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
            mask |= CGEventMask(1 << CGEventType.leftMouseUp.rawValue)
            mask |= CGEventMask(1 << CGEventType.rightMouseDown.rawValue)
            mask |= CGEventMask(1 << CGEventType.rightMouseUp.rawValue)
            mask |= CGEventMask(1 << CGEventType.otherMouseDown.rawValue)
            mask |= CGEventMask(1 << CGEventType.otherMouseUp.rawValue)
        }

        let sem = DispatchSemaphore(value: 0)
        var created: CFMachPort?
        let worker = Thread { [weak self] in
            guard let self else { sem.signal(); return }
            let t = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .listenOnly,
                eventsOfInterest: mask,
                callback: KeyboardMonitor.tapCallback,
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            )
            guard let t else { sem.signal(); return }
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
            let rl = CFRunLoopGetCurrent()
            self.lock.lock()
            self.tap = t
            self.runLoopSource = source
            self.workerRunLoop = rl
            self.enabledFlags = mask
            self.lock.unlock()

            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: t, enable: true)
            sem.signal()
            CFRunLoopRun()
        }
        worker.name = "com.lei1024.keycream.eventtap"
        worker.qualityOfService = .userInteractive
        thread = worker
        worker.start()
        sem.wait()

        lock.lock()
        created = tap
        lock.unlock()
        return created != nil
    }

    func stop() {
        lock.lock()
        let currentTap = tap
        let loop = workerRunLoop
        tap = nil
        runLoopSource = nil
        workerRunLoop = nil
        lock.unlock()

        if let currentTap {
            CGEvent.tapEnable(tap: currentTap, enable: false)
            CFMachPortInvalidate(currentTap)
        }
        if let loop {
            CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue as CFString) {
                CFRunLoopStop(loop)
            }
            CFRunLoopWakeUp(loop)
        }
        thread = nil
        callbacks = nil
    }

    private static let tapCallback: CGEventTapCallBack = { _, type, event, userInfo in
        if let userInfo {
            let monitor = Unmanaged<KeyboardMonitor>.fromOpaque(userInfo).takeUnretainedValue()
            monitor.handle(type: type, event: event)
        }
        return Unmanaged.passUnretained(event)
    }

    private static let modifierKeyCodes: Set<Int64> = [54, 55, 56, 60, 58, 61, 59, 62, 63, 57]
    private static let capsLockKeyCode: Int64 = 57

    private static let mediaKeyPositions: [Int: Int64] = [
        3: 122, 2: 120, 22: 96, 21: 97, 20: 98, 18: 98, 16: 100, 19: 101, 17: 101, 7: 109, 1: 103, 0: 111,
    ]

    private func handle(type: CGEventType, event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            lock.lock()
            let t = tap
            lock.unlock()
            if let t { CGEvent.tapEnable(tap: t, enable: true) }

        case .keyDown:
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            callbacks?.onKey(RawKeyEvent(keyCode: keyCode, isDown: true, isRepeat: isRepeat, flags: event.flags))

        case .keyUp:
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            callbacks?.onKey(RawKeyEvent(keyCode: keyCode, isDown: false, isRepeat: false, flags: event.flags))

        case .flagsChanged:
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            guard Self.modifierKeyCodes.contains(keyCode) else { return }
            // Caps Lock sends a single flagsChanged on press AND on release; only the LED turning on is the press.
            let isDown: Bool
            if keyCode == Self.capsLockKeyCode {
                isDown = event.flags.contains(.maskAlphaShift)
            } else {
                isDown = KeyMapper.isModifierDown(keyCode: keyCode, flags: event.flags)
            }
            callbacks?.onKey(RawKeyEvent(keyCode: keyCode, isDown: isDown, isRepeat: false, flags: event.flags))

        case .leftMouseDown: callbacks?.onMouse(0, true)
        case .leftMouseUp: callbacks?.onMouse(0, false)
        case .rightMouseDown: callbacks?.onMouse(1, true)
        case .rightMouseUp: callbacks?.onMouse(1, false)
        case .otherMouseDown: callbacks?.onMouse(Int(event.getIntegerValueField(.mouseEventButtonNumber)), true)
        case .otherMouseUp: callbacks?.onMouse(Int(event.getIntegerValueField(.mouseEventButtonNumber)), false)

        default:
            if UInt(type.rawValue) == NSEvent.EventType.systemDefined.rawValue {
                handleMediaKey(event)
            }
        }
    }

    private func handleMediaKey(_ cgEvent: CGEvent) {
        guard let event = NSEvent(cgEvent: cgEvent), event.subtype.rawValue == 8 else { return }
        let data = event.data1
        let isDown = (data & 0xFF00) >> 8 == 0x0A
        let isRepeat = data & 0x1 != 0
        guard let keyCode = Self.mediaKeyPositions[(data & 0xFFFF_0000) >> 16], !isRepeat else { return }
        // Media keys report press and release packed in data1: emit matching down/up pair.
        callbacks?.onKey(RawKeyEvent(keyCode: keyCode, isDown: isDown, isRepeat: false, flags: []))
        if isDown {
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.08) { [weak self] in
                self?.callbacks?.onKey(RawKeyEvent(keyCode: keyCode, isDown: false, isRepeat: false, flags: []))
            }
        }
    }
}
