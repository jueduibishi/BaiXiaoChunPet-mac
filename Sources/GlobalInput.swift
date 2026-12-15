import AppKit
import CoreGraphics

/// 全局键鼠监听（替代 Windows 版的低级钩子），只读、不拦截事件。
///
/// 实现用的是 `CGEventTap`（`.listenOnly`），而不是 `NSEvent.addGlobalMonitorForEvents`：
/// NSEvent 的全局监听里，按键事件被 Apple 限定为「必须被信任用于辅助功能」才会送达，
/// 也就是要用户开「辅助功能（可控制所有 App）」这类高权限；而 CGEventTap 的 listenOnly
/// 模式只需要「输入监控（Input Monitoring）」一项，权限更轻，效果一样：
/// 键盘敲击、鼠标点击、滚轮都能收到，只是不能修改事件（我们本来也不需要改）。
///
/// 没授权时 tap 创建失败，键盘联动自动失效，鼠标位置靠宿主轮询照常工作，桌宠本身不崩。
final class GlobalInput {
    var onKey: ((String, Bool) -> Void)?
    var onMouse: ((String, Bool) -> Void)?
    var onWheel: ((String) -> Void)?
    /// ⌘Y：静音开关（全局生效，不需要窗口获得焦点）
    var onCommandY: (() -> Void)?
    /// ⌘R：重载皮肤
    var onCommandR: (() -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var runLoop: CFRunLoop?
    private var thread: Thread?
    private var running = false

    private static let keyCodes: [UInt16: String] = [
        0: "KeyA", 1: "KeyS", 2: "KeyD", 3: "KeyF", 4: "KeyH", 5: "KeyG",
        6: "KeyZ", 7: "KeyX", 8: "KeyC", 9: "KeyV", 11: "KeyB",
        12: "KeyQ", 13: "KeyW", 14: "KeyE", 15: "KeyR", 16: "KeyY", 17: "KeyT",
        18: "Digit1", 19: "Digit2", 20: "Digit3", 21: "Digit4", 22: "Digit6",
        23: "Digit5", 25: "Digit9", 26: "Digit7", 28: "Digit8", 29: "Digit0",
        24: "Equal", 27: "Minus", 30: "BracketRight", 33: "BracketLeft",
        31: "KeyO", 32: "KeyU", 34: "KeyI", 35: "KeyP",
        37: "KeyL", 38: "KeyJ", 40: "KeyK", 39: "Quote", 41: "Semicolon",
        42: "Backslash", 43: "Comma", 44: "Slash", 47: "Period", 45: "KeyN", 46: "KeyM",
        36: "Enter", 48: "Tab", 49: "Space", 50: "Backquote", 51: "Backspace",
        53: "Escape", 57: "CapsLock",
        54: "MetaRight", 55: "MetaLeft", 56: "ShiftLeft", 58: "AltLeft",
        59: "ControlLeft", 60: "ShiftRight", 61: "AltRight", 62: "ControlRight",
        123: "ArrowLeft", 124: "ArrowRight", 125: "ArrowDown", 126: "ArrowUp",
        71: "NumpadClear", 76: "NumpadEnter", 81: "NumpadEqual", 82: "Numpad0",
        83: "Numpad1", 84: "Numpad2", 85: "Numpad3", 86: "Numpad4", 87: "Numpad5",
        88: "Numpad6", 89: "Numpad7", 91: "Numpad8", 92: "Numpad9",
        117: "Delete",
    ]

    // MARK: - 权限（只需要「输入监控」一项）

    /// 是否已获得「输入监控」权限
    static func hasInputMonitoring() -> Bool {
        CGPreflightListenEventAccess()
    }

    /// 向系统申请「输入监控」权限：系统会弹窗并把本 app 登记进列表。
    /// 已经拒绝过时系统不再弹窗，只能去设置里手动打开。
    @discardableResult
    static func requestInputMonitoring() -> Bool {
        let ok = CGRequestListenEventAccess()
        Log.write("申请「输入监控」权限：返回 \(ok)")
        return ok
    }

    /// 权限状态 + 可读描述，用于日志和菜单
    static func permissionReport() -> (inputMonitoring: Bool, text: String) {
        let im = hasInputMonitoring()
        return (im, im ? "已开启" : "缺「输入监控」")
    }

    // MARK: - 启停

    /// 权限齐了才真正装上监听器；返回是否成功
    @discardableResult
    func startIfPermitted() -> Bool {
        stop()
        guard GlobalInput.hasInputMonitoring() else { return false }
        start()
        return true
    }

    func start() {
        stop()
        guard let tap = makeTap() else { return }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        self.source = source
        running = true

        let thread = Thread { [weak self] in
            guard let self else { return }
            let runLoop = CFRunLoopGetCurrent()
            self.runLoop = runLoop
            CFRunLoopAddSource(runLoop, source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            // running 在 stop() 里置 false，CFRunLoopStop 会让 CFRunLoopRun 立刻返回
            while self.running {
                CFRunLoopRunInMode(.defaultMode, 0.5, false)
            }
            CFRunLoopRemoveSource(runLoop, source, .commonModes)
        }
        thread.name = "BaiXiaoChun.InputTap"
        thread.qualityOfService = .userInteractive
        self.thread = thread
        thread.start()
    }

    func stop() {
        running = false
        if let runLoop {
            CFRunLoopStop(runLoop)
        }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        tap = nil
        source = nil
        runLoop = nil
        thread = nil
    }

    /// 装一个 listenOnly 的 CGEventTap：只旁听，不改事件、不拦事件
    private func makeTap() -> CFMachPort? {
        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.rightMouseUp.rawValue) |
            (1 << CGEventType.otherMouseDown.rawValue) |
            (1 << CGEventType.otherMouseUp.rawValue) |
            (1 << CGEventType.scrollWheel.rawValue)

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let input = Unmanaged<GlobalInput>.fromOpaque(refcon).takeUnretainedValue()

                // 系统会因为超时或用户操作把 tap 停掉。已授权就自动重新打开；
                // 没授权（「输入监控」还关着）时会一直被停用，这里只提示一次，不刷屏。
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if GlobalInput.hasInputMonitoring() {
                        if let tap = input.tap {
                            CGEvent.tapEnable(tap: tap, enable: true)
                        }
                        input.noteDisabled(reason: type == .tapDisabledByTimeout ? "超时" : "用户输入")
                    } else {
                        input.noteUnauthorized()
                    }
                    return Unmanaged.passUnretained(event)
                }
                input.handle(type: type, event: event)
                return Unmanaged.passUnretained(event)
            },
            userInfo: refcon
        ) else {
            Log.write("[input] 创建 CGEventTap 失败（通常是「输入监控」还没授权）")
            return nil
        }
        return tap
    }

    // MARK: - 事件翻译

    /// tap 回调运行在独立线程，回调一律切回主线程，避免碰 UI/WebView 时跨线程
    private func handle(type: CGEventType, event: CGEvent) {
        switch type {
        case .keyDown, .keyUp:
            let raw = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            guard let code = GlobalInput.keyCodes[raw] else { return }
            let down = type == .keyDown
            if down && event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return }
            // ⌘Y 静音开关：只旁听，事件照样传给前台 app
            if down, event.flags.contains(.maskCommand) {
                switch raw {
                case 16: DispatchQueue.main.async { self.onCommandY?() }   // Y
                case 15: DispatchQueue.main.async { self.onCommandR?() }   // R
                default: break
                }
            }
            DispatchQueue.main.async { self.onKey?(code, down) }

        case .flagsChanged:
            let raw = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            guard let code = GlobalInput.keyCodes[raw] else { return }
            let flags = event.flags
            let pressed: Bool
            switch raw {
            case 56, 60: pressed = flags.contains(.maskShift)
            case 58, 61: pressed = flags.contains(.maskAlternate)
            case 59, 62: pressed = flags.contains(.maskControl)
            case 55, 54: pressed = flags.contains(.maskCommand)
            default: return
            }
            DispatchQueue.main.async { self.onKey?(code, pressed) }

        case .leftMouseDown: emitMouse("MouseLeft", true)
        case .leftMouseUp: emitMouse("MouseLeft", false)
        case .rightMouseDown: emitMouse("MouseRight", true)
        case .rightMouseUp: emitMouse("MouseRight", false)
        case .otherMouseDown: emitMouse("MouseMiddle", true)
        case .otherMouseUp: emitMouse("MouseMiddle", false)

        case .scrollWheel:
            // 鼠标滚轮看整数行滚动量，触控板看点数（两者单位不同，取绝对值大的那个）
            let lines = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
            let points = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
            let dy = lines != 0 ? lines : points
            if dy == 0 { return }
            let up = dy > 0
            DispatchQueue.main.async { self.onWheel?(up ? "WheelUp" : "WheelDown") }

        default:
            break
        }
    }

    private func emitMouse(_ code: String, _ down: Bool) {
        DispatchQueue.main.async { self.onMouse?(code, down) }
    }

    // MARK: - 被系统停用时的日志（限频，避免刷屏）

    private var lastDisabledLog = Date.distantPast
    private var unauthorizedLogged = false

    private func noteDisabled(reason: String) {
        let now = Date()
        guard now.timeIntervalSince(lastDisabledLog) > 30 else { return }
        lastDisabledLog = now
        Log.write("[input] 监听器被系统停用（\(reason)），已自动重新启用")
    }

    private func noteUnauthorized() {
        guard !unauthorizedLogged else { return }
        unauthorizedLogged = true
        Log.write("[input] 监听器被系统停用：「输入监控」尚未授权，授权后会自动恢复，不需要重启 app")
    }
}
