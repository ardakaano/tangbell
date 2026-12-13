import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.0.0"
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
                Text("Mandalina Zili")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                Text("OpenCode ve Claude Code oturumlarını menü çubuğundan izler.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text("Sürüm \(version) · yerel yardımcı")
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
                    Text(model.bridgeOK ? "Yerel köprü çalışıyor" : "Yerel köprü bağlı değil")
                        .font(.system(size: 13, weight: .medium))
                    Text(model.bridgeSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Spacer()
                Button("Yeniden başlat") { model.onRestartBridge?() }
                    .controlSize(.small)
            }
            Text("\(model.sessionCount) oturum izleniyor · \(model.waitingCount) onay bekliyor")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var generalCard: some View {
        Card(title: "Genel") {
            Toggle("Bildirim sesi", isOn: $model.soundEnabled)
                .toggleStyle(.switch)
            Toggle("Menü çubuğunda animasyon", isOn: $model.iconAnimationEnabled)
                .toggleStyle(.switch)
            Toggle("Girişte otomatik başlat", isOn: $model.launchAtLogin)
                .toggleStyle(.switch)
            if let launchError = model.launchError {
                Text("Giriş öğesi ayarlanamadı: \(launchError)")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            if model.notificationsDenied {
                Text("Bildirim izni kapalı. macOS bildirimleri görünmez; aşağıdaki ayarlardan izin verebilirsin.")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button("Test bildirimi gönder") { model.onTestNotification?() }
                Button("Bildirim ayarları…") { model.onOpenNotificationSettings?() }
            }
            .padding(.top, 2)
        }
    }

    private var integrationCard: some View {
        Card(title: "Entegrasyonlar") {
            IntegrationRow(
                title: "OpenCode eklentisi",
                detail: "~/.config/opencode/plugins/mandalina-zili",
                status: model.openCodeStatus,
                actionTitle: model.openCodeStatus == .outdated ? "Güncelle" : "Kur",
                removeTitle: "Kaldır",
                install: { model.onInstallOpenCode?() },
                remove: { model.onRemoveOpenCode?() }
            )
            Divider()
            IntegrationRow(
                title: "Claude Code hook'ları",
                detail: "~/.claude/settings.json · otomatik yedeklenir",
                status: model.claudeStatus,
                actionTitle: "Kur",
                removeTitle: "Kaldır",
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
            Text("Yalnızca 127.0.0.1:8779 üzerinde çalışır. Prompt, kod veya dosya içeriği gönderilmez; veri bu Mac'ten çıkmaz.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("Mandalina Zili \(version)")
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
