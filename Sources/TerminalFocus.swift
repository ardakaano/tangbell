import AppKit
import Foundation

enum TerminalFocus {
    struct Target {
        let tty: String
        let application: NSRunningApplication
    }

    static func focus(path: String, agent: String, fallback: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let target = locate(path: path, agent: agent)
            DispatchQueue.main.async {
                if let target, activate(target) { return }
                fallback()
            }
        }
    }

    static func locate(path: String, agent: String) -> Target? {
        let candidates = tuiProcesses(agent: agent)
        guard !candidates.isEmpty else { return nil }

        let wanted = normalized(path)
        let matches = candidates.filter { normalized($0.cwd) == wanted }
        let candidate: TUIProcess?
        if let first = matches.first {
            candidate = first
        } else if candidates.count == 1 {
            candidate = candidates.first
        } else {
            let base = URL(fileURLWithPath: path).lastPathComponent.lowercased()
            candidate = candidates.first {
                URL(fileURLWithPath: $0.cwd).lastPathComponent.lowercased() == base
            }
        }
        guard let candidate, !candidate.tty.isEmpty else { return nil }

        var pid = candidate.pid
        for _ in 0..<12 {
            let parent = parentPID(of: pid)
            guard parent > 1 else { break }
            if let application = NSRunningApplication(processIdentifier: parent),
               application.bundleURL?.pathExtension == "app" {
                return Target(tty: candidate.tty, application: application)
            }
            pid = parent
        }
        return nil
    }

    @discardableResult
    static func activate(_ target: Target) -> Bool {
        let bundle = target.application.bundleIdentifier ?? ""
        if bundle == "com.apple.Terminal", selectTerminalTab(tty: target.tty) {
            _ = target.application.activate(options: [.activateAllWindows])
            return true
        }
        if bundle == "com.googlecode.iterm2", selectITermTab(tty: target.tty) {
            _ = target.application.activate(options: [.activateAllWindows])
            return true
        }
        return target.application.activate(options: [.activateAllWindows])
    }

    private struct TUIProcess {
        let pid: pid_t
        let tty: String
        let cwd: String
    }

    private static func tuiProcesses(agent: String) -> [TUIProcess] {
        let output = run("/bin/ps", ["-axo", "pid=,tty=,command="])
        var result: [TUIProcess] = []
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3,
                  let pid = pid_t(parts[0]),
                  parts[1] != "??" else { continue }
            let command = String(parts[2])
            guard isCandidate(command: command, agent: agent) else { continue }
            guard let cwd = workingDirectory(of: pid) else { continue }
            let tty = parts[1].hasPrefix("/dev/") ? String(parts[1]) : "/dev/" + parts[1]
            result.append(TUIProcess(pid: pid, tty: tty, cwd: cwd))
        }
        return result
    }

    private static func isCandidate(command: String, agent: String) -> Bool {
        let lower = command.lowercased()
        if lower.contains("grep") || lower.contains("mandalina") { return false }
        if agent == "Claude Code" {
            return lower.contains("claude") && !lower.contains("url handler")
        }
        guard lower.contains("opencode") else { return false }
        if lower.contains(" serve") || lower.contains("--service") { return false }
        if lower.contains("opencode-pty") || lower.contains(" daemon") { return false }
        return true
    }

    private static func workingDirectory(of pid: pid_t) -> String? {
        let output = run("/usr/sbin/lsof", ["-a", "-p", String(pid), "-d", "cwd", "-Fn"])
        for line in output.split(separator: "\n") where line.hasPrefix("n") {
            let path = String(line.dropFirst())
            if !path.isEmpty { return path }
        }
        return nil
    }

    private static func parentPID(of pid: pid_t) -> pid_t {
        let output = run("/bin/ps", ["-o", "ppid=", "-p", String(pid)])
        return pid_t(output.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    private static func normalized(_ path: String) -> String {
        URL(fileURLWithPath: path)
            .resolvingSymlinksInPath()
            .standardizedFileURL
            .path
            .lowercased()
    }

    private static func run(_ executable: String, _ arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }

    private static func selectTerminalTab(tty: String) -> Bool {
        let safe = tty.replacingOccurrences(of: "\"", with: "")
        let script = """
        tell application "Terminal"
            repeat with w in windows
                repeat with t in tabs of w
                    if tty of t is "\(safe)" then
                        set selected tab of w to t
                        set index of w to 1
                        activate
                        return true
                    end if
                end repeat
            end repeat
            return false
        end tell
        """
        return runAppleScript(script)
    }

    private static func selectITermTab(tty: String) -> Bool {
        let safe = tty.replacingOccurrences(of: "\"", with: "")
        let script = """
        tell application "iTerm2"
            repeat with w in windows
                repeat with t in tabs of w
                    repeat with s in sessions of t
                        if tty of s is "\(safe)" then
                            select s
                            set index of w to 1
                            activate
                            return true
                        end if
                    end repeat
                end repeat
            end repeat
            return false
        end tell
        """
        return runAppleScript(script)
    }

    private static func runAppleScript(_ source: String) -> Bool {
        guard let script = NSAppleScript(source: source) else { return false }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            NSLog("Mandalina Zili AppleScript: %@", error)
            return false
        }
        return result.booleanValue
    }
}
