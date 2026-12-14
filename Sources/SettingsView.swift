import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.0.1"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            bridgeCard
            generalCard
            integrationCard
            if let message = model.message {
                banner(message)
            }
            footer
        }
        .padding(22)
        .frame(width: 500)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { model.refresh() }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                .resizable()
                .interpolation(.high)
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text("Tangbell")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                Text(L("Tracks OpenCode and Claude Code sessions from the menu bar."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text(String(format: L("Version %@ · local helper"), version))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
    }

    private var bridgeCard: some View {
        Card(title: "Durum") {
            HStack(alignment: .top, spacing: 10) {
                Circle()
                    .fill(model.bridgeOK ? Color.green : Color.orange)
                    .frame(width: 9, height: 9)
                    .padding(.top, 5)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.bridgeOK ? L("Local bridge is running") : L("Local bridge is not connected"))
                        .font(.system(size: 13, weight: .medium))
                    Text(model.bridgeSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Spacer()
                Button(L("Restart")) { model.onRestartBridge?() }
                    .controlSize(.small)
            }
            Text("\(model.sessionCount) oturum izleniyor · \(model.waitingCount) onay bekliyor")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var generalCard: some View {
        Card(title: "Genel") {
            Toggle(L("Notification sound"), isOn: $model.soundEnabled)
                .toggleStyle(.switch)
            Toggle(L("Menu bar animation"), isOn: $model.iconAnimationEnabled)
                .toggleStyle(.switch)
            Toggle(L("Launch at login"), isOn: $model.launchAtLogin)
                .toggleStyle(.switch)
            if let launchError = model.launchError {
                Text(String(format: L("Could not set the login item: %@"), launchError))
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            if model.notificationsDenied {
                Text(L("Notification permission is off. macOS notifications stay hidden; allow them in the settings below."))
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button(L("Send test notification")) { model.onTestNotification?() }
                Button(L("Notification settings…")) { model.onOpenNotificationSettings?() }
            }
            .padding(.top, 2)
        }
    }

    private var integrationCard: some View {
        Card(title: "Entegrasyonlar") {
            IntegrationRow(
                title: L("OpenCode plugin"),
                detail: "~/.config/opencode/plugins/tangbell",
                status: model.openCodeStatus,
                actionTitle: model.openCodeStatus == .outdated ? L("Update") : L("Install"),
                removeTitle: L("Remove"),
                install: { model.onInstallOpenCode?() },
                remove: { model.onRemoveOpenCode?() }
            )
            Divider()
            IntegrationRow(
                title: L("Claude Code hooks"),
                detail: "~/.claude/settings.json · otomatik yedeklenir",
                status: model.claudeStatus,
                actionTitle: L("Install"),
                removeTitle: L("Remove"),
                install: { model.onInstallClaude?() },
                remove: { model.onRemoveClaude?() }
            )
        }
    }

    private func banner(_ message: String) -> some View {
        Text(message)
            .font(.callout)
            .foregroundStyle(Color.primary)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.accentColor.opacity(0.10))
            )
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            Text(L("Runs on 127.0.0.1:8779 only. No prompts, code, or file contents are sent; data never leaves this Mac."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("Tangbell \(version)")
                Spacer()
                Text("macOS 13+")
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)
        }
    }
}

private struct IntegrationRow: View {
    let title: String
    let detail: String
    let status: IntegrationStatus
    let actionTitle: String
    let removeTitle: String
    let install: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(status.title)
                    .font(.caption)
                    .foregroundStyle(statusColor)
            }
            Spacer()
            if status.needsAction {
                Button(actionTitle, action: install)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            } else {
                Button(removeTitle, action: remove)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }

    private var statusColor: Color {
        switch status {
        case .installed: return .green
        case .missing: return .secondary
        case .outdated, .partial: return .orange
        case .conflict, .error: return .red
        }
    }
}

private struct Card<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07))
        )
    }
}
