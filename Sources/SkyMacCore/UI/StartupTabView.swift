import SwiftUI

public struct StartupTabView: View {
    @ObservedObject var startup: StartupManager
    @ObservedObject var launchAtLogin: LaunchAtLoginManager

    public init(startup: StartupManager, launchAtLogin: LaunchAtLoginManager) {
        self.startup = startup
        self.launchAtLogin = launchAtLogin
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                // SkyMyMac Launch at Login
                HStack {
                    Image(systemName: "bolt.shield.fill")
                        .foregroundColor(Tone.good)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Khởi động SkyMyMac cùng macOS", "Launch SkyMyMac at Login"))
                            .font(.system(size: FS.body, weight: .semibold))
                        Text("SMAppService")
                            .font(.system(size: FS.caption))
                            .foregroundColor(Tone.muted)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { launchAtLogin.isEnabled },
                        set: { launchAtLogin.setEnabled($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
                .padding(10)
                .cardBackground()

                // LaunchAgents Manager (grouped with Parent App Name & Icon)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "list.bullet.rectangle")
                            .foregroundColor(Tone.accent)
                        Text(tr("App chạy nền & Khởi động cùng Mac", "Startup & Background Apps"))
                            .font(.system(size: FS.title, weight: .semibold))
                        Spacer()
                        Button(startup.isScanning ? tr("Đang quét...", "Scanning...") : tr("Quét", "Scan")) {
                            startup.scanAgents()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .disabled(startup.isScanning)
                    }

                    if let msg = startup.statusMessage {
                        Text(msg)
                            .font(.system(size: FS.caption))
                            .foregroundColor(Tone.good)
                    }

                    if startup.agents.isEmpty {
                        Text(tr("Bấm Quét để liệt kê các ứng dụng & tiến trình khởi động cùng Mac.", "Click Scan to list startup apps and agents."))
                            .font(.system(size: FS.caption))
                            .foregroundColor(Tone.muted)
                    } else {
                        ForEach(startup.agents) { agent in
                            HStack(spacing: 8) {
                                if let appURL = agent.appURL {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                                        .resizable()
                                        .frame(width: 24, height: 24)
                                } else {
                                    Image(systemName: "gearshape.2")
                                        .font(.system(size: 16))
                                        .foregroundColor(Tone.muted)
                                        .frame(width: 24, height: 24)
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(agent.appName)
                                        .font(.system(size: FS.body, weight: .semibold))
                                        .lineLimit(1)
                                    Text((agent.isUserAgent ? "User" : "System") + " • " + agent.label)
                                        .font(.system(size: FS.caption))
                                        .foregroundColor(Tone.muted)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button(action: { NSWorkspace.shared.activateFileViewerSelecting([agent.url]) }) {
                                    Image(systemName: "folder")
                                        .font(.system(size: FS.caption))
                                }
                                .buttonStyle(.plain)
                                .foregroundColor(Tone.muted)

                                if agent.isUserAgent {
                                    Toggle("", isOn: Binding(
                                        get: { agent.isEnabled },
                                        set: { _ in startup.toggleUserAgent(agent) }
                                    ))
                                    .labelsHidden()
                                    .toggleStyle(.switch)
                                    .controlSize(.mini)

                                    Button(action: { startup.moveToTrash(agent) }) {
                                        Image(systemName: "trash")
                                            .font(.system(size: FS.caption))
                                            .foregroundColor(Tone.bad)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 3)
                            Divider()
                        }
                    }
                }
                .padding(10)
                .cardBackground()
            }
            .padding(10)
        }
        .onAppear {
            if startup.agents.isEmpty {
                startup.scanAgents()
            }
        }
    }
}
