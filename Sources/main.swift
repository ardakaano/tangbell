import AppKit
import Foundation
import UserNotifications

let arguments = CommandLine.arguments

if arguments.contains("--install-opencode") {
    do {
        try Integrations.installOpenCodePlugin()
        print("OpenCode eklentisi kuruldu: \(Integrations.openCodePluginFile.path)")
        exit(0)
    } catch {
        fputs("OpenCode eklentisi kurulamadı: \(error.localizedDescription)\n", stderr)
        exit(1)
    }
}

if arguments.contains("--install-claude") {
    do {
        try Integrations.installClaudeHooks()
        print("Claude Code hook'ları kuruldu: \(Integrations.claudeSettingsFile.path)")
        exit(0)
    } catch {
        fputs("Claude Code hook'ları kurulamadı: \(error.localizedDescription)\n", stderr)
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
    var label = "bilinmiyor"
    var finished = false
    center.getNotificationSettings { settings in
        switch settings.authorizationStatus {
        case .notDetermined: label = "izin sorulmadı"
        case .denied: label = "reddedildi"
        case .authorized: label = "açık"
        case .provisional: label = "geçici"
        @unknown default: label = "bilinmiyor"
        }
        finished = true
    }
    let deadline = Date().addingTimeInterval(3)
    while !finished && Date() < deadline {
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
    }
    print("Bildirim izni: \(label)")
    exit(0)
}

if let index = arguments.firstIndex(of: "--locate-test"), arguments.indices.contains(index + 1) {
    let path = arguments[index + 1]
    if let target = TerminalFocus.locate(path: path, agent: "OpenCode") {
        print("tty=\(target.tty) app=\(target.application.localizedName ?? target.application.bundleIdentifier ?? "?")")
        exit(0)
    }
    print("terminal bulunamadı")
    exit(2)
}

if let index = arguments.firstIndex(of: "--focus-test"), arguments.indices.contains(index + 1) {
    let path = arguments[index + 1]
    guard let target = TerminalFocus.locate(path: path, agent: "OpenCode") else {
        print("terminal bulunamadı")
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
