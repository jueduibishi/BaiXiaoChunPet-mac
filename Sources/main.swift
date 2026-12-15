import AppKit

let arguments = CommandLine.arguments

if let index = arguments.firstIndex(of: "--snapshot"), index + 1 < arguments.count {
    var expression: String?
    if let e = arguments.firstIndex(of: "--expression"), e + 1 < arguments.count {
        expression = arguments[e + 1]
    }
    var bubble: String?
    if let b = arguments.firstIndex(of: "--bubble"), b + 1 < arguments.count {
        bubble = arguments[b + 1]
    }
    SnapshotRunner.run(outputPath: arguments[index + 1], expression: expression, bubble: bubble)
} else {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.setActivationPolicy(.accessory)
    application.run()
}
