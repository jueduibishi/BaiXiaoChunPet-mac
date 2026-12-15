import AppKit

// MARK: - 路径

enum AppPaths {
    static let dataDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("BaiXiaoChun-Pet1.0", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static var settingsFile: URL { dataDirectory.appendingPathComponent("settings.json") }
    static var logFile: URL { dataDirectory.appendingPathComponent("log.txt") }

    /// 资源根目录：app 包里的 Resources，开发时回落到工程目录的 Resources
    static var resources: URL {
        if let r = Bundle.main.resourceURL,
           FileManager.default.fileExists(atPath: r.appendingPathComponent("web/index.html").path) {
            return r
        }
        let here = URL(fileURLWithPath: #filePath)
        return here.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    }
}

// MARK: - 日志

enum Log {
    private static let queue = DispatchQueue(label: "pet.log")
    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss.SSS"
        return f
    }()

    static func write(_ text: String) {
        let line = "[\(stamp.string(from: Date()))] \(text)\n"
        print(line, terminator: "")
        queue.async {
            if let handle = try? FileHandle(forWritingTo: AppPaths.logFile) {
                handle.seekToEndOfFile()
                if let data = line.data(using: .utf8) { handle.write(data) }
                try? handle.close()
            } else {
                try? line.write(to: AppPaths.logFile, atomically: true, encoding: .utf8)
            }
        }
    }
}

// MARK: - 设置

struct PetSettings: Codable {
    var left: Double?
    var top: Double?
    var scale: Double = 0.5
    var skinId: String = "baixiaochun"
    var outfitId: String = ""
    var topMost: Bool = true
    var clickThrough: Bool = false
    var smartPassthrough: Bool = true
    var inputLink: Bool = true
    var loopVoice: Bool = true
    var muted: Bool = false
    var fishing: Bool = false

    enum CodingKeys: String, CodingKey {
        case left = "Left", top = "Top", scale = "Scale"
        case skinId = "SkinId", outfitId = "OutfitId"
        case topMost = "TopMost", clickThrough = "ClickThrough"
        case smartPassthrough = "SmartPassthrough"
        case inputLink = "EnableInputLink", loopVoice = "LoopVoice"
        case muted = "Muted", fishing = "Fishing"
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        left = try c.decodeIfPresent(Double.self, forKey: .left)
        top = try c.decodeIfPresent(Double.self, forKey: .top)
        scale = try c.decodeIfPresent(Double.self, forKey: .scale) ?? 0.5
        skinId = try c.decodeIfPresent(String.self, forKey: .skinId) ?? "baixiaochun"
        outfitId = try c.decodeIfPresent(String.self, forKey: .outfitId) ?? ""
        topMost = try c.decodeIfPresent(Bool.self, forKey: .topMost) ?? true
        clickThrough = try c.decodeIfPresent(Bool.self, forKey: .clickThrough) ?? false
        smartPassthrough = try c.decodeIfPresent(Bool.self, forKey: .smartPassthrough) ?? true
        inputLink = try c.decodeIfPresent(Bool.self, forKey: .inputLink) ?? true
        loopVoice = try c.decodeIfPresent(Bool.self, forKey: .loopVoice) ?? true
        muted = try c.decodeIfPresent(Bool.self, forKey: .muted) ?? false
        fishing = try c.decodeIfPresent(Bool.self, forKey: .fishing) ?? false
    }
}

final class SettingsStore {
    static let shared = SettingsStore()

    private(set) var value = PetSettings()

    private init() {
        guard let data = try? Data(contentsOf: AppPaths.settingsFile),
              let loaded = try? JSONDecoder().decode(PetSettings.self, from: data) else { return }
        value = loaded
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: AppPaths.settingsFile, options: .atomic)
    }

    func update(_ mutate: (inout PetSettings) -> Void) {
        mutate(&value)
        save()
    }
}

// MARK: - 皮肤清单

struct OutfitInfo {
    let id: String
    let name: String
}

struct StickerInfo {
    let id: String
    let label: String
}

struct SkinInfo {
    let id: String
    let name: String
    let canvas: CGSize
    let outfits: [OutfitInfo]
    let stickers: [StickerInfo]
}

enum SkinCatalog {
    static func loadAll(root: URL) -> [SkinInfo] {
        let skinsDir = root.appendingPathComponent("skins", isDirectory: true)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: skinsDir.path)) ?? []
        var result: [SkinInfo] = []

        for folder in names.sorted() {
            let manifestURL = skinsDir.appendingPathComponent(folder).appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: manifestURL),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }
            let id = object["id"] as? String ?? folder
            let name = object["name"] as? String ?? id

            var canvas = CGSize(width: 560, height: 440)
            if let c = object["canvas"] as? [String: Any] {
                let w = (c["width"] as? NSNumber)?.doubleValue
                let h = (c["height"] as? NSNumber)?.doubleValue
                if let w, let h, w > 0, h > 0 { canvas = CGSize(width: w, height: h) }
            }

            var outfits: [OutfitInfo] = []
            for raw in (object["outfits"] as? [[String: Any]]) ?? [] {
                let oid = raw["id"] as? String ?? ""
                guard !oid.isEmpty else { continue }
                outfits.append(OutfitInfo(id: oid, name: raw["name"] as? String ?? oid))
            }

            var stickers: [StickerInfo] = []
            for raw in (object["stickers"] as? [[String: Any]]) ?? [] {
                guard let sid = raw["id"] as? String, !sid.isEmpty else { continue }
                stickers.append(StickerInfo(id: sid, label: raw["label"] as? String ?? sid))
            }

            result.append(SkinInfo(id: id, name: name, canvas: canvas, outfits: outfits, stickers: stickers))
        }

        if result.isEmpty {
            result = [SkinInfo(id: "baixiaochun", name: "白小纯", canvas: CGSize(width: 560, height: 440), outfits: [], stickers: [])]
        }
        return result
    }
}

// MARK: - JSON 小工具

func jsonString(_ object: Any) -> String {
    guard JSONSerialization.isValidJSONObject(object),
          let data = try? JSONSerialization.data(withJSONObject: object),
          let text = String(data: data, encoding: .utf8) else { return "null" }
    return text
}
