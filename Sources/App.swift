import AppKit
import WebKit

/// 透明、无边框、不进 Dock 的桌宠窗口
final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class AppDelegate: NSObject, NSApplicationDelegate, WKScriptMessageHandler, NSMenuDelegate {
    private let settings = SettingsStore.shared
    private var catalog: [SkinInfo] = []

    private var panel: PetPanel!
    private var webView: PetWebView!
    private var statusItem: NSStatusItem!
    private let globalInput = GlobalInput()

    private var tickTimer: Timer?
    private var dragTimer: Timer?
    private var permissionTimer: Timer?
    private var rafWatchdog: Timer?
    private var stallCount = 0
    private var probeInFlightAt: Date?
    private var napToken: NSObjectProtocol?
    private var lifecycleObservers: [NSObjectProtocol] = []
    private var globalInputIsActive = false
    private var permissionAlertShown = false

    private var dragStartMouse: NSPoint?
    private var dragStartOrigin: NSPoint?
    private var isDragging = false
    private var cursorWasInside = false

    private var pageReady = false
    private var lastMenuAt = Date.distantPast
    private var startupAt = Date()

    // MARK: - 生命周期

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 只允许一个实例，重复双击不会再冒出一只
        if let bundleID = Bundle.main.bundleIdentifier {
            let siblings = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if !siblings.isEmpty {
                Log.write("已有实例在运行，本次启动退出")
                NSApp.terminate(nil)
                return
            }
        }

        catalog = SkinCatalog.loadAll(root: AppPaths.resources)
        Log.write("启动 白小纯桌宠（macOS），皮肤：\(catalog.map(\.id).joined(separator: ","))")

        buildStatusItem()
        buildPanel()
        wireGlobalInput()
        startTick()
        preventAppNap()
        installLifecycleObservers()
        startRafWatchdog()

        if settings.value.inputLink {
            let report = GlobalInput.permissionReport()
            Log.write("键鼠联动权限：辅助功能=\(report.accessibility ? "有" : "无")，输入监控=\(report.inputMonitoring ? "有" : "无")")
            if !report.inputMonitoring || !report.accessibility {
                if !report.inputMonitoring { GlobalInput.requestInputMonitoring() }
                if !report.accessibility { GlobalInput.requestTrust() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                    self?.showPermissionHelp(justRequested: true)
                }
            }
        }
        startPermissionWatch()
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        tickTimer?.invalidate()
        dragTimer?.invalidate()
        settings.save()
    }

    @objc private func screenChanged() {
        clampIntoVisibleScreen()
    }

    // MARK: - 窗口

    private var currentSkin: SkinInfo {
        catalog.first { $0.id == settings.value.skinId } ?? catalog[0]
    }

    private var windowSize: CGSize {
        let scale = max(0.3, min(2.0, settings.value.scale))
        let canvas = currentSkin.canvas
        return CGSize(width: (canvas.width * scale).rounded(), height: (canvas.height * scale).rounded())
    }

    private func buildPanel() {
        let size = windowSize
        let panel = PetPanel(contentRect: NSRect(origin: .zero, size: size),
                             styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered,
                             defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = settings.value.topMost ? .floating : .normal
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .none
        panel.ignoresMouseEvents = settings.value.clickThrough

        let container = NSView(frame: NSRect(origin: .zero, size: size))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.clear.cgColor

        webView = PetWebFactory.make(messageHandler: self, root: AppPaths.resources)
        webView.frame = container.bounds
        container.addSubview(webView)
        panel.contentView = container

        panel.setFrameOrigin(initialOrigin(for: size))
        panel.orderFrontRegardless()
        self.panel = panel

        // 首帧铺好后按设置同步一次鼠标策略
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self else { return }
            if self.settings.value.clickThrough {
                self.panel.ignoresMouseEvents = true
            }
        }
    }

    private func initialOrigin(for size: CGSize) -> NSPoint {
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? 0
        if let left = settings.value.left, let top = settings.value.top {
            let origin = NSPoint(x: left, y: primaryTop - top - size.height)
            let rect = NSRect(origin: origin, size: size)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(rect) }) {
                return origin
            }
        }
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(x: visible.maxX - size.width - 40, y: visible.minY + 12)
    }

    private func clampIntoVisibleScreen() {
        guard let panel else { return }
        let frame = panel.frame
        let visible = NSScreen.screens.first(where: { $0.visibleFrame.intersects(frame) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
        guard let visible else { return }
        var origin = frame.origin
        origin.x = min(max(origin.x, visible.minX - frame.width * 0.3), visible.maxX - frame.width * 0.7)
        origin.y = min(max(origin.y, visible.minY - frame.height * 0.3), visible.maxY - frame.height * 0.5)
        if origin != frame.origin {
            panel.setFrameOrigin(origin)
        }
    }

    private func resizeWindow() {
        guard let panel else { return }
        var frame = panel.frame
        frame.size = windowSize
        panel.setFrame(frame, display: true)
        savePosition()
    }

    private func savePosition() {
        guard let panel else { return }
        let frame = panel.frame
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? frame.maxY
        settings.update {
            $0.left = Double(frame.minX)
            $0.top = Double(primaryTop - frame.maxY)
        }
    }

    // MARK: - 与页面通信

    private func send(_ message: [String: Any]) {
        guard let webView else { return }
        let js = "window.__petEmit && window.__petEmit(\(jsonString(message)));"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    private func sendInit() {
        send([
            "type": "init",
            "skins": catalog.map { ["id": $0.id, "name": $0.name] },
            "skinId": settings.value.skinId,
            "outfitId": settings.value.outfitId,
            "scale": settings.value.scale,
            "inputLink": settings.value.inputLink,
            "voiceLoop": settings.value.loopVoice,
            "fishing": settings.value.fishing,
        ])
        send(["type": "mute", "on": settings.value.muted])
        send(["type": "passthrough", "on": settings.value.clickThrough])
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "ready":
            pageReady = true
            Log.write("[web] ready")
            sendInit()
            verifyRafBeatOnce()
            if CommandLine.arguments.contains("--selftest") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
                    self?.runSelfTest()
                }
            }
        case "dragStart":
            beginDrag()
        case "dragMove":
            break // 拖拽由宿主按全局光标位置驱动，消息只作心跳
        case "dragEnd":
            endDrag()
        case "menu":
            showMenuNearCursor()
        case "outfit":
            let skinId = body["skin"] as? String ?? settings.value.skinId
            let outfitId = body["outfit"] as? String ?? ""
            settings.update {
                $0.skinId = skinId
                $0.outfitId = outfitId
            }
        case "log":
            let level = body["level"] as? String ?? "log"
            Log.write("[web:\(level)] \(body["text"] as? String ?? "")")
        default:
            break
        }
    }

    // MARK: - 拖拽（用全局光标驱动，窗口跟手不掉队）
    private func beginDrag() {
        guard !isDragging, let panel else { return }
        isDragging = true
        dragStartMouse = NSEvent.mouseLocation
        dragStartOrigin = panel.frame.origin
        panel.ignoresMouseEvents = false
        Log.write("[ui] 开始拖动")

        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            self?.stepDrag()
        }
        RunLoop.main.add(timer, forMode: .common)
        dragTimer = timer
    }

    private func stepDrag() {
        guard isDragging, let panel,
              let start = dragStartMouse, let origin = dragStartOrigin else { return }
        let now = NSEvent.mouseLocation
        panel.setFrameOrigin(NSPoint(x: origin.x + (now.x - start.x),
                                     y: origin.y + (now.y - start.y)))
    }

    private func endDrag() {
        guard isDragging else { return }
        isDragging = false
        dragTimer?.invalidate()
        dragTimer = nil
        savePosition()
        Log.write("[ui] 拖动结束，位置已保存")
    }

    // MARK: - 锁屏/睡眠后的自愈

    /// 别让 App Nap 把定时器和渲染降频，否则挂机一会儿动画就慢下来
    private func preventAppNap() {
        napToken = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .automaticTerminationDisabled, .suddenTerminationDisabled],
            reason: "桌宠需要持续渲染动画并轮询光标"
        )
    }

    private func installLifecycleObservers() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.didWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            let token = workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                self?.handleWorkspaceEvent(note.name)
            }
            lifecycleObservers.append(token)
        }

        // 锁屏/解锁不是 workspace 通知，走系统广播
        let distributed = DistributedNotificationCenter.default()
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked", "com.apple.screensaver.didstop"] {
            let token = distributed.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                if name == "com.apple.screenIsLocked" { self?.screenLocked() } else { self?.recoverRendering(reason: "解锁") }
            }
            lifecycleObservers.append(token)
        }
    }

    private func handleWorkspaceEvent(_ name: Notification.Name) {
        switch name {
        case NSWorkspace.screensDidSleepNotification:
            screenLocked()
        case NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification,
             NSWorkspace.sessionDidBecomeActiveNotification:
            recoverRendering(reason: "系统唤醒")
        case NSWorkspace.sessionDidResignActiveNotification:
            send(["type": "visible", "on": false])
        default:
            break
        }
    }

    private func screenLocked() {
        Log.write("[lifecycle] 锁屏，暂停语音循环")
        send(["type": "visible", "on": false])
    }

    /// 回到前台/解锁后：先把窗口和穿透策略复位，再看画面有没有在动，没动就重载页面
    private func recoverRendering(reason: String) {
        guard let panel else { return }
        Log.write("[lifecycle] \(reason)，复位窗口与渲染")
        panel.orderFrontRegardless()
        panel.ignoresMouseEvents = settings.value.clickThrough
        cursorWasInside = false
        stallCount = 0
        probeInFlightAt = nil
        pageReady = true
        send(["type": "visible", "on": true])
        if tickTimer == nil { startTick() }
        probeRafBeat(force: true)
    }

    /// 每秒查一次「页面最后一帧是什么时候画的」，连续两次超时就直接重载页面
    private func startRafWatchdog() {
        rafWatchdog?.invalidate()
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self, self.pageReady, self.panel?.isVisible == true else { return }
            self.probeRafBeat(force: false)
        }
        RunLoop.main.add(timer, forMode: .common)
        rafWatchdog = timer
    }

    private func probeRafBeat(force: Bool) {
        guard let webView else { return }

        // 上次探测迟迟没回调，说明 WebContent 进程本身卡住了
        if let started = probeInFlightAt {
            if Date().timeIntervalSince(started) > 3 {
                probeInFlightAt = nil
                Log.write("[lifecycle] 画面探测无响应，自动重载")
                reloadPage()
            }
            return
        }

        probeInFlightAt = Date()
        webView.evaluateJavaScript("(function(){ return window.__rafBeat || 0; })()") { [weak self] result, _ in
            guard let self else { return }
            self.probeInFlightAt = nil
            let beat = (result as? NSNumber)?.doubleValue ?? 0
            guard beat > 0 else { return }
            let age = Date().timeIntervalSince1970 * 1000 - beat
            if age > 4000 {
                self.stallCount += 1
                if self.stallCount >= 2 || force {
                    Log.write("[lifecycle] 画面已停摆 \(Int(age))ms，自动重载")
                    self.reloadPage()
                }
            } else {
                self.stallCount = 0
            }
        }
    }

    private func reloadPage() {
        guard let webView else { return }
        pageReady = false
        stallCount = 0
        probeInFlightAt = nil
        PetWebFactory.reload(webView)
    }

    /// 启动后核对一次心跳，顺便把「渲染是否在动」写进日志，方便排查
    private func verifyRafBeatOnce() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self, let webView else { return }
            webView.evaluateJavaScript("(function(){ return window.__rafBeat || 0; })()") { result, error in
                if let error {
                    Log.write("[lifecycle] 心跳探测失败：\(error.localizedDescription)")
                    return
                }
                let beat = (result as? NSNumber)?.doubleValue ?? 0
                guard beat > 0 else {
                    Log.write("[lifecycle] 心跳未建立（页面可能未开始绘制）")
                    return
                }
                let age = Date().timeIntervalSince1970 * 1000 - beat
                Log.write("[lifecycle] 渲染心跳正常，最近一帧 \(Int(age))ms 前")
            }
        }
    }

    // MARK: - 光标轮询：悬停语音 + 智能穿透

    private func startTick() {
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }

    private func tick() {
        guard let panel, panel.isVisible, pageReady, webView != nil else { return }

        let mouse = NSEvent.mouseLocation
        let frame = panel.frame
        let nx = Double((mouse.x - frame.minX) / max(1, frame.width))
        let ny = Double((frame.maxY - mouse.y) / max(1, frame.height))
        let inside = nx >= 0 && nx <= 1 && ny >= 0 && ny <= 1

        if inside {
            send(["type": "cursor", "on": true, "nx": nx, "ny": ny])
        } else if cursorWasInside {
            send(["type": "cursor", "on": false, "nx": 0.5, "ny": 0.5])
        }
        cursorWasInside = inside

        guard inside, !isDragging, !settings.value.clickThrough else {
            if !inside { applyPassthrough(hit: false) }
            return
        }

        // 在窗口范围内时用页面自身的像素命中判断，透明区域让鼠标穿过去
        let js = """
        (function () {
          try {
            var r = window.__pet;
            if (!r) { return false; }
            return !!r.hitTest(\(nx) * window.innerWidth, \(ny) * window.innerHeight);
          } catch (e) { return false; }
        })();
        """
        webView.evaluateJavaScript(js) { [weak self] result, _ in
            guard let self, !self.isDragging else { return }
            let hit = (result as? Bool) ?? ((result as? NSNumber)?.boolValue ?? false)
            self.applyPassthrough(hit: hit)
        }
    }

    private func applyPassthrough(hit: Bool) {
        guard let panel, !isDragging else { return }
        if settings.value.clickThrough {
            panel.ignoresMouseEvents = true
        } else if settings.value.smartPassthrough {
            panel.ignoresMouseEvents = !hit
        } else {
            panel.ignoresMouseEvents = false
        }
    }

    // MARK: - 全局键鼠

    private func wireGlobalInput() {
        globalInput.onKey = { [weak self] code, down in
            guard let self, self.settings.value.inputLink else { return }
            if down, code == "KeyM" {
                self.toggleMute()
                return
            }
            if down, code == "KeyR" {
                self.reloadSkin()
                return
            }
            self.send(["type": "input", "evt": down ? "keydown" : "keyup", "code": code])
        }
        globalInput.onMouse = { [weak self] code, down in
            guard let self, self.settings.value.inputLink else { return }
            self.send(["type": "input", "evt": down ? "mousedown" : "mouseup", "code": code])
        }
        globalInput.onWheel = { [weak self] code in
            guard let self, self.settings.value.inputLink else { return }
            self.send(["type": "input", "evt": "wheel", "code": code])
        }
        globalInput.start()
        globalInputIsActive = GlobalInput.permissionReport().inputMonitoring

        // 本地监听：确认点击确实落到桌宠窗口上（排查用）
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { event in
            Log.write("[ui] 窗口收到点击 \(Int(event.locationInWindow.x)),\(Int(event.locationInWindow.y))")
            return event
        }
    }

    // MARK: - 托盘菜单

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = trayImage()
            button.image?.isTemplate = false
            button.toolTip = "白小纯桌宠"
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    private func trayImage() -> NSImage? {
        let url = AppPaths.resources.appendingPathComponent("icon-1024.png")
        guard let image = NSImage(contentsOf: url) else { return nil }
        let copy = image.copy() as! NSImage
        copy.size = NSSize(width: 18, height: 18)
        return copy
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        populate(menu)
    }

    private func showMenuNearCursor() {
        guard Date().timeIntervalSince(lastMenuAt) > 0.25 else { return }
        lastMenuAt = Date()
        let menu = NSMenu()
        populate(menu)
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    private func populate(_ menu: NSMenu) {
        addItem(menu, panel.isVisible ? "隐藏桌宠" : "显示桌宠", #selector(toggleVisible))
        menu.addItem(.separator())

        addItem(menu, "窗口置顶", #selector(toggleTopMost), state: settings.value.topMost)
        addItem(menu, "点击穿透", #selector(toggleClickThrough), state: settings.value.clickThrough)
        addItem(menu, "智能穿透（透明处不挡点击）", #selector(toggleSmart), state: settings.value.smartPassthrough)
        addItem(menu, "键鼠联动", #selector(toggleInputLink), state: settings.value.inputLink)
        addItem(menu, "悬停语音", #selector(toggleVoiceLoop), state: settings.value.loopVoice)
        addItem(menu, "摸鱼模式", #selector(toggleFishing), state: settings.value.fishing)
        menu.addItem(.separator())

        // 换装
        let outfits = currentSkin.outfits
        if !outfits.isEmpty {
            let activeOutfit = settings.value.outfitId.isEmpty
                ? (outfits.first?.id ?? "")
                : settings.value.outfitId
            let outfitMenu = NSMenu()
            for outfit in outfits {
                _ = addItem(outfitMenu, outfit.name, #selector(chooseOutfit),
                            state: outfit.id == activeOutfit, represented: outfit.id)
            }
            let parent = NSMenuItem(title: "换装", action: nil, keyEquivalent: "")
            parent.submenu = outfitMenu
            menu.addItem(parent)
        }

        // 皮肤
        if catalog.count > 1 {
            let skinMenu = NSMenu()
            for skin in catalog {
                _ = addItem(skinMenu, skin.name, #selector(chooseSkin),
                            state: skin.id == settings.value.skinId, represented: skin.id)
            }
            let parent = NSMenuItem(title: "皮肤", action: nil, keyEquivalent: "")
            parent.submenu = skinMenu
            menu.addItem(parent)
        }

        // 表情包
        let stickers = currentSkin.stickers
        if !stickers.isEmpty {
            let stickerMenu = NSMenu()
            _ = addItem(stickerMenu, "随机一张", #selector(chooseSticker), represented: "")
            for sticker in stickers {
                _ = addItem(stickerMenu, sticker.label, #selector(chooseSticker), represented: sticker.id)
            }
            let parent = NSMenuItem(title: "表情包", action: nil, keyEquivalent: "")
            parent.submenu = stickerMenu
            menu.addItem(parent)
        }

        // 缩放
        let scaleMenu = NSMenu()
        for value in [0.3, 0.5, 0.8, 0.9, 1.0, 1.1, 1.2, 1.5] {
            let title = "\(Int(value * 100))%"
            _ = addItem(scaleMenu, title, #selector(chooseScale),
                        state: abs(settings.value.scale - value) < 0.01, represented: NSNumber(value: value))
        }
        let scaleParent = NSMenuItem(title: "缩放", action: nil, keyEquivalent: "")
        scaleParent.submenu = scaleMenu
        menu.addItem(scaleParent)

        menu.addItem(.separator())
        addItem(menu, "静音", #selector(toggleMute), key: "m", state: settings.value.muted)
        addItem(menu, "重载皮肤", #selector(reloadSkin), key: "r")

        let perm = GlobalInput.permissionReport()
        menu.addItem(.separator())
        addItem(menu, "键鼠联动权限：\(perm.text)…", #selector(openPermissionHelp))

        menu.addItem(.separator())
        addItem(menu, "打开设置文件夹", #selector(openDataFolder))
        addItem(menu, "登录时启动", #selector(toggleLaunchAtLogin), state: launchOnLogin)
        addItem(menu, "退出", #selector(quit), key: "q")
    }

    @discardableResult
    private func addItem(_ menu: NSMenu, _ title: String, _ action: Selector,
                         key: String = "", state: Bool? = nil, represented: Any? = nil,
                         enabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.isEnabled = enabled
        if let state { item.state = state ? .on : .off }
        item.representedObject = represented
        menu.addItem(item)
        return item
    }

    // MARK: - 菜单动作

    @objc private func toggleVisible() {
        guard let panel else { return }
        if panel.isVisible {
            endDrag()
            panel.orderOut(nil)
            send(["type": "visible", "on": false])
        } else {
            panel.orderFrontRegardless()
            panel.ignoresMouseEvents = false
            send(["type": "visible", "on": true])
        }
    }

    @objc private func toggleTopMost() {
        let on = !settings.value.topMost
        settings.update { $0.topMost = on }
        panel.level = on ? .floating : .normal
    }

    @objc private func toggleClickThrough() {
        let on = !settings.value.clickThrough
        settings.update { $0.clickThrough = on }
        if on {
            panel.ignoresMouseEvents = true
        } else {
            panel.ignoresMouseEvents = false
        }
        send(["type": "passthrough", "on": on])
    }

    @objc private func toggleSmart() {
        let on = !settings.value.smartPassthrough
        settings.update { $0.smartPassthrough = on }
        if on {
            panel.ignoresMouseEvents = false
        }
    }

    @objc private func toggleInputLink() {
        let on = !settings.value.inputLink
        settings.update { $0.inputLink = on }
        send(["type": "inputLink", "on": on])
        if on && !GlobalInput.isTrusted() {
            GlobalInput.requestTrust()
        }
    }

    @objc private func toggleVoiceLoop() {
        let on = !settings.value.loopVoice
        settings.update { $0.loopVoice = on }
        send(["type": "voiceLoop", "on": on])
    }

    @objc private func toggleFishing() {
        let on = !settings.value.fishing
        settings.update { $0.fishing = on }
        send(["type": "fishing", "on": on])
    }

    @objc private func toggleMute() {
        let on = !settings.value.muted
        settings.update { $0.muted = on }
        send(["type": "mute", "on": on])
        Log.write("静音：\(on ? "开" : "关")")
    }

    @objc private func reloadSkin() {
        send(["type": "reload"])
    }

    @objc private func chooseOutfit(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        settings.update { $0.outfitId = id }
        send(["type": "outfit", "skin": settings.value.skinId, "outfit": id])
    }

    @objc private func chooseSkin(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        let outfit = catalog.first { $0.id == id }?.outfits.first?.id ?? ""
        settings.update {
            $0.skinId = id
            $0.outfitId = outfit
        }
        send(["type": "outfit", "skin": id, "outfit": outfit])
        resizeWindow()
    }

    @objc private func chooseSticker(_ sender: NSMenuItem) {
        let id = sender.representedObject as? String ?? ""
        send(["type": "sticker", "id": id, "duration": 3200])
    }

    @objc private func chooseScale(_ sender: NSMenuItem) {
        guard let number = sender.representedObject as? NSNumber else { return }
        settings.update { $0.scale = number.doubleValue }
        resizeWindow()
        send(["type": "scale", "value": number.doubleValue])
    }

    // MARK: - 键鼠权限（输入监控 / 辅助功能）

    /// 每 2 秒查一次权限：用户去系统设置里打开开关后，这里会自动接手，不用重启 app
    private func startPermissionWatch() {
        permissionTimer?.invalidate()
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard self.settings.value.inputLink else { return }
            let report = GlobalInput.permissionReport()
            if report.inputMonitoring, !self.globalInputIsActive {
                self.globalInput.start()
                self.globalInputIsActive = true
                Log.write("已获得「输入监控」权限，键盘联动已启用（辅助功能=\(report.accessibility ? "有" : "无")）")
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
    }

    @objc private func openPermissionHelp(_ sender: Any?) {
        showPermissionHelp(justRequested: false)
    }

    private func showPermissionHelp(justRequested: Bool) {
        let report = GlobalInput.permissionReport()
        if report.inputMonitoring && report.accessibility {
            let ok = NSAlert()
            ok.messageText = "键鼠联动权限正常"
            ok.informativeText = "键盘敲击、鼠标点击已经能被桌宠收到了，不用再设置。"
            ok.addButton(withTitle: "好")
            NSApp.activate(ignoringOtherApps: true)
            _ = ok.runModal()
            return
        }
        if permissionAlertShown && !justRequested { return }

        let alert = NSAlert()
        alert.messageText = "桌宠需要「输入监控」和「辅助功能」权限"
        alert.informativeText = """
        这样你敲键盘、点鼠标时它才会跟着动（不授权它也能正常显示，只是不会对键盘有反应）。

        路径：系统设置 → 隐私与安全性 →
        ①「输入监控」里勾上「\(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "白小纯桌宠")」（键盘必需）
        ②「辅助功能」里勾上同一个 app（全局鼠标点击）

        当前状态：\(report.text)
        勾完这里会自动生效，不用重启。
        """
        alert.addButton(withTitle: "打开「输入监控」设置")
        alert.addButton(withTitle: "打开「辅助功能」设置")
        alert.addButton(withTitle: "稍后")
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        permissionAlertShown = true
        if response == .alertFirstButtonReturn {
            openPrivacyPane("Privacy_ListenEvent")
        } else if response == .alertSecondButtonReturn {
            openPrivacyPane("Privacy_Accessibility")
        }
    }

    private func openPrivacyPane(_ anchor: String) {
        let candidates = [
            "x-apple.systempreferences:com.apple.preference.security?\(anchor)",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(anchor)",
        ]
        for text in candidates {
            if let url = URL(string: text), NSWorkspace.shared.open(url) {
                Log.write("已打开隐私设置：\(anchor)")
                return
            }
        }
        Log.write("打开隐私设置失败：\(anchor)")
    }

    // MARK: - 自检（--selftest：用页面合成事件跑一遍 点击/拖拽 链路）

    private func runSelfTest() {
        let script = """
        (function () {
          var canvas = document.getElementById('pet');
          var r = canvas.getBoundingClientRect();
          var x = r.width * 0.5, y = r.height * 0.22;
          function fire(type, cx, cy) {
            canvas.dispatchEvent(new PointerEvent(type, {
              bubbles: true, cancelable: true, composed: true,
              clientX: cx, clientY: cy, screenX: 240 + cx, screenY: 320 + cy,
              pointerId: 1, pointerType: 'mouse', isPrimary: true, button: 0, buttons: 1
            }));
          }
          fire('pointerdown', x, y);
          fire('pointermove', x + 30, y + 10);
          setTimeout(function () { fire('pointerup', x + 30, y + 10); }, 200);
          return true;
        })();
        """
        webView.evaluateJavaScript(script) { _, error in
            if let error { Log.write("[selftest] JS 失败：\(error.localizedDescription)") }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            Log.write("[selftest] 结束")
            NSApp.terminate(nil)
        }
    }

    @objc private func openDataFolder() {
        NSWorkspace.shared.open(AppPaths.dataDirectory)
    }

    // MARK: - 登录时启动

    private var loginPlistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.fancheyu.baixiaochunpet.plist")
    }

    private var launchOnLogin: Bool {
        FileManager.default.fileExists(atPath: loginPlistURL.path)
    }

    @objc private func toggleLaunchAtLogin() {
        if launchOnLogin {
            try? FileManager.default.removeItem(at: loginPlistURL)
            Log.write("已取消登录时启动")
            return
        }
        let payload: [String: Any] = [
            "Label": "com.fancheyu.baixiaochunpet",
            "ProgramArguments": ["/usr/bin/open", "-a", Bundle.main.bundlePath],
            "RunAtLoad": true,
            "KeepAlive": false,
        ]
        try? FileManager.default.createDirectory(at: loginPlistURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        if let data = try? PropertyListSerialization.data(fromPropertyList: payload, format: .xml, options: 0) {
            try? data.write(to: loginPlistURL)
            Log.write("已设置登录时启动：\(Bundle.main.bundlePath)")
        }
    }

    @objc private func quit() {
        settings.save()
        NSApp.terminate(nil)
    }
}
