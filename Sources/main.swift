import AppKit
import Foundation
import UserNotifications

let arguments = CommandLine.arguments

if arguments.contains("--install-opencode") {
    do {
        try Integrations.installOpenCodePlugin()
        print("OpenCode plugin installed: \(Integrations.openCodePluginFile.path)")
        exit(0)
    } catch {
        fputs("OpenCode plugin could not be installed: \(error.localizedDescription)\n", stderr)
        exit(1)
    }
}

if arguments.contains("--install-claude") {
    do {
        try Integrations.installClaudeHooks()
        print("Claude Code hooks installed: \(Integrations.claudeSettingsFile.path)")
        exit(0)
    } catch {
        fputs("Claude Code hooks could not be installed: \(error.localizedDescription)\n", stderr)
        exit(1)
    }
}

if arguments.contains("--status") {
    print("OpenCode: \(Integrations.openCodeStatus().title)")
    print("Claude Code: \(Integrations.claudeStatus().title)")
    exit(0)
}

if arguments.contains("--notification-status") {
    let center = UNUserNotificationCenter.current()
    var label = "unknown"
    var finished = false
    center.getNotificationSettings { settings in
        switch settings.authorizationStatus {
        case .notDetermined: label = "not asked yet"
        case .denied: label = "denied"
        case .authorized: label = "allowed"
        case .provisional: label = "provisional"
        @unknown default: label = "unknown"
        }
        finished = true
    }
    let deadline = Date().addingTimeInterval(3)
    while !finished && Date() < deadline {
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
    }
    print("Notification permission: \(label)")
    exit(0)
}

if let index = arguments.firstIndex(of: "--locate-test"), arguments.indices.contains(index + 1) {
    let path = arguments[index + 1]
    if let target = TerminalFocus.locate(path: path, agent: "OpenCode") {
        print("tty=\(target.tty) app=\(target.application.localizedName ?? target.application.bundleIdentifier ?? "?")")
        exit(0)
    }
    print("terminal not found")
    exit(2)
}

if let index = arguments.firstIndex(of: "--focus-test"), arguments.indices.contains(index + 1) {
    let path = arguments[index + 1]
    guard let target = TerminalFocus.locate(path: path, agent: "OpenCode") else {
        print("terminal not found")
        exit(2)
    }
    print("tty=\(target.tty) app=\(target.application.localizedName ?? target.application.bundleIdentifier ?? "?")")
    let ok = TerminalFocus.activate(target)
    print(ok ? "focused" : "activation failed")
    exit(ok ? 0 : 1)
}

let application = NSApplication.shared
let delegate = AppDelegate()
AppDelegate.startWithSettings = arguments.contains("--settings")
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
