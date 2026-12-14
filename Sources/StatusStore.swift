import Foundation

enum JobState: String, Codable, CaseIterable {
    case wait, busy, error, done

    var label: String {
        switch self {
        case .busy: return L("Running")
        case .wait: return L("Waiting for approval")
        case .error: return L("Error")
        case .done: return L("Reply ready")
        }
    }

    var rank: Int {
        switch self {
        case .wait: return 0
        case .busy: return 1
        case .error: return 2
        case .done: return 3
        }
    }

    var isActive: Bool { self == .busy || self == .wait }
}

struct Job {
    var id: String
    var project: String
    var title: String?
    var agent: String
    var state: JobState
    var path: String?
    var time: TimeInterval
}

struct SessionAlert {
    var project: String
    var title: String?
    var agent: String
    var state: JobState
    var path: String?
    var seq: Int
}

struct SnapshotRow: Codable {
    let project: String
    let title: String?
    let agent: String
    let state: String
    let path: String?
}

struct SnapshotAlert: Codable {
    let project: String
    let title: String?
    let agent: String
    let state: String
    let path: String?
    let seq: Int
}

struct StateSnapshot: Codable {
    let marker: String
    let boot: String
    let rows: [SnapshotRow]
    let alerts: [SnapshotAlert]
}

private struct IngestResult {
    let valid: Bool
    let changed: Bool
    let alert: SessionAlert?
}

final class StatusStore {
    static let marker = "tangbell-menu-v1"

    private let lock = NSLock()
    private var jobs: [String: Job] = [:]
    private var alerts: [SessionAlert] = []
    private var sequence = 0
    let boot = UUID().uuidString

    var onJobsChanged: (() -> Void)?
    var onAlert: ((SessionAlert) -> Void)?

    private static let claudeStates: [String: JobState] = [
        "UserPromptSubmit": .busy,
        "PermissionRequest": .wait,
        "Stop": .done,
        "StopFailure": .error,
    ]

    @discardableResult
    func ingest(data: Data) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        return ingest(object: object)
    }

    @discardableResult
    func ingest(object: [String: Any]) -> Bool {
        let result = mutate(object: object)
        if result.changed {
            DispatchQueue.main.async { [weak self] in self?.onJobsChanged?() }
        }
        if let alert = result.alert {
            DispatchQueue.main.async { [weak self] in self?.onAlert?(alert) }
        }
        return result.valid
    }

    func snapshot(limit: Int = 12) -> StateSnapshot {
        lock.lock()
        defer { lock.unlock() }
        trimLocked()
        let rows = jobs.values
            .sorted { left, right in
                if left.state.rank != right.state.rank { return left.state.rank < right.state.rank }
                return left.time > right.time
            }
            .prefix(limit)
            .map {
                SnapshotRow(
                    project: $0.project,
                    title: $0.title,
                    agent: $0.agent,
                    state: $0.state.rawValue,
                    path: $0.path
                )
            }
        let bellRows = alerts.suffix(40).map {
            SnapshotAlert(
                project: $0.project,
                title: $0.title,
                agent: $0.agent,
                state: $0.state.rawValue,
                path: $0.path,
                seq: $0.seq
            )
        }
        return StateSnapshot(marker: Self.marker, boot: boot, rows: Array(rows), alerts: Array(bellRows))
    }

    func snapshotData() -> Data {
        (try? JSONEncoder().encode(snapshot())) ?? Data(#"{"marker":"tangbell-menu-v1","boot":"","rows":[],"alerts":[]}"#.utf8)
    }

    private func mutate(object: [String: Any]) -> IngestResult {
        guard let parsed = parse(object: object) else {
            return IngestResult(valid: false, changed: false, alert: nil)
        }

        lock.lock()
        defer { lock.unlock() }

        if parsed.state == "closed" {
            let removed = jobs.removeValue(forKey: parsed.key) != nil
            return IngestResult(valid: true, changed: removed, alert: nil)
        }

        guard let state = JobState(rawValue: parsed.state) else {
            return IngestResult(valid: false, changed: false, alert: nil)
        }

        let title = cleanTitle(parsed.title)
        let previous = jobs[parsed.key]
        if let previous {
            if previous.state == state {
                if previous.title != title {
                    jobs[parsed.key]?.title = title
                    return IngestResult(valid: true, changed: true, alert: nil)
                }
                return IngestResult(valid: true, changed: false, alert: nil)
            }
            if previous.state == .error && state == .done {
                if previous.title != title {
                    jobs[parsed.key]?.title = title
                    return IngestResult(valid: true, changed: true, alert: nil)
                }
                return IngestResult(valid: true, changed: false, alert: nil)
            }
        }

        let job = Job(
            id: parsed.key,
            project: clean(parsed.project, fallback: L("Project")),
            title: title,
            agent: parsed.agent,
            state: state,
            path: cleanPath(parsed.path),
            time: ProcessInfo.processInfo.systemUptime
        )
        jobs[parsed.key] = job

        var alert: SessionAlert?
        if state == .done || state == .wait || state == .error {
            sequence += 1
            let item = SessionAlert(
                project: job.project,
                title: job.title,
                agent: job.agent,
                state: state,
                path: job.path,
                seq: sequence
            )
            alerts.append(item)
            if alerts.count > 40 { alerts.removeFirst(alerts.count - 40) }
            alert = item
        }
        trimLocked()
        return IngestResult(valid: true, changed: true, alert: alert)
    }

    private struct Parsed {
        let key: String
        let project: String
        let title: String?
        let agent: String
        let state: String
        let path: String?
    }

    private func parse(object: [String: Any]) -> Parsed? {
        if let hook = object["hook_event_name"] as? String {
            guard let session = object["session_id"] as? String, !session.isEmpty, session.count <= 180 else {
                return nil
            }
            guard let state = Self.claudeStates[hook] else { return nil }
            let cwd = (object["cwd"] as? String) ?? ""
            let project = URL(fileURLWithPath: cwd).lastPathComponent
            return Parsed(
                key: "cc:" + session,
                project: project,
                title: nil,
                agent: "Claude Code",
                state: state.rawValue,
                path: cwd
            )
        }

        guard var key = object["id"] as? String, !key.isEmpty, key.count <= 180 else { return nil }
        guard var state = object["state"] as? String else { return nil }
        if state == "demo" {
            key += UUID().uuidString
            state = "done"
            return Parsed(
                key: key,
                project: "Test",
                title: L("Test notification"),
                agent: "Tangbell",
                state: state,
                path: nil
            )
        }
        guard JobState(rawValue: state) != nil || state == "closed" else { return nil }
        let project = (object["project"] as? String) ?? L("Project")
        let title = object["title"] as? String
        let agent = (object["agent"] as? String) ?? "OpenCode"
        let path = object["path"] as? String
        return Parsed(key: key, project: project, title: title, agent: agent, state: state, path: path)
    }

    private func trimLocked() {
        let now = ProcessInfo.processInfo.systemUptime
        for (key, job) in Array(jobs) {
            let lifetime = (job.state == .busy || job.state == .wait) ? 14_400.0 : 1_800.0
            if now - job.time > lifetime { jobs.removeValue(forKey: key) }
        }
        while jobs.count > 100 {
            guard let oldest = jobs.min(by: { $0.value.time < $1.value.time })?.key else { break }
            jobs.removeValue(forKey: oldest)
        }
    }

    private func clean(_ value: String, fallback: String) -> String {
        let printable = value.unicodeScalars
            .filter { !CharacterSet.controlCharacters.contains($0) }
            .map(String.init)
            .joined()
        let trimmed = printable.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = trimmed.isEmpty ? fallback : trimmed
        return String(text.prefix(45))
    }

    private func cleanTitle(_ value: String?) -> String? {
        guard let value else { return nil }
        let printable = value.unicodeScalars
            .filter { !CharacterSet.controlCharacters.contains($0) }
            .map(String.init)
            .joined()
        let trimmed = printable.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(70))
    }

    private func cleanPath(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/"), trimmed.count <= 500 else { return nil }
        return trimmed
    }
}
