import AppKit
import WebKit

/// 验证用：无窗口交互地把角色渲染出来存成 PNG（macOS 上可以直接截 WKWebView，不需要录屏权限）
final class SnapshotRunner: NSObject, NSApplicationDelegate, WKScriptMessageHandler {
    private let outputPath: String
    private let expression: String?
    private let bubble: String?
    private var window: NSWindow!
    private var webView: PetWebView!
    private var finished = false
    private var catalog: [SkinInfo] = []
    private var skinId = "baixiaochun"

    init(outputPath: String, expression: String?, bubble: String?) {
        self.outputPath = outputPath
        self.expression = expression
        self.bubble = bubble
    }

    static func run(outputPath: String, expression: String?, bubble: String?) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let runner = SnapshotRunner(outputPath: outputPath, expression: expression, bubble: bubble)
        app.delegate = runner
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 按当前设置里的缩放和皮肤出图，预览和实际窗口一致
        let settings = SettingsStore.shared
        catalog = SkinCatalog.loadAll(root: AppPaths.resources)
        let skin = catalog.first { $0.id == settings.value.skinId } ?? catalog[0]
        skinId = skin.id
        let scale = max(0.3, min(2.0, settings.value.scale))
        let size = CGSize(width: (skin.canvas.width * scale).rounded(),
                          height: (skin.canvas.height * scale).rounded())

        let frame = NSRect(x: 160, y: 240, width: size.width, height: size.height)
        window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.ignoresMouseEvents = true

        webView = PetWebFactory.make(messageHandler: self, root: AppPaths.resources)
        webView.frame = NSRect(origin: .zero, size: frame.size)
        window.contentView = webView
        window.orderFrontRegardless()

        // ready 消息没来也要给个兜底
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.0) { [weak self] in
            self?.capture()
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        if type == "ready" {
            let initMsg: [String: Any] = [
                "type": "init",
                "skins": catalog.map { ["id": $0.id, "name": $0.name] },
                "skinId": skinId,
                "outfitId": "",
                "scale": SettingsStore.shared.value.scale,
                "inputLink": false,
                "voiceLoop": false,
                "fishing": false,
            ]
            webView.evaluateJavaScript("window.__petEmit && window.__petEmit(\(jsonString(initMsg)));", completionHandler: nil)
            if CommandLine.arguments.contains("--metrics") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                    self?.reportMetrics()
                }
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                self?.capture()
            }
        } else if type == "log" {
            Log.write("[snapshot:\(body["level"] ?? "log")] \(body["text"] ?? "")")
        }
    }


    private func reportMetrics() {
        let js = """
        (function () {
          var b = document.getElementById('bubble');
          var cs = getComputedStyle(b);
          return JSON.stringify({
            innerWidth: window.innerWidth,
            innerHeight: window.innerHeight,
            dpr: window.devicePixelRatio,
            mq230: window.matchMedia('(max-width: 230px)').matches,
            mq420: window.matchMedia('(max-width: 420px)').matches,
            fontSize: cs.fontSize,
            maxWidth: cs.maxWidth,
            bubbleWidth: b.getBoundingClientRect().width,
            bubbleHeight: b.getBoundingClientRect().height,
            stageWidth: document.getElementById('stage').getBoundingClientRect().width
          });
        })();
        """
        webView.evaluateJavaScript(js) { result, error in
            if let error {
                Log.write("[metrics] 失败：\(error.localizedDescription)")
            } else {
                Log.write("[metrics] \(result ?? "nil")")
            }
            self.probeAudio()
        }
    }


    private func probeAudio() {
        let body = """
        const files = ['01.mp3','02.mp3','03.mp3','04.mp3','05.mp3','06.mp3'];
        const out = {};
        for (const name of files) {
          try {
            const res = await fetch('/skins/baixiaochun/voice/' + name);
            out[name] = res.ok ? (await res.arrayBuffer()).byteLength : ('HTTP ' + res.status);
          } catch (e) {
            out[name] = 'ERR ' + e;
          }
        }
        return JSON.stringify(out);
        """
        webView.callAsyncJavaScript(body, arguments: [:], in: nil, in: .page) { result in
            switch result {
            case .success(let value):
                Log.write("[audio] \(value ?? "nil")")
            case .failure(let error):
                Log.write("[audio] 探测失败：\(error.localizedDescription)")
            }
            NSApp.terminate(nil)
        }
    }

    private func capture() {
        guard !finished, let webView else { return }
        finished = true

        if let expression, !expression.isEmpty {
            webView.evaluateJavaScript("window.__pet && window.__pet.setExpression('\(expression)', 0);",
                                       completionHandler: nil)
        }
        if let bubble, !bubble.isEmpty {
            let escaped = bubble.replacingOccurrences(of: "'", with: "\\'")
            webView.evaluateJavaScript("""
            (function () {
              var b = document.getElementById('bubble');
              if (!b) { return; }
              b.textContent = '\(escaped)';
              b.hidden = false;
              void b.offsetWidth;
              b.classList.add('show');
            })();
            """, completionHandler: nil)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            self.webView.takeSnapshot(with: nil) { image, error in
                if let error {
                    Log.write("[snapshot] 截图失败：\(error.localizedDescription)")
                    NSApp.terminate(nil)
                    return
                }
                guard let image else {
                    Log.write("[snapshot] 截图为空")
                    NSApp.terminate(nil)
                    return
                }
                self.write(image, to: self.outputPath)
                let preview = self.outputPath.replacingOccurrences(of: ".png", with: "_bg.png")
                if let composited = SnapshotRunner.compositeOverLightBackground(image) {
                    self.write(composited, to: preview)
                }
                Log.write("[snapshot] 已保存 \(self.outputPath)")
                NSApp.terminate(nil)
            }
        }
    }

    private func write(_ image: NSImage, to path: String) {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }

    private static func compositeOverLightBackground(_ image: NSImage) -> NSImage? {
        let size = image.size
        let result = NSImage(size: size)
        result.lockFocus()
        NSColor(calibratedRed: 0.93, green: 0.94, blue: 0.96, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        image.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .sourceOver, fraction: 1)
        result.unlockFocus()
        return result
    }
}
