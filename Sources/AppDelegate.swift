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
            if working > 0 { parts.append("\(working) çalışıyor") }
            if waiting > 0 { parts.append("\(waiting) onay bekliyor") }
            if errors > 0 { parts.append("\(errors) hata") }
            button.toolTip = parts.isEmpty ? "Mandalina Zili · aktif oturum yok" : "Mandalina Zili · " + parts.joined(separator: " · ")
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
                title = "Aktif oturum yok"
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
                "Bildirim izni kapalı — Ayarları aç…",
                action: #selector(openNotificationSettingsFromMenu),
                symbol: "exclamationmark.triangle"
            )
        }

        menu.addItem(.separator())
        add(menu, "Test bildirimi gönder", action: #selector(testNotification), symbol: "bell.badge")
        if !bridgeStatus.isRunning {
            add(menu, "Köprüyü yeniden başlat", action: #selector(restartBridge), symbol: "arrow.clockwise")
        }
        let pluginStatus = Integrations.openCodeStatus()
        if pluginStatus.needsAction {
            add(menu, "OpenCode eklentisini kur…", action: #selector(installOpenCodeFromMenu), symbol: "puzzlepiece.extension")
        }
        add(menu, "Ayarlar…", action: #selector(openSettings), key: ",", symbol: "gearshape")
        menu.addItem(.separator())
        add(
            menu,
            settingsModel.soundEnabled ? "Sesi kapat" : "Sesi aç",
            action: #selector(toggleSound),
            symbol: settingsModel.soundEnabled ? "speaker.slash" : "speaker.wave.2"
        )
        menu.addItem(.separator())
        add(menu, "Mandalina Zili'nden çık", action: #selector(quit), key: "q", symbol: "power")

        statusItem.menu = menu
    }

    private func summaryText(working: Int, waiting: Int, done: Int, errors: Int) -> String {
        var parts: [String] = []
        if waiting > 0 { parts.append("\(waiting) onay bekliyor") }
        if working > waiting { parts.append("\(working - waiting) çalışıyor") }
        if errors > 0 { parts.append("\(errors) hata") }
        if done > 0 { parts.append("\(done) hazır") }
        return parts.isEmpty ? "Oturumlar" : parts.joined(separator: " · ")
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
        item.toolTip = "Tıkla: terminale git · ⌥ tıkla: klasörü göster\n\(row.project) · \(row.agent) · \(state.label)\(row.path.map { "\n\($0)" } ?? "")"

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
        let openFolder = UNNotificationAction(identifier: "OPEN_FOLDER", title: "Klasörü Göster", options: [])
        let category = UNNotificationCategory(
            identifier: "MANDALINA_SESSION",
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
                    alert.messageText = "Bildirimlere izin ver?"
                    alert.informativeText = "OpenCode veya Claude Code oturumu bittiğinde zil haber verecek. macOS bir kez izin soracak; izin vermezsen menü çubuğu durumu çalışmaya devam eder."
                    alert.addButton(withTitle: "İzin Ver")
                    alert.addButton(withTitle: "Şimdi Değil")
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
                UserDefaults.standard.set(granted ? "açık" : "reddedildi", forKey: "lastNotificationStatus")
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
        case .notDetermined: label = "izin sorulmadı"
        case .denied: label = "reddedildi"
        case .authorized: label = "açık"
        case .provisional: label = "geçici"
        @unknown default: label = "bilinmiyor"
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
        alert.messageText = "Bildirimler kapalı"
        alert.informativeText = "Mandalina Zili oturum bitince haber veremiyor.\n\nSistem Ayarları → Bildirimler → Mandalina Zili bölümünden bildirimlere izin ver."
        alert.addButton(withTitle: "Ayarları Aç")
        alert.addButton(withTitle: "Sonra")
        if alert.runModal() == .alertFirstButtonReturn {
            openNotificationSettings()
        }
    }

    private func sendWelcomeIfNeeded() {
        guard !Preferences.didWelcome else { return }
        Preferences.didWelcome = true
        let content = UNMutableNotificationContent()
        content.title = "Mandalina Zili hazır"
        content.body = "Menü çubuğundaki zil, OpenCode ve Claude Code oturumlarını gösterir."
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
        content.title = "Mandalina Zili çalışıyor"
        content.body = "OpenCode yanıtı bu şekilde haber verir."
        content.sound = settingsModel.soundEnabled ? .default : nil
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)) { [weak self] error in
            guard let error else { return }
            DispatchQueue.main.async {
                self?.presentAlert(
                    title: "Test bildirimi gönderilemedi",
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
            content.categoryIdentifier = "MANDALINA_SESSION"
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
        case .done: return "\(context) · yanıtı kontrol edebilirsin"
        case .wait: return "\(context) · izin isteği seni bekliyor"
        case .error: return "\(context) · oturumda hata oluştu"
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
            title: "Bildirim izni kapalı",
            body: "Sistem Ayarları → Bildirimler → Mandalina Zili bölümünden izin ver."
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
                title: "Eklenti kurulamadı",
                body: "\(Integrations.openCodePluginFile.path) konumunda başka bir dosya var. Mandalina Zili bu dosyanın üzerine yazmaz."
            )
            return
        }
        guard confirm(
            title: status == .outdated ? "OpenCode eklentisi güncellensin mi?" : "OpenCode eklentisi kurulsun mu?",
            body: "Yalnızca şu dosya yazılır:\n\(Integrations.openCodePluginFile.path)\n\nVar olan OpenCode ayarlarına dokunulmaz.",
            button: status == .outdated ? "Güncelle" : "Kur"
        ) else { return }

        do {
            try Integrations.installOpenCodePlugin()
            settingsModel.message = "OpenCode eklentisi kuruldu. Açık OpenCode oturumları dosyayı otomatik yükler; görünmezse OpenCode'u yeniden başlat."
            settingsModel.refresh()
            updateSettingsModel()
            refreshMenu()
        } catch {
            settingsModel.message = "OpenCode eklentisi kurulamadı: \(error.localizedDescription)"
            presentAlert(title: "Eklenti kurulamadı", body: error.localizedDescription)
        }
    }

    private func removeOpenCode() {
        guard confirm(
            title: "OpenCode eklentisi kaldırılsın mı?",
            body: "Eklenti dosyası silinmez, `index.js.removed-…` adıyla yedeklenir.",
            button: "Kaldır"
        ) else { return }
        do {
            try Integrations.removeOpenCodePlugin()
            settingsModel.message = "OpenCode eklentisi kaldırıldı."
            settingsModel.refresh()
            updateSettingsModel()
            refreshMenu()
        } catch {
            settingsModel.message = "Eklenti kaldırılamadı: \(error.localizedDescription)"
        }
    }

    private func installClaudeHooks() {
        guard confirm(
            title: "Claude Code hook'ları kurulsun mu?",
            body: "~/.claude/settings.json içine dört HTTP hook eklenir. Dosya önce otomatik yedeklenir; diğer ayarlar korunur.",
            button: "Kur"
        ) else { return }
        do {
            try Integrations.installClaudeHooks()
            settingsModel.message = "Claude Code hook'ları kuruldu. Claude Code'u yeniden başlat."
            settingsModel.refresh()
            updateSettingsModel()
            refreshMenu()
        } catch {
            settingsModel.message = "Claude Code hook'ları kurulamadı: \(error.localizedDescription)"
            presentAlert(title: "Hook'lar kurulamadı", body: error.localizedDescription)
        }
    }

    private func removeClaudeHooks() {
        guard confirm(
            title: "Claude Code hook'ları kaldırılsın mı?",
            body: "Yalnızca Mandalina Zili'nin eklediği hook'lar çıkarılır. settings.json önce yedeklenir.",
            button: "Kaldır"
        ) else { return }
        do {
            try Integrations.removeClaudeHooks()
            settingsModel.message = "Claude Code hook'ları kaldırıldı."
            settingsModel.refresh()
            updateSettingsModel()
            refreshMenu()
        } catch {
            settingsModel.message = "Hook'lar kaldırılamadı: \(error.localizedDescription)"
        }
    }

    // MARK: - Alerts

    private func confirm(title: String, body: String, button: String) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = body
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Vazgeç")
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
        window.title = "Mandalina Zili"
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
