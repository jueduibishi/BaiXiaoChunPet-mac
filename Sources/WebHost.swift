import AppKit
import WebKit

// MARK: - pet:// 本地资源加载

/// 自定义 scheme，把 Resources 目录当站点根：pet://local/web/index.html
/// 这样 ES module / fetch / <audio> 都能正常工作，也不需要开本地 HTTP 端口。
final class PetSchemeHandler: NSObject, WKURLSchemeHandler {
    private let root: URL

    init(root: URL) {
        self.root = root.standardizedFileURL
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else {
            fail(task, "bad url")
            return
        }

        var path = url.path
        if path.isEmpty || path == "/" { path = "/web/index.html" }
        let decoded = path.removingPercentEncoding ?? path
        let fileURL = root.appendingPathComponent(String(decoded.dropFirst())).standardizedFileURL

        guard fileURL.path.hasPrefix(root.path),
              let full = try? Data(contentsOf: fileURL) else {
            fail(task, "not found: \(decoded)")
            return
        }

        let mime = PetSchemeHandler.mimeType(for: fileURL.pathExtension.lowercased())
        var status = 200
        var body = full
        var headers: [String: String] = [
            "Content-Type": mime,
            "Cache-Control": "no-cache",
            "Accept-Ranges": "bytes",
            "Access-Control-Allow-Origin": "*",
        ]

        // 音频拖动进度时会带 Range，简单实现一下
        if let rangeHeader = task.request.value(forHTTPHeaderField: "Range"),
           rangeHeader.lowercased().hasPrefix("bytes=") {
            let spec = rangeHeader.dropFirst("bytes=".count)
            let parts = spec.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
            if parts.count == 2 {
                let lower = Int(parts[0].trimmingCharacters(in: .whitespaces)) ?? 0
                let upperRaw = Int(parts[1].trimmingCharacters(in: .whitespaces))
                let upper = min(upperRaw ?? (full.count - 1), full.count - 1)
                if lower <= upper, lower < full.count {
                    body = full.subdata(in: lower..<(upper + 1))
                    status = 206
                    headers["Content-Range"] = "bytes \(lower)-\(upper)/\(full.count)"
                }
            }
        }

        headers["Content-Length"] = String(body.count)
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers) else {
            fail(task, "bad response")
            return
        }

        task.didReceive(response)
        task.didReceive(body)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    private func fail(_ task: WKURLSchemeTask, _ reason: String) {
        Log.write("[web] 资源加载失败 \(reason)")
        task.didFailWithError(NSError(domain: "pet", code: 404,
                                      userInfo: [NSLocalizedDescriptionKey: reason]))
    }

    private static func mimeType(for ext: String) -> String {
        switch ext {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "svg": return "image/svg+xml"
        case "mp3": return "audio/mpeg"
        case "wav": return "audio/wav"
        case "m4a", "aac": return "audio/mp4"
        case "ogg": return "audio/ogg"
        case "ico": return "image/x-icon"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        case "ttf": return "font/ttf"
        case "otf": return "font/otf"
        default: return "application/octet-stream"
        }
    }
}

// MARK: - 注入的桥

/// 让 web/src/bridge.js 在 WKWebView 里也能按 WebView2 的方式工作：
///   host.postMessage(obj)            → 原生
///   host.addEventListener("message") → 原生下发
enum PetBridgeShim {
    static let source = """
    (function () {
      if (window.petHost) { return; }
      window.__petListeners = [];
      window.petHost = {
        postMessage: function (message) {
          try { window.webkit.messageHandlers.pet.postMessage(message); } catch (e) {}
        },
        addEventListener: function (type, listener) {
          if (type === 'message' && typeof listener === 'function') {
            window.__petListeners.push(listener);
          }
        },
        removeEventListener: function (type, listener) {
          var i = window.__petListeners.indexOf(listener);
          if (i >= 0) { window.__petListeners.splice(i, 1); }
        }
      };
      window.__petEmit = function (message) {
        var listeners = window.__petListeners.slice();
        for (var i = 0; i < listeners.length; i++) {
          try { listeners[i]({ data: message }); } catch (e) {
            window.petHost.postMessage({ type: 'log', level: 'error', text: 'emit: ' + e });
          }
        }
      };
      // 把页面 console 转发到 log.txt，方便排查
      ['log', 'warn', 'error'].forEach(function (level) {
        var original = console[level];
        console[level] = function () {
          try {
            var parts = [];
            for (var i = 0; i < arguments.length; i++) {
              var a = arguments[i];
              parts.push(typeof a === 'object' ? JSON.stringify(a) : String(a));
            }
            window.petHost.postMessage({ type: 'log', level: level, text: parts.join(' ') });
          } catch (e) {}
          if (original) { original.apply(console, arguments); }
        };
      });

      // 心跳：包一层 requestAnimationFrame，每帧刷新时间戳。
      // 锁屏/睡眠后 WebKit 可能把渲染循环挂住且不再恢复，原生侧靠这个判断“画面是否还在动”。
      window.__rafBeat = Date.now();
      if (window.requestAnimationFrame) {
        var nativeRaf = window.requestAnimationFrame.bind(window);
        window.requestAnimationFrame = function (callback) {
          return nativeRaf(function (stamp) {
            window.__rafBeat = Date.now();
            return callback(stamp);
          });
        };
      }
    })();
    """
}

// MARK: - WebView

final class PetWebView: WKWebView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 右键菜单交给原生托盘菜单，不用 WebKit 的默认菜单
    override func menu(for event: NSEvent) -> NSMenu? { nil }
}

enum PetWebFactory {
    static func make(messageHandler: WKScriptMessageHandler, root: URL) -> PetWebView {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(PetSchemeHandler(root: root), forURLScheme: "pet")
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.suppressesIncrementalRendering = false
        configuration.preferences.setValue(true, forKey: "developerExtrasEnabled")

        let controller = WKUserContentController()
        controller.add(messageHandler, name: "pet")
        controller.addUserScript(WKUserScript(source: PetBridgeShim.source,
                                              injectionTime: .atDocumentStart,
                                              forMainFrameOnly: true))
        configuration.userContentController = controller

        let webView = PetWebView(frame: NSRect(x: 0, y: 0, width: 560, height: 440), configuration: configuration)
        webView.setValue(false, forKey: "drawsBackground")
        if #available(macOS 12.0, *) {
            webView.underPageBackgroundColor = .clear
        }
        webView.allowsBackForwardNavigationGestures = false
        webView.autoresizingMask = [.width, .height]
        webView.load(URLRequest(url: URL(string: "pet://local/web/index.html")!))
        return webView
    }

    /// 重新加载页面（锁屏/睡眠后渲染循环卡死时的自动恢复手段，等同托盘里的“重载皮肤”效果）
    static func reload(_ webView: WKWebView) {
        webView.load(URLRequest(url: URL(string: "pet://local/web/index.html")!))
    }
}
