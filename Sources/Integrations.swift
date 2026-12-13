import Foundation

enum IntegrationStatus: Equatable {
    case installed
    case outdated
    case partial
    case missing
    case conflict
    case error(String)

    var title: String {
        switch self {
        case .installed: return "Kurulu ve güncel"
        case .outdated: return "Güncelleme var"
        case .partial: return "Kısmen kurulu"
        case .missing: return "Kurulu değil"
        case .conflict: return "Başka bir dosya var"
        case .error(let message): return "Hata: \(message)"
        }
    }

    var needsAction: Bool {
        switch self {
        case .installed: return false
        default: return true
        }
    }

    var isOK: Bool {
        if case .installed = self { return true }
        return false
    }
}

struct IntegrationError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum Integrations {
    static let pluginVersion = "2.0.0"
    static let hookURL = "http://127.0.0.1:8779/status"
    private static let pluginMarker = "// Mandalina Zili OpenCode plugin v"

    private static let fileManager = FileManager.default

    static var home: URL { fileManager.homeDirectoryForCurrentUser }
    static var openCodePluginsDirectory: URL {
        home.appendingPathComponent(".config/opencode/plugins", isDirectory: true)
    }
    static var openCodePluginDirectory: URL {
        openCodePluginsDirectory.appendingPathComponent("mandalina-zili", isDirectory: true)
    }
    static var openCodePluginFile: URL {
        openCodePluginDirectory.appendingPathComponent("index.js")
    }
    static var legacyOpenCodePlugin: URL {
        openCodePluginsDirectory.appendingPathComponent("mandalina-menubar.js")
    }
    static var claudeSettingsFile: URL {
        home.appendingPathComponent(".claude/settings.json")
    }

    private static var bundledPlugin: URL? {
        Bundle.main.url(forResource: "mandalina-plugin", withExtension: "js")
    }

    static func openCodeStatus() -> IntegrationStatus {
        guard let bundledPlugin, let data = try? Data(contentsOf: bundledPlugin) else {
            return .error("eklenti kaynağı uygulamada bulunamadı")
        }
        guard fileManager.fileExists(atPath: openCodePluginFile.path) else {
            if fileManager.fileExists(atPath: legacyOpenCodePlugin.path) { return .outdated }
            return .missing
        }
        guard let existing = try? Data(contentsOf: openCodePluginFile) else {
            return .error("eklenti okunamadı")
        }
        if existing == data { return .installed }
        let text = String(data: existing, encoding: .utf8) ?? ""
        if text.contains(pluginMarker) { return .outdated }
        return .conflict
    }

    static func installOpenCodePlugin() throws {
        guard let bundledPlugin, let data = try? Data(contentsOf: bundledPlugin) else {
            throw IntegrationError(message: "Eklenti kaynağı uygulama paketinde bulunamadı.")
        }
        try fileManager.createDirectory(at: openCodePluginDirectory, withIntermediateDirectories: true)

        if fileManager.fileExists(atPath: openCodePluginFile.path),
           let existing = try? String(contentsOf: openCodePluginFile, encoding: .utf8),
           !existing.contains(pluginMarker) {
            throw IntegrationError(message: "\(openCodePluginFile.path) konumunda Mandalina Zili'ye ait olmayan bir dosya var. Üzerine yazılmadı.")
        }

        try data.write(to: openCodePluginFile, options: .atomic)
        let manifest = """
        {
          "name": "mandalina-zili",
          "version": "\(pluginVersion)",
          "type": "module"
        }
        """
        try Data(manifest.utf8).write(
            to: openCodePluginDirectory.appendingPathComponent("package.json"),
            options: .atomic
        )
        disableLegacyPluginIfNeeded()
    }

    static func removeOpenCodePlugin() throws {
        guard fileManager.fileExists(atPath: openCodePluginFile.path) else { return }
        let backup = openCodePluginDirectory.appendingPathComponent("index.js.removed-\(timestamp())")
        try fileManager.moveItem(at: openCodePluginFile, to: backup)
    }

    private static func disableLegacyPluginIfNeeded() {
        guard fileManager.fileExists(atPath: legacyOpenCodePlugin.path) else { return }
        let text = (try? String(contentsOf: legacyOpenCodePlugin, encoding: .utf8)) ?? ""
        guard text.contains("8779") else { return }
        let backup = openCodePluginsDirectory.appendingPathComponent("mandalina-menubar.js.disabled-\(timestamp())")
        try? fileManager.moveItem(at: legacyOpenCodePlugin, to: backup)
    }

    static func claudeStatus() -> IntegrationStatus {
        guard fileManager.fileExists(atPath: claudeSettingsFile.path) else { return .missing }
        guard let object = readClaudeSettings() else {
            return .error("settings.json okunamadı")
        }
        let events = ["UserPromptSubmit", "PermissionRequest", "Stop", "StopFailure"]
        let present = events.filter { event in eventHasOurHook(object, event: event) }.count
        if present == events.count { return .installed }
        if present == 0 { return .missing }
        return .partial
    }

    static func installClaudeHooks() throws {
        try fileManager.createDirectory(
            at: claudeSettingsFile.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        var object: [String: Any] = [:]
        if fileManager.fileExists(atPath: claudeSettingsFile.path) {
            backupClaudeSettings()
            guard let existing = readClaudeSettings() else {
                throw IntegrationError(message: "~/.claude/settings.json geçerli JSON değil. Dosya değiştirilmedi.")
            }
            object = existing
        }
        var hooks = object["hooks"] as? [String: Any] ?? [:]
        for event in ["UserPromptSubmit", "PermissionRequest", "Stop", "StopFailure"] {
            if eventHasOurHook(object, event: event) { continue }
            var groups = hooks[event] as? [[String: Any]] ?? []
            groups.append([
                "hooks": [[
                    "type": "http",
                    "url": hookURL,
                    "timeout": 1,
                ]],
            ])
            hooks[event] = groups
        }
        object["hooks"] = hooks
        try writeClaudeSettings(object)
    }

    static func removeClaudeHooks() throws {
        guard fileManager.fileExists(atPath: claudeSettingsFile.path) else { return }
        guard var object = readClaudeSettings() else {
            throw IntegrationError(message: "~/.claude/settings.json geçerli JSON değil. Dosya değiştirilmedi.")
        }
        backupClaudeSettings()
        var hooks = object["hooks"] as? [String: Any] ?? [:]
        for (event, rawGroups) in Array(hooks) {
            guard let groups = rawGroups as? [[String: Any]] else { continue }
            let filtered = groups.compactMap { group -> [String: Any]? in
                guard let entries = group["hooks"] as? [[String: Any]] else { return group }
                let remaining = entries.filter { entry in
                    !((entry["url"] as? String) == hookURL)
                }
                guard !remaining.isEmpty else { return nil }
                var updated = group
                updated["hooks"] = remaining
                return updated
            }
            if filtered.isEmpty {
                hooks.removeValue(forKey: event)
            } else {
                hooks[event] = filtered
            }
        }
        if hooks.isEmpty {
            object.removeValue(forKey: "hooks")
        } else {
            object["hooks"] = hooks
        }
        try writeClaudeSettings(object)
    }

    private static func eventHasOurHook(_ object: [String: Any], event: String) -> Bool {
        guard let hooks = object["hooks"] as? [String: Any],
              let groups = hooks[event] as? [[String: Any]] else { return false }
        for group in groups {
            guard let entries = group["hooks"] as? [[String: Any]] else { continue }
            for entry in entries where (entry["url"] as? String) == hookURL {
                return true
            }
        }
        return false
    }

    private static func readClaudeSettings() -> [String: Any]? {
        guard let data = try? Data(contentsOf: claudeSettingsFile) else { return nil }
        if data.isEmpty { return [:] }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object
    }

    private static func writeClaudeSettings(_ object: [String: Any]) throws {
        var clean = object
        if let hooks = clean["hooks"] as? [String: Any], hooks.isEmpty {
            clean.removeValue(forKey: "hooks")
        }
        let data = try JSONSerialization.data(
            withJSONObject: clean,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        try data.write(to: claudeSettingsFile, options: .atomic)
    }

    private static func backupClaudeSettings() {
        guard fileManager.fileExists(atPath: claudeSettingsFile.path) else { return }
        let backup = claudeSettingsFile.deletingLastPathComponent()
            .appendingPathComponent("settings.json.mandalina-\(timestamp())")
        try? fileManager.copyItem(at: claudeSettingsFile, to: backup)
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }
}
