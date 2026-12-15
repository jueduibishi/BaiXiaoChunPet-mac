import AppKit
import ApplicationServices
import IOKit.hid

/// 全局键鼠监听（替代 Windows 版的低级钩子）。
/// 只读、不拦截事件。macOS 上要监听别的 app 里的键盘敲击，需要两项权限：
///   1) 隐私与安全性 → 输入监控（Input Monitoring）：NSEvent 全局键盘事件必需；
///   2) 隐私与安全性 → 辅助功能（Accessibility）：全局鼠标点击等事件。
/// 没授权时键盘联动自动失效，鼠标位置靠轮询照常工作，桌宠本身不崩。
final class GlobalInput {
    var onKey: ((String, Bool) -> Void)?
    var onMouse: ((String, Bool) -> Void)?
    var onWheel: ((String) -> Void)?

    private var monitors: [Any] = []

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

    /// 辅助功能权限（全局鼠标事件）
    static func isTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    /// 弹出系统自带的辅助功能授权对话框（首次会把自己登记进列表）
    static func requestTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// 输入监控权限（全局键盘事件）。返回 true 表示已授权。
    /// 尚未申请过时向系统发起申请：系统会弹窗并把本 app 登记到「输入监控」列表里，
    /// 这正是之前列表里找不到这个 app、也就找不到开关的原因。
    static func hasInputMonitoring() -> Bool {
        return inputMonitoringRaw() == kIOHIDAccessTypeGranted.rawValue
    }

    /// 0=已允许 1=已拒绝 2=还没问过（TCC 原始状态码，排查用）
    static func inputMonitoringRaw() -> Int {
        return Int(IOHIDCheckAccess(kIOHIDRequestTypeListenEvent).rawValue)
    }

    /// 申请输入监控权限（已拒绝过时系统不会再弹窗，只能去设置里手动打开）
    @discardableResult
    static func requestInputMonitoring() -> Bool {
        let ok = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        let raw = inputMonitoringRaw()
        Log.write("申请输入监控权限：返回 \(ok)，状态码 \(raw)（0已允许 1已拒绝 2未询问）")
        return ok
    }

    /// 两项权限的组合状态 + 可读描述，用于日志和菜单
    static func permissionReport() -> (accessibility: Bool, inputMonitoring: Bool, text: String) {
        let ax = isTrusted()
        let im = hasInputMonitoring()
        var missing: [String] = []
        if !im { missing.append("输入监控") }
        if !ax { missing.append("辅助功能") }
        let text = missing.isEmpty ? "已开启" : "缺「" + missing.joined(separator: "、") + "」"
        return (ax, im, text)
    }

    /// 权限齐了才真正开始监听；返回是否成功装上监听器
    @discardableResult
    func startIfPermitted() -> Bool {
        stop()
        let report = GlobalInput.permissionReport()
        guard report.inputMonitoring else { return false }
        start()
        return true
    }

    func start() {
        stop()
        let mask: NSEvent.EventTypeMask = [
            .keyDown, .keyUp, .flagsChanged,
            .leftMouseDown, .rightMouseDown, .otherMouseDown,
            .leftMouseUp, .rightMouseUp, .otherMouseUp,
            .scrollWheel,
        ]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.handle(event)
        }) {
            monitors.append(monitor)
        }
    }

    func stop() {
        for monitor in monitors {
            NSEvent.removeMonitor(monitor)
        }
        monitors.removeAll()
    }

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .keyDown, .keyUp:
            guard let code = GlobalInput.keyCodes[event.keyCode] else { return }
            if event.type == .keyDown && event.isARepeat { return }
            onKey?(code, event.type == .keyDown)

        case .flagsChanged:
            guard let code = GlobalInput.keyCodes[event.keyCode] else { return }
            let flag: NSEvent.ModifierFlags?
            switch event.keyCode {
            case 56, 60: flag = .shift
            case 58, 61: flag = .option
            case 59, 62: flag = .control
            case 55, 54: flag = .command
            default: flag = nil
            }
            guard let flag else { return }
            onKey?(code, event.modifierFlags.contains(flag))

        case .leftMouseDown: onMouse?("MouseLeft", true)
        case .leftMouseUp: onMouse?("MouseLeft", false)
        case .rightMouseDown: onMouse?("MouseRight", true)
        case .rightMouseUp: onMouse?("MouseRight", false)
        case .otherMouseDown: onMouse?("MouseMiddle", true)
        case .otherMouseUp: onMouse?("MouseMiddle", false)

        case .scrollWheel:
            let dy = event.scrollingDeltaY
            if abs(dy) < 0.5 { return }
            onWheel?(dy > 0 ? "WheelUp" : "WheelDown")

        default:
            break
        }
    }
}
