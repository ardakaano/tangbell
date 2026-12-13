import Combine
import Foundation
import ServiceManagement

enum Preferences {
    private static let defaults = UserDefaults.standard

    static var soundEnabled: Bool {
        get {
            if defaults.object(forKey: "soundEnabled") == nil { return true }
            return defaults.bool(forKey: "soundEnabled")
        }
        set { defaults.set(newValue, forKey: "soundEnabled") }
    }

    static var didWelcome: Bool {
        get { defaults.bool(forKey: "didWelcome") }
        set { defaults.set(newValue, forKey: "didWelcome") }
    }

    static var iconAnimationEnabled: Bool {
        get {
            if defaults.object(forKey: "iconAnimationEnabled") == nil { return true }
            return defaults.bool(forKey: "iconAnimationEnabled")
        }
        set { defaults.set(newValue, forKey: "iconAnimationEnabled") }
    }
}

enum LaunchAtLogin {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ enabled: Bool) throws {
        if enabled {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
        } else if SMAppService.mainApp.status == .enabled {
            try SMAppService.mainApp.unregister()
        }
    }
}

final class SettingsModel: ObservableObject {
    @Published var soundEnabled: Bool {
        didSet {
            Preferences.soundEnabled = soundEnabled
            onSoundChanged?(soundEnabled)
        }
    }

    @Published var launchAtLogin: Bool {
        didSet {
            guard !suppressLaunchToggle else { return }
            do {
                try LaunchAtLogin.set(launchAtLogin)
            } catch {
                launchError = error.localizedDescription
                suppressLaunchToggle = true
                launchAtLogin = LaunchAtLogin.isEnabled
                suppressLaunchToggle = false
            }
        }
    }

    @Published var iconAnimationEnabled: Bool {
        didSet {
            Preferences.iconAnimationEnabled = iconAnimationEnabled
            onIconAnimationChanged?(iconAnimationEnabled)
        }
    }

    @Published var bridgeSummary = "Köprü başlatılıyor…"
    @Published var bridgeOK = false
    @Published var sessionCount = 0
    @Published var waitingCount = 0
    @Published var openCodeStatus: IntegrationStatus = .missing
    @Published var claudeStatus: IntegrationStatus = .missing
    @Published var notificationsDenied = false
    @Published var message: String?
    @Published var launchError: String?

    var onSoundChanged: ((Bool) -> Void)?
    var onIconAnimationChanged: ((Bool) -> Void)?
    var onRestartBridge: (() -> Void)?
    var onTestNotification: (() -> Void)?
    var onOpenNotificationSettings: (() -> Void)?
    var onInstallOpenCode: (() -> Void)?
    var onRemoveOpenCode: (() -> Void)?
    var onInstallClaude: (() -> Void)?
    var onRemoveClaude: (() -> Void)?

    private var suppressLaunchToggle = false

    init() {
        soundEnabled = Preferences.soundEnabled
        launchAtLogin = LaunchAtLogin.isEnabled
        iconAnimationEnabled = Preferences.iconAnimationEnabled
    }

    func refresh() {
        openCodeStatus = Integrations.openCodeStatus()
        claudeStatus = Integrations.claudeStatus()
        let currentSound = Preferences.soundEnabled
        if soundEnabled != currentSound { soundEnabled = currentSound }
        let currentAnimation = Preferences.iconAnimationEnabled
        if iconAnimationEnabled != currentAnimation { iconAnimationEnabled = currentAnimation }
        if LaunchAtLogin.isEnabled != launchAtLogin, launchError == nil {
            launchAtLogin = LaunchAtLogin.isEnabled
        }
    }

    func update(bridge: BridgeServer.Status, sessionCount: Int, waitingCount: Int) {
        bridgeSummary = bridge.summary
        bridgeOK = bridge.isRunning
        self.sessionCount = sessionCount
        self.waitingCount = waitingCount
    }
}
