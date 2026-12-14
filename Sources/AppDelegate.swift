import AppKit
import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    static var startWithSettings = false

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let store = StatusStore()
    private let center = UNUserNotificationCenter.current()
    private var server: BridgeServer!
    private let settingsModel = SettingsModel()
    private lazy var animator = StatusAnimator()
    private var settingsWindow: SettingsWindowController?
    private var bridgeStatus: BridgeServer.Status = .stopped
    private var visibleRows: [SnapshotRow] = []
    private var notificationDenied = false
    private var housekeepingTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        center.delegate = self
        configureNotifications()
        configureServer()
        configureSettingsModel()
        refreshMenu()
        requestNotificationAccessIfNeeded()

        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            self?.refreshMenu()
        }
        RunLoop.main.add(timer, forMode: .common)
        housekeepingTimer = timer

        if Self.startWithSettings {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.showSettings()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        housekeepingTimer?.invalidate()
        server.stop()
    }

    private func configureServer() {
        server = BridgeServer(store: store)
        server.onStatusChange = { [weak self] status in
            guard let self else { return }
            self.bridgeStatus = status
            self.updateSettingsModel()
            self.refreshMenu()
        }
        store.onJobsChanged = { [weak self] in
            self?.updateSettingsModel()
            self?.refreshMenu()
        }
        store.onAlert = { [weak self] alert in
            self?.deliver(alert)
        }
        bridgeStatus = .starting
        server.start()
    }

    private func configureSettingsModel() {
        settingsModel.onSoundChanged = { [weak self] _ in self?.refreshMenu() }
        settingsModel.onIconAnimationChanged = { [weak self] _ in self?.refreshMenu() }
        settingsModel.onRestartBridge = { [weak self] in
            guard let self else { return }
            self.bridgeStatus = .starting
            self.updateSettingsModel()
            self.server.start()
            self.refreshMenu()
        }
        settingsModel.onTestNotification = { [weak self] in self?.sendTestNotification() }
        settingsModel.onOpenNotificationSettings = { [weak self] in self?.openNotificationSettings() }
        settingsModel.onInstallOpenCode = { [weak self] in self?.installOpenCode() }
        settingsModel.onRemoveOpenCode = { [weak self] in self?.removeOpenCode() }
        settingsModel.onInstallClaude = { [weak self] in self?.installClaudeHooks() }
        settingsModel.onRemoveClaude = { [weak self] in self?.removeClaudeHooks() }
        updateSettingsModel()
    }

    private func updateSettingsModel() {
        let snapshot = store.snapshot()
        let active = snapshot.rows.filter { $0.state == "busy" || $0.state == "wait" }.count
        let waiting = snapshot.rows.filter { $0.state == "wait" }.count
        settingsModel.update(bridge: bridgeStatus, sessionCount: active, waitingCount: waiting)
        settingsModel.openCodeStatus = Integrations.openCodeStatus()
        settingsModel.claudeStatus = Integrations.claudeStatus()
        settingsModel.notificationsDenied = notificationDenied
    }

    // MARK: - Menu

    private func refreshMenu() {
        let snapshot = store.snapshot()
        visibleRows = snapshot.rows
        let working = snapshot.rows.filter { $0.state == "busy" || $0.state == "wait" }.count
        let waiting = snapshot.rows.filter { $0.state == "wait" }.count
        let done = snapshot.rows.filter { $0.state == "done" }.count
        let errors = snapshot.rows.filter { $0.state == "error" }.count
        let attention = working + errors

        if let button = statusItem.button {
            let symbol = waiting > 0 ? "bell.badge.fill" : "bell.fill"
            animator.attach(button)
            animator.setEnabled(settingsModel.iconAnimationEnabled)
            let mode: StatusAnimator.Mode = waiting > 0 ? .waiting : (working > 0 ? .busy : .idle)
            animator.update(symbol: symbol, mode: mode)
            button.imagePosition = .imageLeading
            button.imageScaling = .scaleProportionallyDown
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
            button.title = attention > 0 ? " \(attention)" : ""
            var parts: [String] = []
            if working > 0 { parts.append(String(format: L("%d running"), working)) }
            if waiting > 0 { parts.append("\(waiting) onay bekliyor") }
            if errors > 0 { parts.append("\(errors) hata") }
            button.toolTip = parts.isEmpty ? "Tangbell · aktif oturum yok" : "Tangbell · " + parts.joined(separator: " · ")
        }

        let menu = NSMenu()
        menu.autoenablesItems = false

        if !snapshot.rows.isEmpty {
            let summary = summaryText(working: working, waiting: waiting, done: done, errors: errors)
            add(menu, summary, enabled: false, secondary: true)
        }

        if snapshot.rows.isEmpty {
            let title: String
            if bridgeStatus.isRunning {
                title = L("No active sessions")
            } else {
                title = bridgeStatus.summary
            }
            add(menu, title, enabled: false, secondary: true)
        } else {
            for (index, row) in snapshot.rows.enumerated() {
                addRow(menu, row: row, index: index)
            }
        }

        if notificationDenied {
            menu.addItem(.separator())
            add(
                menu,
                L("Notification permission is off - open Settings…"),
                action: #selector(openNotificationSettingsFromMenu),
                symbol: "exclamationmark.triangle"
            )
        }

        menu.addItem(.separator())
        add(menu, L("Send test notification"), action: #selector(testNotification), symbol: "bell.badge")
        if !bridgeStatus.isRunning {
            add(menu, L("Restart bridge"), action: #selector(restartBridge), symbol: "arrow.clockwise")
        }
        let pluginStatus = Integrations.openCodeStatus()
        if pluginStatus.needsAction {
            add(menu, L("Install the OpenCode plugin…"), action: #selector(installOpenCodeFromMenu), symbol: "puzzlepiece.extension")
        }
        add(menu, L("Settings…"), action: #selector(openSettings), key: ",", symbol: "gearshape")
        menu.addItem(.separator())
        add(
            menu,
            settingsModel.soundEnabled ? L("Turn sound off") : L("Turn sound on"),
            action: #selector(toggleSound),
            symbol: settingsModel.soundEnabled ? "speaker.slash" : "speaker.wave.2"
        )
        menu.addItem(.separator())
        add(menu, L("Quit Tangbell"), action: #selector(quit), key: "q", symbol: "power")

        statusItem.menu = menu
    }

    private func summaryText(working: Int, waiting: Int, done: Int, errors: Int) -> String {
        var parts: [String] = []
        if waiting > 0 { parts.append("\(waiting) onay bekliyor") }
        if working > waiting { parts.append(String(format: L("%d running"), working - waiting)) }
        if errors > 0 { parts.append("\(errors) hata") }
        if done > 0 { parts.append(String(format: L("%d ready"), done)) }
        return parts.isEmpty ? L("Sessions") : parts.joined(separator: " · ")
    }

    private func rowLabel(_ row: SnapshotRow) -> String {
        let title = row.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let text = title.isEmpty ? row.project : title
        guard text.count > 54 else { return text }
        return String(text.prefix(53)) + "…"
    }

    private func addRow(_ menu: NSMenu, row: SnapshotRow, index: Int) {
        let state = JobState(rawValue: row.state) ?? .done
        let item = NSMenuItem(title: row.project, action: #selector(openRow(_:)), keyEquivalent: "")
        item.target = self
        item.tag = index
        item.isEnabled = row.path != nil
        item.toolTip = String(format: L("Click: focus terminal · ⌥ click: reveal folder\n%@ · %@ · %@%@"), row.project, row.agent, state.label, row.path.map { "\n\($0)" } ?? "")

        let dotColor: NSColor
        switch state {
        case .wait: dotColor = .systemOrange
        case .busy: dotColor = .systemBlue
        case .error: dotColor = .systemRed
        case .done: dotColor = .systemGreen
        }

        let title = NSMutableAttributedString()
        title.append(NSAttributedString(
            string: "● ",
            attributes: [
                .foregroundColor: dotColor,
                .font: NSFont.systemFont(ofSize: 10),
            ]
        ))
        title.append(NSAttributedString(
            string: rowLabel(row),
            attributes: [
                .foregroundColor: NSColor.labelColor,
                .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            ]
        ))
        title.append(NSAttributedString(
            string: "  \(state.label)",
            attributes: [
                .foregroundColor: NSColor.secondaryLabelColor,
                .font: NSFont.systemFont(ofSize: 12),
            ]
        ))
        item.attributedTitle = title
        menu.addItem(item)
    }

    private func add(
        _ menu: NSMenu,
        _ title: String,
        action: Selector? = nil,
        key: String = "",
        enabled: Bool = true,
        secondary: Bool = false,
        symbol: String? = nil
    ) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.isEnabled = action != nil && enabled
        if let symbol {
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            image?.isTemplate = true
            item.image = image
        }
        if secondary {
            item.attributedTitle = NSAttributedString(
                string: title,
                attributes: [
                    .foregroundColor: NSColor.secondaryLabelColor,
                    .font: NSFont.systemFont(ofSize: 11, weight: .regular),
                ]
            )
        }
        menu.addItem(item)
    }

    @objc private func openRow(_ sender: NSMenuItem) {
        guard visibleRows.indices.contains(sender.tag) else { return }
        let row = visibleRows[sender.tag]
        guard let path = row.path else { return }
        if NSEvent.modifierFlags.contains(.option) {
            reveal(path: path)
            return
        }
        TerminalFocus.focus(path: path, agent: row.agent) { [weak self] in
            self?.reveal(path: path)
        }
    }

    private func reveal(path: String) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            NSSound.beep()
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    @objc private func testNotification() {
        sendTestNotification()
    }

    @objc private func restartBridge() {
        bridgeStatus = .starting
        server.start()
        updateSettingsModel()
        refreshMenu()
    }

    @objc private func installOpenCodeFromMenu() {
        installOpenCode()
    }

    @objc private func openSettings() {
        showSettings()
    }

    @objc private func openNotificationSettingsFromMenu() {
        openNotificationSettings()
    }

    @objc private func toggleSound() {
        settingsModel.soundEnabled.toggle()
        refreshMenu()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Settings window

    private func showSettings() {
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(model: settingsModel)
        }
        settingsModel.refresh()
        updateSettingsModel()
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.showWindow(nil)
        settingsWindow?.window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Notifications

    private func configureNotifications() {
        let focus = UNNotificationAction(identifier: "FOCUS_SESSION", title: "Terminale Git", options: [])
        let openFolder = UNNotificationAction(identifier: "OPEN_FOLDER", title: L("Reveal Folder"), options: [])
        let category = UNNotificationCategory(
            identifier: "TANGBELL_SESSION",
            actions: [focus, openFolder],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])
    }

    private func requestNotificationAccessIfNeeded() {
        center.getNotificationSettings { [weak self] settings in
            guard let self else { return }
            DispatchQueue.main.async {
                self.notificationDenied = settings.authorizationStatus == .denied
                self.recordNotificationStatus(settings.authorizationStatus)
                self.updateSettingsModel()
                self.refreshMenu()
            }
            switch settings.authorizationStatus {
            case .notDetermined:
                DispatchQueue.main.async {
                    guard !UserDefaults.standard.bool(forKey: "didShowNotificationPrimer") else { return }
                    UserDefaults.standard.set(true, forKey: "didShowNotificationPrimer")
                    NSApp.activate(ignoringOtherApps: true)
                    let alert = NSAlert()
                    alert.messageText = L("Allow notifications?")
                    alert.informativeText = L("The bell will tell you when an OpenCode or Claude Code session finishes. macOS asks once; without permission the menu bar state keeps working.")
                    alert.addButton(withTitle: L("Allow"))
                    alert.addButton(withTitle: L("Not Now"))
                    if alert.runModal() == .alertFirstButtonReturn {
                        self.requestAuthorization()
                    }
                }
            case .authorized, .provisional:
                DispatchQueue.main.async { self.sendWelcomeIfNeeded() }
            default:
                break
            }
        }
    }

    private func requestAuthorization() {
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
            guard let self else { return }
            DispatchQueue.main.async {
                self.notificationDenied = !granted
                UserDefaults.standard.set(granted ? "allowed" : "denied", forKey: "lastNotificationStatus")
                self.updateSettingsModel()
                self.refreshMenu()
                if granted {
                    self.sendWelcomeIfNeeded()
                } else {
                    self.showDeniedOnce()
                }
            }
        }
    }

    private func recordNotificationStatus(_ status: UNAuthorizationStatus) {
        let label: String
        switch status {
        // Stored diagnostic token, not UI text: kept in English so both writers agree.
        case .notDetermined: label = "not asked yet"
        case .denied: label = "denied"
        case .authorized: label = "allowed"
        case .provisional: label = "provisional"
        @unknown default: label = "unknown"
        }
        UserDefaults.standard.set(label, forKey: "lastNotificationStatus")
        if status == .denied {
            DispatchQueue.main.async { [weak self] in self?.showDeniedOnce() }
        }
    }

    private func showDeniedOnce() {
        guard !UserDefaults.standard.bool(forKey: "didShowNotificationDeniedAlert") else { return }
        UserDefaults.standard.set(true, forKey: "didShowNotificationDeniedAlert")
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Notifications are off")
        alert.informativeText = L("Tangbell cannot notify you when a session ends.\n\nAllow notifications in System Settings → Notifications → Tangbell.")
        alert.addButton(withTitle: L("Open Settings"))
        alert.addButton(withTitle: "Sonra")
        if alert.runModal() == .alertFirstButtonReturn {
            openNotificationSettings()
        }
    }

    private func sendWelcomeIfNeeded() {
        guard !Preferences.didWelcome else { return }
        Preferences.didWelcome = true
        let content = UNMutableNotificationContent()
        content.title = L("Tangbell is ready")
        content.body = L("The bell in the menu bar tracks OpenCode and Claude Code sessions.")
        content.sound = Preferences.soundEnabled ? .default : nil
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    private func sendTestNotification() {
        center.getNotificationSettings { [weak self] settings in
            guard let self else { return }
            switch settings.authorizationStatus {
            case .notDetermined:
                self.center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    DispatchQueue.main.async {
                        self.notificationDenied = !granted
                        self.updateSettingsModel()
                        self.refreshMenu()
                        if granted { self.deliverTest() } else { self.showNotificationDeniedAlert() }
                    }
                }
            case .authorized, .provisional:
                DispatchQueue.main.async { self.deliverTest() }
            default:
                DispatchQueue.main.async {
                    self.notificationDenied = true
                    self.updateSettingsModel()
                    self.refreshMenu()
                    self.showNotificationDeniedAlert()
                }
            }
        }
    }

    private func deliverTest() {
        let content = UNMutableNotificationContent()
        content.title = L("Tangbell is running")
        content.body = L("This is how OpenCode reports a reply.")
        content.sound = settingsModel.soundEnabled ? .default : nil
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)) { [weak self] error in
            guard let error else { return }
            DispatchQueue.main.async {
                self?.presentAlert(
                    title: L("Could not send test notification"),
                    body: error.localizedDescription
                )
            }
        }
    }

    private func deliver(_ alert: SessionAlert) {
        switch alert.state {
        case .done, .wait:
            animator.celebrate()
        case .error:
            animator.shake()
        case .busy:
            break
        }
        center.getNotificationSettings { [weak self] settings in
            guard let self else { return }
            let allowed = settings.authorizationStatus == .authorized
                || settings.authorizationStatus == .provisional
            guard allowed else {
                DispatchQueue.main.async {
                    self.notificationDenied = settings.authorizationStatus == .denied
                    self.updateSettingsModel()
                    self.refreshMenu()
                }
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "\(alert.title ?? alert.project) · \(alert.state.label)"
            content.body = self.bodyText(for: alert)
            content.categoryIdentifier = "TANGBELL_SESSION"
            content.userInfo = [
                "path": alert.path ?? "",
                "project": alert.project,
                "title": alert.title ?? "",
                "agent": alert.agent,
            ]
            if Preferences.soundEnabled { content.sound = .default }
            self.center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    private func bodyText(for alert: SessionAlert) -> String {
        let sameName = alert.title == nil || alert.title == alert.project
        let context = sameName ? alert.agent : "\(alert.project) · \(alert.agent)"
        switch alert.state {
        case .done: return String(format: L("%@ · you can review the reply"), context)
        case .wait: return String(format: L("%@ · an approval request is waiting for you"), context)
        case .error: return String(format: L("%@ · the session ended with an error"), context)
        case .busy: return context
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if settingsModel.soundEnabled {
            completionHandler([.banner, .list, .sound])
        } else {
            completionHandler([.banner, .list])
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.actionIdentifier == UNNotificationDismissActionIdentifier {
            completionHandler()
            return
        }
        let info = response.notification.request.content.userInfo
        let path = info["path"] as? String
        let agent = info["agent"] as? String ?? "OpenCode"
        if response.actionIdentifier == "OPEN_FOLDER" {
            if let path, !path.isEmpty {
                DispatchQueue.main.async { self.reveal(path: path) }
            }
        } else {
            focusSession(path: path, agent: agent)
        }
        completionHandler()
    }

    private func focusSession(path: String?, agent: String) {
        guard let path, !path.isEmpty else { return }
        TerminalFocus.focus(path: path, agent: agent) { [weak self] in
            self?.reveal(path: path)
        }
    }

    private func showNotificationDeniedAlert() {
        presentAlert(
            title: L("Notification permission is off"),
            body: L("Allow notifications in System Settings → Notifications → Tangbell.")
        )
    }

    private func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Integrations

    private func installOpenCode() {
        let status = Integrations.openCodeStatus()
        if case .conflict = status {
            presentAlert(
                title: L("Plugin could not be installed"),
                body: String(format: L("Another file exists at %@. Tangbell will not overwrite it."), Integrations.openCodePluginFile.path)
            )
            return
        }
        guard confirm(
            title: status == .outdated ? L("Update the OpenCode plugin?") : L("Install the OpenCode plugin?"),
            body: String(format: L("Only this file is written:\n%@\n\nExisting OpenCode settings are left untouched."), Integrations.openCodePluginFile.path),
            button: status == .outdated ? L("Update") : L("Install")
        ) else { return }

        do {
            try Integrations.installOpenCodePlugin()
            settingsModel.message = L("OpenCode plugin installed. Running OpenCode sessions load the file automatically; restart OpenCode if it does not appear.")
            settingsModel.refresh()
            updateSettingsModel()
            refreshMenu()
        } catch {
            settingsModel.message = String(format: L("OpenCode plugin could not be installed: %@"), error.localizedDescription)
            presentAlert(title: L("Plugin could not be installed"), body: error.localizedDescription)
        }
    }

    private func removeOpenCode() {
        guard confirm(
            title: L("Remove the OpenCode plugin?"),
            body: L("The plugin file is not deleted; it is backed up as `index.js.removed-…`."),
            button: L("Remove")
        ) else { return }
        do {
            try Integrations.removeOpenCodePlugin()
            settingsModel.message = L("OpenCode plugin removed.")
            settingsModel.refresh()
            updateSettingsModel()
            refreshMenu()
        } catch {
            settingsModel.message = String(format: L("Plugin could not be removed: %@"), error.localizedDescription)
        }
    }

    private func installClaudeHooks() {
        guard confirm(
            title: L("Install the Claude Code hooks?"),
            body: L("Four HTTP hooks are added to ~/.claude/settings.json. The file is backed up first; other settings are preserved."),
            button: L("Install")
        ) else { return }
        do {
            try Integrations.installClaudeHooks()
            settingsModel.message = L("Claude Code hooks installed. Restart Claude Code.")
            settingsModel.refresh()
            updateSettingsModel()
            refreshMenu()
        } catch {
            settingsModel.message = String(format: L("Claude Code hooks could not be installed: %@"), error.localizedDescription)
            presentAlert(title: L("Hooks could not be installed"), body: error.localizedDescription)
        }
    }

    private func removeClaudeHooks() {
        guard confirm(
            title: L("Remove the Claude Code hooks?"),
            body: L("Only the hooks Tangbell added are removed. settings.json is backed up first."),
            button: L("Remove")
        ) else { return }
        do {
            try Integrations.removeClaudeHooks()
            settingsModel.message = L("Claude Code hooks removed.")
            settingsModel.refresh()
            updateSettingsModel()
            refreshMenu()
        } catch {
            settingsModel.message = String(format: L("Hooks could not be removed: %@"), error.localizedDescription)
        }
    }

    // MARK: - Alerts

    private func confirm(title: String, body: String, button: String) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = body
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: L("Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func presentAlert(title: String, body: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = body
        alert.runModal()
    }
}

final class SettingsWindowController: NSWindowController {
    init(model: SettingsModel) {
        let hosting = NSHostingController(rootView: SettingsView(model: model))
        let window = NSWindow(contentViewController: hosting)
        window.title = "Tangbell"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.center()
        window.setContentSize(NSSize(width: 500, height: 760))
        super.init(window: window)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
