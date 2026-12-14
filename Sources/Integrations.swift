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
        case .installed: return L("Installed and up to date")
        case .outdated: return L("Update available")
        case .partial: return L("Partially installed")
        case .missing: return L("Not installed")
        case .conflict: return L("Another file exists")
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
    static let pluginVersion = "2.0.1"
    static let hookURL = "http://127.0.0.1:8779/status"
    private static let pluginMarker = "// Tangbell OpenCode plugin v"

    private static let fileManager = FileManager.default

    static var home: URL { fileManager.homeDirectoryForCurrentUser }
    static var openCodePluginsDirectory: URL {
        home.appendingPathComponent(".config/opencode/plugins", isDirectory: true)
    }
    static var openCodePluginDirectory: URL {
        openCodePluginsDirectory.appendingPathComponent("tangbell", isDirectory: true)
    }
    static var openCodePluginFile: URL {
        openCodePluginDirectory.appendingPathComponent("index.js")
    }
    static var claudeSettingsFile: URL {
        home.appendingPathComponent(".claude/settings.json")
    }

    private static var bundledPlugin: URL? {
        Bundle.main.url(forResource: "tangbell-plugin", withExtension: "js")
    }

    static func openCodeStatus() -> IntegrationStatus {
        guard let bundledPlugin, let data = try? Data(contentsOf: bundledPlugin) else {
            return .error(L("plugin source not found in the app"))
        }
        guard fileManager.fileExists(atPath: openCodePluginFile.path) else {
            return .missing
        }
        guard let existing = try? Data(contentsOf: openCodePluginFile) else {
            return .error(L("could not read the plugin"))
        }
        if existing == data { return .installed }
        let text = String(data: existing, encoding: .utf8) ?? ""
        if text.contains(pluginMarker) { return .outdated }
        return .conflict
    }

    static func installOpenCodePlugin() throws {
        guard let bundledPlugin, let data = try? Data(contentsOf: bundledPlugin) else {
            throw IntegrationError(message: L("Plugin source not found in the app bundle."))
        }
        try fileManager.createDirectory(at: openCodePluginDirectory, withIntermediateDirectories: true)

        if fileManager.fileExists(atPath: openCodePluginFile.path),
           let existing = try? String(contentsOf: openCodePluginFile, encoding: .utf8),
           !existing.contains(pluginMarker) {
            throw IntegrationError(message: String(format: L("%@ exists and is not owned by Tangbell. It was not overwritten."), openCodePluginFile.path))
        }

        try data.write(to: openCodePluginFile, options: .atomic)
        let manifest = """
        {
          "name": "tangbell",
          "version": "\(pluginVersion)",
          "type": "module"
        }
        """
        try Data(manifest.utf8).write(
            to: openCodePluginDirectory.appendingPathComponent("package.json"),
            options: .atomic
        )
    }

    static func removeOpenCodePlugin() throws {
        guard fileManager.fileExists(atPath: openCodePluginFile.path) else { return }
        let backup = openCodePluginDirectory.appendingPathComponent("index.js.removed-\(timestamp())")
        try fileManager.moveItem(at: openCodePluginFile, to: backup)
    }

    static func claudeStatus() -> IntegrationStatus {
        guard fileManager.fileExists(atPath: claudeSettingsFile.path) else { return .missing }
        guard let object = readClaudeSettings() else {
            return .error(L("could not read settings.json"))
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
                throw IntegrationError(message: L("~/.claude/settings.json is not valid JSON. The file was not changed."))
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
            throw IntegrationError(message: L("~/.claude/settings.json is not valid JSON. The file was not changed."))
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
            .appendingPathComponent("settings.json.tangbell-\(timestamp())")
        try? fileManager.copyItem(at: claudeSettingsFile, to: backup)
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }
}
