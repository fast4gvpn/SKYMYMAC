import SwiftUI

public struct HeaderBar: View {
    @ObservedObject var caffeinate: CaffeinateManager
    @ObservedObject var language: LanguageManager
    @ObservedObject var vietnameseInput: VietnameseInputManager = .shared
    @ObservedObject var audio: AudioDeviceManager = .shared
    @ObservedObject var airpods: AirPodsManager = .shared
    @ObservedObject var dropShelf: DropShelfManager = .shared
    @ObservedObject var updater: AppUpdaterManager = .shared
    @ObservedObject var theme: AppThemeManager = .shared
    @State private var hoveredHint: String? = nil

    public init(caffeinate: CaffeinateManager, language: LanguageManager) {
        self.caffeinate = caffeinate
        self.language = language
    }

    private var versionButtonLabel: String {
        switch updater.state {
        case .checking:
            return tr("Đang kiểm tra...", "Checking...")
        case .upToDate:
            return "v\(updater.currentVersion) ✓"
        case .available(let ver, _):
            return "⬆ v\(ver)"
        case .downloading:
            return tr("Đang tải...", "Downloading...")
        case .installing:
            return tr("Đang cài...", "Installing...")
        case .failed:
            return "v\(updater.currentVersion) !"
        case .idle:
            return "v\(updater.currentVersion)"
        }
    }

    public var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4.5) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [theme.colorTheme.color, theme.colorTheme.gradientEnd],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 22, height: 22)
                        .shadow(color: theme.colorTheme.color.opacity(0.42), radius: 4, y: 1)
                    Image(systemName: "sparkles.rectangle.stack.fill")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(.white)
                }

                VStack(alignment: .leading, spacing: 0) {
                    Text("SkyMyMac")
                        .font(.system(size: FS.subhead, weight: .bold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    Menu {
                        Toggle(isOn: $updater.isAutoUpdateEnabled) {
                            Text(tr("Tự động cập nhật từ GitHub", "Auto-Update from GitHub"))
                        }

                        Button {
                            updater.checkAndInstallIfAvailable()
                        } label: {
                            Label(
                                updater.hasUpdateAvailable
                                    ? tr("Tải & Cập nhật bản mới ngay", "Download & Install Update Now")
                                    : tr("Kiểm tra bản cập nhật ngay", "Check for Updates Now"),
                                systemImage: "arrow.down.circle"
                            )
                        }

                        Button {
                            updater.forceReinstallLatestFromGitHub()
                        } label: {
                            Label(tr("Cài đặt lại từ GitHub Release", "Reinstall Latest Release"), systemImage: "arrow.clockwise")
                        }

                        Divider()

                        Button {
                            NSWorkspace.shared.open(AppUpdaterManager.releasesWebURL)
                        } label: {
                            Label(tr("Mở trang GitHub (fast4gvpn/SKYMYMAC)", "Open GitHub Releases"), systemImage: "safari")
                        }
                    } label: {
                        Text(versionButtonLabel)
                            .font(.system(size: 9.5, weight: updater.hasUpdateAvailable ? .bold : .medium, design: .monospaced))
                            .foregroundColor(updater.hasUpdateAvailable ? Tone.warn : Tone.muted)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(
                        {
                            if case .failed(let msg) = updater.state {
                                return tr("Lỗi cập nhật: \(msg)", "Update failed: \(msg)")
                            }
                            return tr("Bấm để tuỳ chỉnh Tự động cập nhật từ GitHub", "Click for GitHub Auto-Update options")
                        }()
                    )
                    .onHover {
                        hoveredHint = $0
                            ? tr("Phiên bản v\(updater.currentVersion) • Bấm để bật/tắt Tự động cập nhật GitHub", "Version v\(updater.currentVersion) • Click for GitHub Auto-Update")
                            : nil
                    }
                }

                Button(action: { language.toggleLanguage() }) {
                    HStack(spacing: 2) {
                        Image(systemName: "globe")
                            .font(.system(size: 9))
                        Text(language.currentLanguage.code.uppercased())
                            .font(.system(size: 9.5, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
                    .foregroundColor(Tone.muted)
                    .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.plain)
                .help(tr("Đổi ngôn ngữ giao diện (VI / EN)", "Switch UI language (VI / EN)"))
                .onHover { hoveredHint = $0 ? tr("Đổi ngôn ngữ giao diện (VI / EN)", "Switch UI language (VI / EN)") : nil }

                Menu {
                    Section(tr("Hiệu ứng giao diện", "Visual Performance")) {
                        Toggle(isOn: $theme.reduceEffectsMode) {
                            Text(tr("Tắt hiệu ứng (Chế độ Siêu Mượt)", "Reduce Effects (Ultra-Fast Mode)"))
                        }
                    }
                    Section(tr("Màu chủ đạo (Theme)", "Accent Color Theme")) {
                        ForEach(AppColorTheme.allCases) { item in
                            Button {
                                theme.colorTheme = item
                            } label: {
                                Text((theme.colorTheme == item ? "✓ " : "   ") + item.displayName)
                            }
                        }
                    }
                    Section(tr("Chế độ Sáng / Tối", "Appearance")) {
                        ForEach(AppAppearanceMode.allCases) { mode in
                            Button {
                                theme.appearanceMode = mode
                            } label: {
                                Text((theme.appearanceMode == mode ? "✓ " : "   ") + mode.displayName)
                            }
                        }
                    }
                    Section(tr("Biểu tượng ứng dụng (Icon App)", "Custom App Icon")) {
                        ForEach(AppIconStyle.allCases) { style in
                            Button {
                                theme.iconStyle = style
                            } label: {
                                Text((theme.iconStyle == style ? "✓ " : "   ") + style.displayName)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "paintpalette.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [theme.colorTheme.color, theme.colorTheme.gradientEnd],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .padding(4)
                        .background(Circle().fill(theme.colorTheme.color.opacity(0.14)))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(tr("Tuỳ biến màu giao diện, Sáng/Tối, Tắt hiệu ứng & Icon App", "Customize App Theme, Dark/Light, Reduce Effects & App Icon"))
                .onHover { hoveredHint = $0 ? tr("Tuỳ biến màu sắc, giao diện & Icon App", "Customize Theme & App Icon") : nil }

                // 1-Click Reduce Effects (Classic Ultra-Fast Mode) Toggle
                Button(action: { theme.reduceEffectsMode.toggle() }) {
                    Image(systemName: theme.reduceEffectsMode ? "bolt.fill" : "sparkles")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(theme.reduceEffectsMode ? Tone.warn : Tone.accent)
                        .padding(4)
                        .background(Circle().fill((theme.reduceEffectsMode ? Tone.warn : Tone.accent).opacity(0.14)))
                }
                .buttonStyle(.plain)
                .help(theme.reduceEffectsMode
                    ? tr("Đang bật Chế độ Siêu Mượt (Tắt hiệu ứng) — bấm để bật lại hiệu ứng", "Ultra-Fast Mode ON (Effects Off) — click to re-enable effects")
                    : tr("Đang bật Hiệu ứng đẹp — bấm để tắt hiệu ứng về chế độ siêu mượt", "Visual Effects ON — click to switch to Ultra-Fast Mode"))
                .onHover { hoveredHint = $0
                    ? (theme.reduceEffectsMode
                        ? tr("Chế độ Siêu Mượt (đã tắt hiệu ứng) — bấm để bật lại", "Ultra-Fast Mode ON — click to restore visual effects")
                        : tr("Bấm để tắt hiệu ứng (chế độ tối giản siêu mượt như bản cũ)", "Click to turn off visual effects for classic snappy mode"))
                    : nil
                }

                Spacer(minLength: 2)

                // Vietnamese Input Live Status Pill
                Button(action: { vietnameseInput.toggleEnabled() }) {
                    Text(vietnameseInput.isEnabled ? "Gõ VI" : "Gõ EN")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 3)
                        .background(
                            Capsule().fill(vietnameseInput.isEnabled ? Tone.good.opacity(0.18) : Color.primary.opacity(0.06))
                        )
                        .foregroundColor(vietnameseInput.isEnabled ? Tone.good : Tone.muted)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.plain)
                .help(tr("Bật/Tắt bộ gõ Tiếng Việt (⌃Space)", "Toggle Vietnamese Input (⌃Space)"))
                .onHover { hoveredHint = $0 ? tr("Bộ gõ Tiếng Việt: Bật/Tắt nhanh (⌃Space)", "Vietnamese Input: Quick Toggle (⌃Space)") : nil }

                // Drop Shelf Quick Toggle
                Button(action: { dropShelf.toggleShelf() }) {
                    HStack(spacing: 3) {
                        Image(systemName: dropShelf.items.isEmpty ? "tray.and.arrow.down" : "tray.and.arrow.down.fill")
                            .font(.system(size: 11))
                        if !dropShelf.items.isEmpty {
                            Text("\(dropShelf.items.count)")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(
                        Capsule().fill(dropShelf.isVisible || !dropShelf.items.isEmpty ? Tone.accent.opacity(0.18) : Color.primary.opacity(0.06))
                    )
                    .foregroundColor(dropShelf.isVisible || !dropShelf.items.isEmpty ? Tone.accent : Tone.muted)
                }
                .buttonStyle(.plain)
                .help(tr("Mở Khay kéo-thả tệp tạm (⌃⇧D)", "Toggle Drop Shelf (⌃⇧D)"))
                .onHover { hoveredHint = $0 ? tr("Khay kéo-thả tệp tạm (⌃⇧D)", "Floating Drop Shelf (⌃⇧D)") : nil }

                // Live AirPods Quick Pill (appears automatically whenever AirPods / Bluetooth Headset connects)
                if airpods.hasConnectedAirPods {
                    Menu {
                        Text("🎧 \(airpods.deviceName)")
                        if let l = airpods.leftBattery, let r = airpods.rightBattery {
                            Text("Pin: L \(l)% • R \(r)%" + (airpods.caseBattery.map { " • Hộp \($0)%" } ?? ""))
                        }

                        Divider()

                        ForEach(AirPodsAudioChannelMode.allCases) { chMode in
                            Toggle(isOn: Binding(
                                get: { airpods.audioChannelMode == chMode },
                                set: { if $0 { airpods.setAudioChannelMode(chMode) } }
                            )) {
                                Text(chMode.title)
                            }
                        }

                        Divider()

                        ForEach(airpods.supportedModes) { mode in
                            Toggle(isOn: Binding(
                                get: { (airpods.currentMode ?? airpods.preferredMode) == mode },
                                set: { if $0 { airpods.selectMode(mode) } }
                            )) {
                                Text(tr("Chế độ: \(mode.title)", "Mode: \(mode.title)"))
                            }
                        }

                        Divider()

                        Button {
                            DisplayManager.shared.selectedMainTab = 1
                            DisplayManager.shared.selectedSystemSection = 2
                        } label: {
                            Label(tr("Mở bảng điều khiển AirPods chi tiết...", "Open Full AirPods Controls..."), systemImage: "slider.horizontal.3")
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "airpodspro")
                                .font(.system(size: 11, weight: .semibold))
                            if airpods.audioChannelMode == .muteLeft {
                                Text("R")
                                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            } else if airpods.audioChannelMode == .muteRight {
                                Text("L")
                                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(airpods.audioChannelMode == .both ? Tone.accent.opacity(0.20) : Tone.warn.opacity(0.24))
                        )
                        .foregroundColor(airpods.audioChannelMode == .both ? Tone.accent : Tone.warn)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(tr("\(airpods.deviceName) đang kết nối — Bấm để ngắt âm 1 tai / chỉnh Chống ồn", "\(airpods.deviceName) connected — Click for AirPods quick controls"))
                    .onHover {
                        hoveredHint = $0
                            ? tr("🎧 \(airpods.deviceName): Bấm để ngắt âm 1 bên tai hoặc đổi Chống ồn", "🎧 \(airpods.deviceName): Single-ear mute & ANC controls")
                            : nil
                    }
                }

                // Global Mic Mute Quick Pill
                Button(action: { audio.toggleMicMute() }) {
                    Image(systemName: audio.isMicMuted ? "mic.slash.fill" : "mic.fill")
                        .font(.system(size: 11))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(audio.isMicMuted ? Tone.bad.opacity(0.22) : Color.primary.opacity(0.06))
                        )
                        .foregroundColor(audio.isMicMuted ? Tone.bad : Tone.muted)
                }
                .buttonStyle(.plain)
                .help(audio.isMicMuted ? tr("Micro đang TẮT — Bấm để bật (⌃⇧M)", "Mic is MUTED — Click to unmute (⌃⇧M)") : tr("Tắt/Bật nhanh Micro (⌃⇧M)", "Mute/Unmute Mic (⌃⇧M)"))
                .onHover { hoveredHint = $0 ? (audio.isMicMuted ? tr("Micro đang TẮT — Bấm để bật (⌃⇧M)", "Mic MUTED — Click to unmute (⌃⇧M)") : tr("Tắt/Bật nhanh Micro toàn cục (⌃⇧M)", "Global Mic Mute Toggle (⌃⇧M)")) : nil }

                Button(action: { caffeinate.toggle() }) {
                    HStack(spacing: 4) {
                        Image(systemName: caffeinate.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                            .font(.system(size: FS.label))
                        if caffeinate.isActive && !caffeinate.remainingFormatted.isEmpty {
                            Text(caffeinate.remainingFormatted)
                                .font(.system(size: FS.caption, weight: .semibold, design: .monospaced))
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(
                        Capsule().fill(caffeinate.isActive ? Tone.warn.opacity(0.18) : Color.primary.opacity(0.06))
                    )
                    .foregroundColor(caffeinate.isActive ? Tone.warn : Tone.muted)
                }
                .buttonStyle(.plain)
                .help(tr("Chống ngủ màn hình (Caffeinate)", "Keep screen awake (Caffeinate)"))
                .onHover { hoveredHint = $0 ? tr("Chống ngủ màn hình (Caffeinate)", "Keep screen awake (Caffeinate)") : nil }
            }

            if let hint = hoveredHint {
                HStack(spacing: 4) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 9))
                        .foregroundColor(Tone.accent)
                    Text(hint)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(Tone.accent)
                    Spacer()
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 4).fill(Tone.accent.opacity(0.1)))
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }
}

public struct TopTabBar: View {
    @Binding var selectedTab: Int
    @Namespace private var tabNS
    @State private var hoveredTab: Int? = nil

    public init(selectedTab: Binding<Int>) {
        self._selectedTab = selectedTab
    }

    private var tabs: [(id: Int, icon: String, title: String)] {
        [
            (0, "display", tr("Màn hình", "Display")),
            (1, "cpu", tr("Hệ thống", "System")),
            (2, "keyboard", tr("Tiện ích", "Tools")),
            (3, "bolt.shield", tr("Khởi động", "Startup")),
            (4, "sparkles", tr("Dọn dẹp", "Cleaner"))
        ]
    }

    public var body: some View {
        let minimal = AppThemeManager.shared.reduceEffectsMode
        HStack(spacing: 4) {
            ForEach(tabs, id: \.id) { tab in
                let isSelected = selectedTab == tab.id
                Button(action: {
                    if minimal {
                        selectedTab = tab.id
                    } else {
                        withAnimation(.easeOut(duration: 0.20)) {
                            selectedTab = tab.id
                        }
                    }
                }) {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon)
                            .font(.system(size: FS.body, weight: isSelected ? .bold : .medium))
                        Text(tab.title)
                            .font(.system(size: FS.caption, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: Rad.sm + 2, style: .continuous)
                                .fill(
                                    minimal
                                        ? AnyShapeStyle(Tone.accent.opacity(0.16))
                                        : AnyShapeStyle(LinearGradient(
                                            colors: [Tone.accent.opacity(0.24), Tone.gradientEnd.opacity(0.14)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ))
                                )
                                .overlay {
                                    if !minimal {
                                        RoundedRectangle(cornerRadius: Rad.sm + 2, style: .continuous)
                                            .stroke(Tone.accent.opacity(0.45), lineWidth: 0.9)
                                    }
                                }
                                .matchedGeometryEffect(id: "mainActiveTabPill", in: tabNS)
                        }
                    }
                    .foregroundColor(isSelected ? Tone.accent : Tone.muted)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 10)
        .padding(.bottom, 7)
    }
}

public struct PermissionsCard: View {
    @ObservedObject var permissions: PermissionsManager

    public init(permissions: PermissionsManager) {
        self.permissions = permissions
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: { permissions.isExpanded.toggle() }) {
                HStack(spacing: 8) {
                    Image(systemName: permissions.allGranted ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                        .foregroundColor(permissions.allGranted ? Tone.good : Tone.warn)
                    Text(
                        permissions.allGranted
                            ? tr("Đầy đủ quyền hệ thống", "All permissions granted")
                            : tr("Thiếu \(permissions.missingCount) quyền hệ thống", "\(permissions.missingCount) permission(s) needed")
                    )
                    .font(.system(size: FS.label, weight: .semibold))
                    Spacer()
                    Image(systemName: permissions.isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                }
            }
            .buttonStyle(.plain)

            if permissions.isExpanded {
                Divider()
                ForEach(permissions.items) { item in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: item.isGranted ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundColor(item.isGranted ? Tone.good : Tone.bad)
                            .font(.system(size: FS.body))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .font(.system(size: FS.label, weight: .semibold))
                            Text(item.reason)
                                .font(.system(size: FS.caption))
                                .foregroundColor(Tone.muted)
                        }
                        Spacer()
                        if !item.isGranted {
                            Button(item.id == "smc_helper" ? tr("Cài Helper", "Install") : tr("Cấp quyền", "Grant")) {
                                if item.id == "accessibility" {
                                    permissions.requestAccessibilityPrompt()
                                    permissions.openSettings(urlString: item.settingsURL)
                                } else if item.id == "screen_capture" {
                                    permissions.requestScreenCapturePrompt()
                                    permissions.openSettings(urlString: item.settingsURL)
                                } else if item.id == "smc_helper" {
                                    BatteryManager.shared.installHelper()
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                        }
                    }
                }
                HStack(spacing: 6) {
                    if !permissions.allGranted {
                        Button(tr("Cấp tất cả", "Grant All")) {
                            permissions.grantAllMissingPermissions()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                    }
                    Button(tr("Reset Trợ năng", "Reset AX")) {
                        AccessibilityRecovery.forceResetAndPrompt()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    Spacer()
                    Button(permissions.isProbing ? tr("Đang kiểm tra...", "Checking...") : tr("Quét lại quyền", "Re-check")) {
                        permissions.probeNow()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    Button(tr("Mở lại App", "Relaunch")) {
                        PermissionsManager.relaunchApp()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }

                Text(tr(
                    "💡 Ghi ổ NTFS trên máy mới: Dùng FUSE-T + NTFS-3G (cài 1 chạm ở tab Hệ thống → Hiệu năng), KHÔNG cần vào Recovery tắt bảo mật SIP.",
                    "💡 NTFS R/W on new Mac: Uses kextless FUSE-T + NTFS-3G (1-click install in System tab) — NO Recovery/SIP disabling needed."
                ))
                .font(.system(size: 10))
                .foregroundColor(Tone.muted)
            }
        }
        .padding(10)
        .cardBackground()
    }
}

public struct FooterView: View {
    public let isExpandedWindow: Bool
    public let onExpandWindow: (() -> Void)?
    @State private var isHoveringZalo = false
    @State private var copiedBugReportToast = false

    public init(isExpandedWindow: Bool = false, onExpandWindow: (() -> Void)? = nil) {
        self.isExpandedWindow = isExpandedWindow
        self.onExpandWindow = onExpandWindow
    }

    public var body: some View {
        HStack(spacing: 6) {
            Menu {
                Button {
                    AboutServicesWindowController.shared.showWindow()
                } label: {
                    Label(
                        tr("Giới thiệu & Tài khoản Bản quyền (Adobe, Drive, AI...)", "About & Official Subscriptions (Adobe, Drive, AI...)"),
                        systemImage: "sparkles"
                    )
                }

                Divider()

                Button {
                    SkyLogger.copyBugReportAndOpenZalo()
                    copiedBugReportToast = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
                        copiedBugReportToast = false
                    }
                } label: {
                    Label(
                        tr("Gửi báo lỗi / Góp ý qua Zalo (tự chép thông số)", "Report Bug via Zalo (auto-copy diagnostics)"),
                        systemImage: "ladybug.fill"
                    )
                }

                Button {
                    if let url = URL(string: "https://zalo.me/0868326832") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Label(tr("Liên hệ Zalo: 08 6832 6832", "Contact Zalo: 08 6832 6832"), systemImage: "message.fill")
                }

                Button {
                    if let url = URL(string: "https://zalo.me/g/ds7ajncilihx3uzd1syg") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Label(tr("Box Zalo Hỗ Trợ Cộng Đồng", "Zalo Support Group"), systemImage: "person.3.fill")
                }
            } label: {
                HStack(spacing: 4) {
                    Text("© Doanh")
                        .font(.system(size: FS.caption, weight: .semibold))
                    Text("•")
                    Text(copiedBugReportToast ? tr("Đã chép lỗi!", "Copied!") : tr("Báo lỗi", "Support"))
                        .font(.system(size: FS.caption, weight: copiedBugReportToast ? .semibold : .regular))
                        .underline(isHoveringZalo)
                }
                .foregroundColor(copiedBugReportToast ? Tone.good : (isHoveringZalo ? Tone.accent : Tone.muted))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .onHover { isHoveringZalo = $0 }
            .help(tr("Bấm để báo lỗi qua Zalo 08 6832 6832 hoặc xem thông tin tác giả", "Click to report bugs via Zalo 08 6832 6832"))

            // Subtle, classy Option A Services Showcase Pill
            Button(action: {
                AboutServicesWindowController.shared.showWindow()
            }) {
                HStack(spacing: 3) {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 9))
                    Text(tr("Dịch vụ TK", "Services"))
                        .font(.system(size: FS.caption, weight: .semibold))
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    Capsule().fill(Tone.warn.opacity(0.16))
                )
                .overlay(
                    Capsule().stroke(Tone.warn.opacity(0.32), lineWidth: 0.8)
                )
                .foregroundColor(Tone.warn)
            }
            .buttonStyle(.plain)
            .help(tr("Tài khoản Bản quyền Adobe, Google Drive, ChatGPT — Bảo hành Full-time", "Official Adobe, Google Drive & ChatGPT Subscriptions"))

            Spacer()

            if !isExpandedWindow, let onExpandWindow {
                Button(action: onExpandWindow) {
                    Label(tr("Mở rộng", "Expand"), systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: FS.caption, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help(tr("Mở cửa sổ ứng dụng rộng hơn để tuỳ chỉnh chi tiết", "Open spacious standalone window"))
            }

            Button(action: { NSApp.terminate(nil) }) {
                Image(systemName: "power")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Tone.bad)
                    .frame(width: 24, height: 24)
                    .background(
                        Circle()
                            .fill(Tone.bad.opacity(0.14))
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(tr("Thoát SkyMyMac", "Quit SkyMyMac"))
        }
        .padding(.horizontal, isExpandedWindow ? 16 : 12)
        .padding(.top, 8)
        .padding(.bottom, isExpandedWindow ? 12 : 9)
    }
}
