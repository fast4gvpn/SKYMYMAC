import SwiftUI

public struct SystemTabView: View {
    @ObservedObject var monitor: SystemMonitorManager
    @ObservedObject var battery: BatteryManager
    @ObservedObject var fan: FanManager
    @ObservedObject var diskSpeed: DiskSpeedManager
    @ObservedObject var network: NetworkMonitorManager
    @ObservedObject var caffeinate: CaffeinateManager
    @ObservedObject var processMonitor: ProcessMonitorManager
    @ObservedObject var eyeCare: EyeCareManager
    @ObservedObject var airpods: AirPodsManager
    @ObservedObject var ntfs: NTFSManager = .shared
    @ObservedObject var audio: AudioDeviceManager = .shared
    @ObservedObject var backlight: KeyboardBacklightManager = .shared
    @ObservedObject var powerTimer: PowerTimerManager = .shared
    @ObservedObject var displayManager: DisplayManager = .shared

    public init(
        monitor: SystemMonitorManager,
        battery: BatteryManager,
        fan: FanManager,
        diskSpeed: DiskSpeedManager,
        network: NetworkMonitorManager,
        caffeinate: CaffeinateManager,
        processMonitor: ProcessMonitorManager,
        eyeCare: EyeCareManager,
        airpods: AirPodsManager
    ) {
        self.monitor = monitor
        self.battery = battery
        self.fan = fan
        self.diskSpeed = diskSpeed
        self.network = network
        self.caffeinate = caffeinate
        self.processMonitor = processMonitor
        self.eyeCare = eyeCare
        self.airpods = airpods
    }

    public var body: some View {
        VStack(spacing: 0) {
            UniformSegmentedBar(
                items: [
                    (0, tr("Hiệu năng", "Monitor")),
                    (1, tr("Pin & Quạt", "Power")),
                    (2, tr("Thiết bị", "Devices")),
                    (3, tr("Tác vụ (\(processMonitor.processes.count))", "Apps (\(processMonitor.processes.count))"))
                ],
                selection: $displayManager.selectedSystemSection
            )
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 4)

            switch displayManager.selectedSystemSection {
            case 0:
                performanceBody
            case 1:
                powerFanBody
            case 2:
                devicesTimerBody
            default:
                taskManagerBody
            }
        }
        .onAppear {
            processMonitor.setTaskViewActive(displayManager.selectedSystemSection == 3)
        }
        .onChange(of: displayManager.selectedSystemSection) { _, newValue in
            processMonitor.setTaskViewActive(newValue == 3)
        }
        .onDisappear {
            processMonitor.setTaskViewActive(false)
        }
    }

    private var performanceBody: some View {
        ScrollView {
            VStack(spacing: 10) {
                // Live Telemetry Card
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Image(systemName: "gauge.with.dots.needle.33percent")
                            .foregroundColor(Tone.accent)
                        Text(tr("Hiệu năng thời gian thực", "Real-Time Telemetry"))
                            .font(.system(size: FS.title, weight: .semibold))
                        Spacer()
                        if let temp = fan.cpuTempC {
                            Text("\(Int(temp.rounded()))°C")
                                .font(.system(size: FS.label, weight: .semibold, design: .monospaced))
                                .foregroundColor(temp >= 85 ? Tone.bad : (temp >= 65 ? Tone.warn : Tone.good))
                        }
                        Button(action: {
                            monitor.refreshNow()
                            fan.refreshTelemetry()
                        }) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: FS.label))
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(Tone.muted)
                    }

                    HStack(spacing: 8) {
                        MetricTile(
                            title: "CPU",
                            value: "\(Int(monitor.cpuUsagePercent.rounded()))%",
                            progress: monitor.cpuUsagePercent / 100.0,
                            color: monitor.cpuUsagePercent > 80 ? Tone.bad : Tone.accent
                        )
                        MetricTile(
                            title: "RAM",
                            value: "\(Int(monitor.ramUsagePercent.rounded()))%",
                            subtitle: String(format: "%.1f/%.0fG · C %.1fG", monitor.ramUsedGB, monitor.ramTotalGB, monitor.ramCachedGB),
                            progress: monitor.ramUsagePercent / 100.0,
                            color: monitor.ramUsagePercent > 85 ? Tone.warn : Tone.good
                        )
                        if monitor.hasGPU {
                            MetricTile(
                                title: "GPU",
                                value: "\(Int(monitor.gpuUsagePercent.rounded()))%",
                                progress: monitor.gpuUsagePercent / 100.0,
                                color: Tone.accent
                            )
                        }
                    }

                    Divider()

                    Toggle(tr("Hiện CPU & RAM trên Menu Bar", "Show CPU & RAM in Menu Bar"), isOn: $monitor.showCPURAMMenuBar)
                        .font(.system(size: FS.label))
                        .toggleStyle(.switch)
                        .controlSize(.small)

                    if monitor.showCPURAMMenuBar || (monitor.hasGPU && monitor.showGPUMenuBar) {
                        Toggle(tr("Dạng icon gọn trên Menu Bar", "Compact icon badge in Menu Bar"), isOn: $monitor.compactMenuBarMode)
                            .font(.system(size: FS.label))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }

                    if monitor.hasGPU {
                        Toggle(tr("Hiện GPU trên Menu Bar", "Show GPU in Menu Bar"), isOn: $monitor.showGPUMenuBar)
                            .font(.system(size: FS.label))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }

                    if monitor.cpuHistory.count >= 2 || monitor.powerHistory.count >= 2 {
                        HStack(spacing: 8) {
                            if monitor.cpuHistory.count >= 2 {
                                MiniSparkline(
                                    label: "CPU 60s",
                                    values: monitor.cpuHistory,
                                    maxScale: 100,
                                    color: Tone.accent
                                )
                            }
                            if monitor.powerHistory.count >= 2 {
                                MiniSparkline(
                                    label: String(format: "%.0fW 60s", battery.systemPowerWatts),
                                    values: monitor.powerHistory,
                                    maxScale: max(60, (monitor.powerHistory.max() ?? 60) * 1.1),
                                    color: Tone.warn
                                )
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                .padding(10)
                .cardBackground()

                // Network Speed & IP + Native Speedtest Card
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: "network")
                            .foregroundColor(Tone.accent)
                        Text(tr("Tốc độ Mạng & IP", "Network Speed & IP"))
                            .font(.system(size: FS.title, weight: .semibold))
                        Spacer()
                        Text(network.localIPAddress)
                            .font(.system(size: FS.caption, design: .monospaced))
                            .foregroundColor(Tone.muted)
                    }

                    HStack(spacing: 12) {
                        Label("↓ \(NetworkMonitorManager.formatRate(network.downloadBytesPerSec))/s", systemImage: "arrow.down.circle")
                            .font(.system(size: FS.label, weight: .semibold, design: .monospaced))
                            .foregroundColor(Tone.good)
                        Label("↑ \(NetworkMonitorManager.formatRate(network.uploadBytesPerSec))/s", systemImage: "arrow.up.circle")
                            .font(.system(size: FS.label, weight: .semibold, design: .monospaced))
                            .foregroundColor(Tone.accent)
                        Spacer()
                        Button(action: { network.runSpeedTest() }) {
                            HStack(spacing: 4) {
                                if network.isTestingSpeed {
                                    ProgressView()
                                        .controlSize(.mini)
                                        .scaleEffect(0.65)
                                } else {
                                    Image(systemName: "gauge.with.needle.fill")
                                        .font(.system(size: 10))
                                }
                                Text(network.isTestingSpeed ? tr("Đang đo...", "Testing...") : "Speedtest")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .disabled(network.isTestingSpeed)
                    }

                    if let dl = network.lastDownloadMbps, let ul = network.lastUploadMbps {
                        HStack(spacing: 8) {
                            Text(String(format: "↓ %.1f Mbps", dl))
                                .foregroundColor(Tone.good)
                            Text(String(format: "↑ %.1f Mbps", ul))
                                .foregroundColor(Tone.accent)
                            if let ping = network.lastPingMs {
                                Text(String(format: "Ping %.0f ms", ping))
                                    .foregroundColor(Tone.muted)
                            }
                            Spacer()
                        }
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .padding(.vertical, 3)
                        .padding(.horizontal, 6)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.04)))
                    } else if let err = network.speedTestError {
                        Text(err)
                            .font(.system(size: 10))
                            .foregroundColor(Tone.bad)
                    }

                    Divider()
                        .opacity(0.4)

                    HStack(spacing: 6) {
                        Image(systemName: network.wifiSSID != nil ? "wifi" : "wifi.slash")
                            .font(.system(size: 11))
                            .foregroundColor(network.wifiSSID != nil ? Tone.good : Tone.muted)
                        Text(network.wifiSSID ?? tr("Chưa kết nối Wi-Fi", "No Wi-Fi connected"))
                            .font(.system(size: FS.label, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        if network.wifiSSID != nil {
                            Button(action: { network.fetchWifiPassword(reveal: false) }) {
                                HStack(spacing: 3) {
                                    if network.isLoadingWifiPassword {
                                        ProgressView()
                                            .controlSize(.mini)
                                            .scaleEffect(0.6)
                                    } else {
                                        Image(systemName: "key.fill")
                                            .font(.system(size: 9))
                                    }
                                    Text(tr("Copy Pass", "Copy Pass"))
                                        .font(.system(size: 10, weight: .semibold))
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .disabled(network.isLoadingWifiPassword)

                            Button(action: { network.fetchWifiPassword(reveal: true) }) {
                                Image(systemName: network.revealedWifiPassword != nil ? "eye.slash.fill" : "eye.fill")
                                    .font(.system(size: 10))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .disabled(network.isLoadingWifiPassword)
                            .help(network.revealedWifiPassword != nil ? tr("Ẩn mật khẩu", "Hide password") : tr("Hiện mật khẩu Wi-Fi", "Show Wi-Fi password"))
                        }
                    }

                    if let pass = network.revealedWifiPassword {
                        HStack(spacing: 6) {
                            Text(pass)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .textSelection(.enabled)
                                .lineLimit(1)
                            Spacer()
                            Button(tr("Chép", "Copy")) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(pass, forType: .string)
                                HUDToastManager.shared.show(icon: "wifi", title: tr("Đã copy mật khẩu Wi-Fi", "Copied Wi-Fi password"), tint: Tone.good)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(Tone.accent)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Tone.accent.opacity(0.10)))
                    } else if let wifiErr = network.wifiPasswordError {
                        Text(wifiErr)
                            .font(.system(size: 10))
                            .foregroundColor(Tone.warn)
                    }

                    Toggle(tr("Hiện tốc độ mạng trên Menu Bar", "Show network speed in Menu Bar"), isOn: $network.showInMenuBar)
                        .font(.system(size: FS.label))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                .padding(10)
                .cardBackground()

                // Disk Speed Card
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: "internaldrive")
                            .foregroundColor(Tone.accent)
                        Text(tr("Tốc độ đọc/ghi ổ đĩa", "Disk Transfer Speed"))
                            .font(.system(size: FS.title, weight: .semibold))
                        Spacer()
                        if diskSpeed.isEnabled {
                            Button(action: { diskSpeed.isExpanded.toggle() }) {
                                Image(systemName: diskSpeed.isExpanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: FS.caption, weight: .semibold))
                                    .foregroundColor(Tone.muted)
                                    .padding(4)
                            }
                            .buttonStyle(.plain)
                        }
                        Toggle("", isOn: $diskSpeed.isEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                    if diskSpeed.isEnabled {
                        HStack(spacing: 16) {
                            Label(String(format: "↓ %.1f MB/s", diskSpeed.readMBps), systemImage: "arrow.down.circle")
                                .font(.system(size: FS.label, weight: .semibold, design: .monospaced))
                                .foregroundColor(Tone.good)
                            Label(String(format: "↑ %.1f MB/s", diskSpeed.writeMBps), systemImage: "arrow.up.circle")
                                .font(.system(size: FS.label, weight: .semibold, design: .monospaced))
                                .foregroundColor(Tone.accent)
                            Spacer()
                            if !diskSpeed.drives.isEmpty {
                                Text("\(diskSpeed.drives.count) " + tr("ổ", "drives"))
                                    .font(.system(size: FS.caption))
                                    .foregroundColor(Tone.muted)
                            }
                        }

                        if diskSpeed.isExpanded && !diskSpeed.drives.isEmpty {
                            Divider()
                            if diskSpeed.drives.filter(\.canEject).count >= 2 {
                                HStack {
                                    Spacer()
                                    Button(action: { diskSpeed.ejectAllExternalDrives() }) {
                                        Label(tr("Tháo tất cả ổ rời", "Eject All External"), systemImage: "eject.fill")
                                            .font(.system(size: 10, weight: .semibold))
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                    .tint(Tone.warn)
                                    .disabled(diskSpeed.ejectingDriveID != nil)
                                }
                            }
                            VStack(spacing: 6) {
                                ForEach(diskSpeed.drives) { drive in
                                    HStack(spacing: 6) {
                                        Button(action: { diskSpeed.openDriveInFinder(drive) }) {
                                            HStack(spacing: 6) {
                                                Image(systemName: drive.isExternal ? "externaldrive.fill" : "internaldrive.fill")
                                                    .font(.system(size: 12))
                                                    .foregroundColor(drive.isExternal ? Tone.warn : Tone.muted)
                                                VStack(alignment: .leading, spacing: 1) {
                                                    HStack(spacing: 4) {
                                                        Text(drive.name)
                                                            .font(.system(size: FS.caption, weight: .semibold))
                                                            .lineLimit(1)
                                                        if drive.isExternal {
                                                            Text(tr("Rời", "Ext"))
                                                                .font(.system(size: 9, weight: .semibold))
                                                                .padding(.horizontal, 4)
                                                                .padding(.vertical, 1)
                                                                .background(Capsule().fill(Tone.warn.opacity(0.18)))
                                                                .foregroundColor(Tone.warn)
                                                        }
                                                        Image(systemName: "folder")
                                                            .font(.system(size: 9))
                                                            .foregroundColor(Tone.muted.opacity(0.75))
                                                    }
                                                    if let free = drive.freeGB, let total = drive.totalGB, total > 0 {
                                                        Text(String(format: "%.0fG " + tr("trống", "free") + " / %.0fG", free, total))
                                                            .font(.system(size: 9, design: .monospaced))
                                                            .foregroundColor(Tone.muted.opacity(0.85))
                                                    }
                                                }
                                            }
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .help(tr("Mở ổ \(drive.name) trong Finder", "Open \(drive.name) in Finder"))

                                        Spacer()
                                        Text(String(format: "↓%.1f ↑%.1fM", drive.readMBps, drive.writeMBps))
                                            .font(.system(size: FS.caption, design: .monospaced))
                                            .foregroundColor((drive.readMBps + drive.writeMBps) > 0.5 ? Tone.accent : Tone.muted)
                                        if drive.canEject {
                                            let isArmed = diskSpeed.armedForceEjectDriveID == drive.id
                                            Button(action: { diskSpeed.ejectDrive(drive) }) {
                                                Image(systemName: diskSpeed.ejectingDriveID == drive.id
                                                    ? "hourglass"
                                                    : (isArmed ? "exclamationmark.triangle.fill" : "eject.circle.fill"))
                                                    .font(.system(size: 16))
                                                    .foregroundColor(isArmed ? Tone.bad : Tone.warn)
                                                    .frame(width: 22, height: 22)
                                                    .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain)
                                            .disabled(diskSpeed.ejectingDriveID != nil)
                                            .help(tr("Tháo an toàn ổ \(drive.name) (có bảo vệ chống rút khi đang chép)", "Safely eject \(drive.name)"))
                                        }
                                    }
                                }
                                if let msg = diskSpeed.ejectMessage {
                                    Text(msg)
                                        .font(.system(size: 10))
                                        .foregroundColor(diskSpeed.ejectIsWarning ? Tone.warn : Tone.good)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                    }
                }
                .padding(10)
                .cardBackground()

                // Direct NTFS Read/Write Manager Card (Tuxera / FUSE-T / NTFS-3G)
                NTFSRWCardView(ntfs: ntfs)
            }
            .padding(10)
        }
    }

    private var powerFanBody: some View {
        ScrollView {
            VStack(spacing: 10) {
                // AlDente-style Battery Charge Limiter Card
                if battery.hasBattery {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: battery.isChargeBlocked ? "battery.75" : "battery.100.bolt")
                                .foregroundColor(battery.isChargeBlocked ? Tone.good : Tone.accent)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(tr("Khóa sạc pin (AlDente)", "Battery Charge Limiter"))
                                    .font(.system(size: FS.title, weight: .semibold))
                                Text(
                                    "\(battery.currentLevel)% • " +
                                    tr("Sức khoẻ", "Health") + " \(battery.healthPercent)% • " +
                                    "\(battery.cycleCount) " + tr("chu kỳ", "cycles")
                                )
                                .font(.system(size: FS.caption))
                                .foregroundColor(Tone.muted)
                            }
                            Spacer()
                            Toggle("", isOn: $battery.isChargeLimitEnabled)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                        }

                        if battery.isChargeLimitEnabled {
                            HStack {
                                Text(tr("Giới hạn sạc:", "Charge Limit:"))
                                    .font(.system(size: FS.label))
                                    .foregroundColor(Tone.muted)
                                Spacer()
                                Text("\(battery.chargeLimit)%")
                                    .font(.system(size: FS.label, weight: .bold, design: .monospaced))
                            }

                            Slider(
                                value: Binding(
                                    get: { Double(battery.chargeLimit) },
                                    set: { battery.chargeLimit = Int($0.rounded()) }
                                ),
                                in: 60...100,
                                step: 5
                            )
                            .controlSize(.small)

                            HStack(spacing: 6) {
                                ForEach([70, 80, 90], id: \.self) { preset in
                                    SelectableChipButton("\(preset)%", isSelected: battery.chargeLimit == preset) {
                                        battery.chargeLimit = preset
                                    }
                                }
                                Spacer()
                                SelectableChipButton(
                                    battery.isTopUpActive ? tr("Đang sạc đầy", "Topping Up") : tr("Sạc đầy 100%", "Top Up 100%"),
                                    isSelected: battery.isTopUpActive,
                                    activeColor: Tone.warn
                                ) {
                                    battery.toggleTopUp()
                                }
                            }

                            Toggle(
                                tr("Tự động xả pin khi vượt ngưỡng (AlDente)", "Auto-discharge when above limit"),
                                isOn: $battery.allowDischargeToLimit
                            )
                            .font(.system(size: FS.caption))
                            .toggleStyle(.switch)
                            .controlSize(.small)

                            if battery.isDischargingToLimit {
                                Text(tr("Đang tự động xả pin về \(battery.chargeLimit)% (ngắt adapter tạm thời).", "Auto-discharging battery toward \(battery.chargeLimit)% target."))
                                    .font(.system(size: FS.caption))
                                    .foregroundColor(Tone.warn)
                            } else if !battery.isTopUpActive && battery.currentLevel > battery.chargeLimit && battery.isPluggedIn {
                                Text(
                                    battery.allowDischargeToLimit
                                        ? tr("Pin hiện tại \(battery.currentLevel)% > \(battery.chargeLimit)% — sẽ tự động xả về \(battery.chargeLimit)%.", "Battery at \(battery.currentLevel)% > \(battery.chargeLimit)% — auto-discharging soon.")
                                        : tr("Pin hiện tại \(battery.currentLevel)% (đã ngắt sạc vào). Bật \"Tự động xả pin\" để tự hạ xuống \(battery.chargeLimit)%.", "Battery at \(battery.currentLevel)% (charging stopped). Enable \"Auto-discharge\" to drain to \(battery.chargeLimit)%.")
                                )
                                    .font(.system(size: FS.caption))
                                    .foregroundColor(Tone.muted)
                            }
                        }

                        // AlDente-style Live Power Flow & Significant Energy
                        PowerFlowCardSection(
                            battery: battery,
                            energyApps: processMonitor.significantEnergyApps
                        )

                        Toggle(
                            tr("Tự tối ưu khi dùng Pin (60Hz · sáng 55%)", "Auto Battery Saver (60Hz · 55% brightness)"),
                            isOn: $battery.autoPowerProfileEnabled
                        )
                        .font(.system(size: FS.caption))
                        .toggleStyle(.switch)
                        .controlSize(.small)

                        if !battery.isHelperInstalled {
                            HStack {
                                Text(tr("Cần cài SMC Helper để ngắt sạc phần cứng.", "Install SMC Helper for hardware charge lock."))
                                    .font(.system(size: FS.caption))
                                    .foregroundColor(Tone.warn)
                                Spacer()
                                Button(tr("Cài ngay", "Install")) {
                                    battery.installHelper()
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.mini)
                            }
                        } else if battery.needsHelperUpdate {
                            HStack {
                                Text(tr("Có bản Helper v\(PrivilegedHelper.requiredVersion) mới (tăng tốc NTFS USB 3.0 & sửa bảo mật, hiện tại: v\(battery.helperVersion)).", "Helper v\(PrivilegedHelper.requiredVersion) adds fast USB 3.0 NTFS DMA & security fixes (current: v\(battery.helperVersion))."))
                                    .font(.system(size: FS.caption))
                                    .foregroundColor(Tone.warn)
                                Spacer()
                                Button(tr("Cập nhật", "Update")) {
                                    battery.installHelper()
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.mini)
                            }
                        } else if let err = battery.lastError {
                            HStack {
                                Text(err)
                                    .font(.system(size: FS.caption))
                                    .foregroundColor(Tone.bad)
                                Spacer()
                                Button(tr("Cài lại Helper", "Update Helper")) {
                                    battery.installHelper()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                    }
                    .padding(10)
                    .cardBackground()
                }

                // Fan Control Card
                if fan.isAvailable {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "fanblades.fill")
                                .foregroundColor(fan.mode == .system ? Tone.muted : Tone.accent)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(tr("Điều khiển quạt (\(fan.fanCount) quạt)", "Fan Control (\(fan.fanCount) fan)"))
                                    .font(.system(size: FS.title, weight: .semibold))
                                Text("\(Int(fan.currentRPM.rounded())) RPM (\(Int(fan.minRPM))–\(Int(fan.maxRPM)))")
                                    .font(.system(size: FS.caption, design: .monospaced))
                                    .foregroundColor(Tone.muted)
                            }
                            Spacer()
                        }

                        HStack(spacing: 6) {
                            SelectableChipButton("System", isSelected: fan.mode == .system) { fan.setSystemMode() }
                            SelectableChipButton("Medium", isSelected: fan.mode == .medium) { fan.setMediumMode() }
                            SelectableChipButton("High", isSelected: fan.mode == .high) { fan.setHighMode() }
                            Spacer()
                            Text("\(Int(fan.sliderPercent.rounded()))%")
                                .font(.system(size: FS.label, weight: .semibold, design: .monospaced))
                        }

                        Slider(
                            value: Binding(
                                get: { fan.sliderPercent },
                                set: { fan.setManualPercent($0) }
                            ),
                            in: Double(max(10, fan.minPercent))...100
                        )
                        .controlSize(.small)

                        if let err = fan.errorMessage {
                            Text(err)
                                .font(.system(size: FS.caption))
                                .foregroundColor(Tone.bad)
                        }
                    }
                    .padding(10)
                    .cardBackground()
                }
            }
            .padding(10)
        }
    }

    private var devicesTimerBody: some View {
        ScrollView {
            VStack(spacing: 10) {
                // AirPods Mode, Anti-Jump & Single-Ear Audio Mute Card (shown ONLY when AirPods / BT headset is connected)
                if airpods.hasConnectedAirPods {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "airpodspro")
                                .foregroundColor(Tone.accent)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(airpods.deviceName)
                                    .font(.system(size: FS.title, weight: .semibold))
                                if airpods.leftBattery != nil || airpods.rightBattery != nil || airpods.caseBattery != nil {
                                    HStack(spacing: 6) {
                                        if let l = airpods.leftBattery { Text("L \(l)%") }
                                        if let r = airpods.rightBattery { Text("R \(r)%") }
                                        if let c = airpods.caseBattery { Text("Case \(c)%") }
                                    }
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(Tone.muted)
                                }
                            }
                            Spacer()
                            Button(action: { airpods.syncListeningModeFromSystem() }) {
                                Image(systemName: airpods.isSwitchingMode ? "hourglass" : "arrow.clockwise")
                                    .font(.system(size: 10))
                                    .foregroundColor(Tone.muted)
                            }
                            .buttonStyle(.plain)
                            .disabled(airpods.isSwitchingMode)
                            .help(tr("Đồng bộ chế độ nghe thực tế từ macOS", "Sync live listening mode from macOS"))

                            if let activeMode = airpods.currentMode {
                                Text(activeMode.title)
                                    .font(.system(size: 10, weight: .semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Tone.accent.opacity(0.18)))
                                    .foregroundColor(Tone.accent)
                            }
                        }

                        HStack(spacing: 5) {
                            ForEach(airpods.supportedModes) { mode in
                                SelectableChipButton(
                                    mode.title,
                                    isSelected: (airpods.currentMode ?? airpods.preferredMode) == mode
                                ) {
                                    airpods.selectMode(mode)
                                }
                                .disabled(airpods.isSwitchingMode)
                            }
                        }

                        Divider()

                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr("Ngắt âm 1 bên tai (vẫn giữ chống ồn / xuyên âm cả 2 tai):", "Single-Ear Audio Mute (keeps ANC active):"))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(Tone.muted)
                            HStack(spacing: 5) {
                                ForEach(AirPodsAudioChannelMode.allCases) { chMode in
                                    SelectableChipButton(
                                        chMode.title,
                                        isSelected: airpods.audioChannelMode == chMode,
                                        activeColor: chMode == .both ? Tone.accent : Tone.warn
                                    ) {
                                        airpods.setAudioChannelMode(chMode)
                                    }
                                }
                            }
                        }

                        Toggle(
                            tr("Khoá chế độ, chống tự nhảy sang Xuyên âm", "Lock mode (prevent auto-switching)"),
                            isOn: $airpods.lockModeEnabled
                        )
                        .font(.system(size: FS.caption))
                        .toggleStyle(.switch)
                        .controlSize(.small)

                        if let note = airpods.statusNote {
                            Text(note)
                                .font(.system(size: 10))
                                .foregroundColor(Tone.muted)
                        }
                    }
                    .padding(10)
                    .cardBackground()
                }

                // Quick Audio Output/Input Switcher & Global Mic Mute Card
                QuickAudioCardView(audio: audio)

                // Keyboard Backlight Brightness Card
                KeyboardBacklightCardView(backlight: backlight)

                // Power Sleep / Shutdown Countdown Timer Card
                PowerTimerCardView(powerTimer: powerTimer)

                // Caffeinate Keep-Awake Card
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "cup.and.saucer.fill")
                            .foregroundColor(caffeinate.isActive ? Tone.warn : Tone.muted)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr("Chống ngủ màn hình (Caffeinate)", "Keep Screen Awake (Caffeinate)"))
                                .font(.system(size: FS.title, weight: .semibold))
                            Text(
                                caffeinate.isActive
                                    ? tr("Đang bật • Còn lại: \(caffeinate.remainingFormatted)", "Active • Remaining: \(caffeinate.remainingFormatted)")
                                    : tr("Giữ màn hình luôn sáng khi tải file / render", "Prevent display sleep during downloads or renders")
                            )
                            .font(.system(size: FS.caption))
                            .foregroundColor(Tone.muted)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { caffeinate.isActive },
                            set: { $0 ? caffeinate.enable(duration: caffeinate.selectedDuration) : caffeinate.disable() }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }

                    HStack(spacing: 6) {
                        ForEach(CaffeinateDuration.allCases) { dur in
                            SelectableChipButton(dur.title, isSelected: caffeinate.selectedDuration == dur, activeColor: Tone.warn) {
                                caffeinate.setDuration(dur)
                            }
                        }
                    }

                    Divider()

                    Toggle(
                        tr("Tự giữ sáng khi render / tải nặng", "Smart auto-awake on heavy load"),
                        isOn: $caffeinate.smartAutoWakeEnabled
                    )
                    .font(.system(size: FS.caption))
                    .toggleStyle(.switch)
                    .controlSize(.small)

                    if caffeinate.isSmartHoldActive {
                        Text(tr("Đang tự động giữ sáng: \(caffeinate.smartReason)", "Smart awake active: \(caffeinate.smartReason)"))
                            .font(.system(size: 10))
                            .foregroundColor(Tone.warn)
                    }
                }
                .padding(10)
                .cardBackground()

                // 20-20-20 Eye Care Break Reminder Card
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "eye.fill")
                            .foregroundColor(eyeCare.isEnabled ? .cyan : Tone.muted)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr("Nhắc nghỉ mắt (20-20-20)", "Eye Break Reminder (20-20-20)"))
                                .font(.system(size: FS.title, weight: .semibold))
                            Text(
                                eyeCare.isEnabled
                                    ? (eyeCare.isOnBreak
                                        ? tr("Đang nghỉ mắt • Còn \(eyeCare.breakRemainingSeconds)s", "Resting • \(eyeCare.breakRemainingSeconds)s left")
                                        : (eyeCare.isPausedDueToIdle
                                            ? tr("Tạm dừng (đang không thao tác) • \(eyeCare.remainingFormatted)", "Paused (idle) • \(eyeCare.remainingFormatted)")
                                            : tr("Còn \(eyeCare.remainingFormatted) tới lần nghỉ 20s", "Next 20s break in \(eyeCare.remainingFormatted)")))
                                    : tr("Nhắc nhìn xa 20s định kỳ để đỡ mỏi mắt", "Remind every 20m to look away for 20s")
                            )
                            .font(.system(size: FS.caption))
                            .foregroundColor(Tone.muted)
                        }
                        Spacer()
                        Toggle("", isOn: $eyeCare.isEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }

                    HStack(spacing: 6) {
                        ForEach([15, 20, 30, 45], id: \.self) { mins in
                            SelectableChipButton("\(mins)p", isSelected: eyeCare.intervalMinutes == mins, activeColor: .cyan) {
                                eyeCare.intervalMinutes = mins
                            }
                        }
                        Spacer()
                        Button(tr("Nghỉ ngay", "Break Now")) {
                            eyeCare.triggerBreakNow()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
                .padding(10)
                .cardBackground()

                BluetoothBatteryCardView(btBattery: .shared)
            }
            .padding(10)
        }
    }

    private var taskManagerBody: some View {
        ScrollView {
            VStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 4) {
                        SelectableChipButton("RAM", isSelected: processMonitor.sortOrder == .memory) {
                            processMonitor.sortOrder = .memory
                        }
                        SelectableChipButton("Cache", isSelected: processMonitor.sortOrder == .cache) {
                            processMonitor.sortOrder = .cache
                        }
                        SelectableChipButton("CPU", isSelected: processMonitor.sortOrder == .cpu) {
                            processMonitor.sortOrder = .cpu
                        }
                        SelectableChipButton("GPU", isSelected: processMonitor.sortOrder == .gpu) {
                            processMonitor.sortOrder = .gpu
                        }
                        SelectableChipButton(tr("Điện W", "Power"), isSelected: processMonitor.sortOrder == .power) {
                            processMonitor.sortOrder = .power
                        }
                        Spacer()
                        Button(action: { processMonitor.refreshNow() }) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: FS.label))
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(Tone.muted)
                    }

                    HStack {
                        Text(tr("Cache RAM hệ thống:", "System RAM Cache:") + String(format: " %.1f GB", monitor.ramCachedGB))
                            .foregroundColor(Tone.muted)
                        Spacer()
                        Text(tr("Cache App:", "App Caches:") + " \(Self.formatCompactMB(processMonitor.totalAppCacheMB))")
                            .foregroundColor(Tone.accent)
                    }
                    .font(.system(size: FS.caption, design: .monospaced))
                }
                .padding(8)
                .cardBackground()

                VStack(spacing: 6) {
                    ForEach(processMonitor.processes) { proc in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                if let icon = proc.icon {
                                    Image(nsImage: icon)
                                        .resizable()
                                        .frame(width: 20, height: 20)
                                } else {
                                    Image(systemName: "app.fill")
                                        .font(.system(size: 16))
                                        .foregroundColor(Tone.muted)
                                        .frame(width: 20, height: 20)
                                }

                                Text(proc.name)
                                    .font(.system(size: FS.label, weight: .medium))
                                    .lineLimit(1)

                                if proc.isSelf {
                                    Text("App này")
                                        .font(.system(size: 9, weight: .semibold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Capsule().fill(Tone.accent.opacity(0.2)))
                                        .foregroundColor(Tone.accent)
                                }

                                Spacer()

                                if proc.cacheMB >= 0.5 && !proc.cacheURLs.isEmpty {
                                    Button(action: { processMonitor.clearCache(for: proc) }) {
                                        Image(systemName: "trash.circle")
                                            .font(.system(size: 12))
                                            .foregroundColor(Tone.muted)
                                    }
                                    .buttonStyle(.plain)
                                    .help(tr("Xoá bộ nhớ cache của app này", "Clear disk cache for this app"))
                                }

                                if !proc.isSelf {
                                    Button(tr("Tắt", "Quit")) {
                                        processMonitor.quitApp(pid: proc.id, force: false)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)

                                    Button(tr("Buộc", "Force")) {
                                        processMonitor.quitApp(pid: proc.id, force: true)
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(Tone.bad)
                                    .controlSize(.mini)
                                }
                            }

                            HStack(spacing: 7) {
                                Text("RAM \(Self.formatCompactMB(proc.memoryMB))")
                                    .foregroundColor(proc.memoryMB >= 1024 ? Tone.warn : Tone.muted)
                                Text("Cache \(Self.formatCompactMB(proc.cacheMB))")
                                    .foregroundColor(proc.cacheMB >= 300 ? Tone.accent : Tone.muted)
                                Text(String(format: "CPU %.1f%%", proc.cpuPercent))
                                    .foregroundColor(proc.cpuPercent >= 40 ? Tone.bad : Tone.muted)
                                Text(String(format: "GPU %.0f%%", proc.gpuPercent))
                                    .foregroundColor(proc.gpuPercent >= 15 ? Tone.accent : Tone.muted)
                                Text(String(format: "%.1fW", proc.powerWatts))
                                    .foregroundColor(proc.powerWatts >= 5.0 ? Tone.warn : Tone.muted)
                            }
                            .font(.system(size: 10, design: .monospaced))
                            .padding(.leading, 28)
                        }
                        .padding(.vertical, 3)

                        if proc.id != processMonitor.processes.last?.id {
                            Divider()
                        }
                    }
                }
                .padding(10)
                .cardBackground()
            }
            .padding(10)
        }
    }

    private static func formatCompactMB(_ mb: Double) -> String {
        if mb >= 1024 {
            return String(format: "%.1fG", mb / 1024.0)
        }
        return String(format: "%.0fM", mb)
    }
}

private struct PowerFlowCardSection: View {
    @ObservedObject var battery: BatteryManager
    let energyApps: [RunningProcessItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // 3-node Power Flow Diagram (Adapter -> System + Battery)
            HStack(spacing: 6) {
                VStack(spacing: 2) {
                    Image(systemName: battery.isPluggedIn ? "powerplug.fill" : "powerplug")
                        .font(.system(size: 12))
                        .foregroundColor(battery.isPluggedIn ? Tone.good : Tone.muted)
                    Text(battery.adapterRatedWatts > 0 ? "\(battery.adapterRatedWatts)W" : tr("Pin", "Bat"))
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundColor(Tone.muted)
                }
                .frame(width: 42, height: 38)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))

                VStack(spacing: 2) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        battery.isPluggedIn ? Tone.accent.opacity(0.28) : Color.primary.opacity(0.06),
                                        Tone.accent.opacity(0.12)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                        HStack(spacing: 6) {
                            Text(battery.isPluggedIn
                                 ? String(format: "%.1f W", battery.adapterInputWatts)
                                 : "0.0 W")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                            Image(systemName: "arrow.right")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(Tone.muted)
                            Text(String(format: "%.1f W", battery.systemPowerWatts))
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundColor(Tone.muted)
                        }
                    }
                    .frame(height: 24)

                    HStack(spacing: 4) {
                        Image(systemName: battery.batteryPowerWatts > 0.2 ? "battery.100.bolt" : "battery.75")
                            .font(.system(size: 10))
                            .foregroundColor(batteryFlowColor)
                        Text(batteryFlowLabel)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundColor(batteryFlowColor)
                    }
                }

                VStack(spacing: 2) {
                    Image(systemName: "laptopcomputer")
                        .font(.system(size: 12))
                        .foregroundColor(Tone.accent)
                    Text(String(format: "%.0fW", battery.systemPowerWatts))
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundColor(Tone.muted)
                }
                .frame(width: 42, height: 38)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
            }

            // Using Significant Energy list (like AlDente)
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Tiêu tốn nhiều điện năng", "Using Significant Energy"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Tone.muted)

                if energyApps.isEmpty {
                    Text(tr("Các ứng dụng đang hoạt động tiết kiệm điện", "No apps using significant energy"))
                        .font(.system(size: 10))
                        .foregroundColor(Tone.muted.opacity(0.8))
                } else {
                    ForEach(energyApps) { app in
                        HStack(spacing: 6) {
                            if let icon = app.icon {
                                Image(nsImage: icon)
                                    .resizable()
                                    .frame(width: 14, height: 14)
                            }
                            Text(app.name)
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                            Spacer()
                            if app.gpuPercent >= 1.0 {
                                Text(String(format: "GPU %.0f%%", app.gpuPercent))
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundColor(Tone.accent)
                            }
                            Text(String(format: "%.1f W", app.powerWatts))
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundColor(app.powerWatts >= 5.0 ? Tone.warn : Tone.muted)
                        }
                    }
                }
            }
            .padding(7)
            .background(
                RoundedRectangle(cornerRadius: Rad.sm, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )
        }
        .padding(.top, 2)
    }

    private var batteryFlowColor: Color {
        if battery.isDischargingToLimit || !battery.isPluggedIn {
            return Tone.warn
        }
        if battery.isChargeBlocked || !battery.isCharging {
            return battery.batteryPowerWatts < -1.0 ? Tone.warn : Tone.accent
        }
        return Tone.good
    }

    private var batteryFlowLabel: String {
        let w = battery.batteryPowerWatts
        if battery.isDischargingToLimit {
            return String(format: "%.2f W · ", -abs(w)) + tr("Đang xả pin về ngưỡng", "Discharging to limit")
        }
        if !battery.isPluggedIn {
            return String(format: "%.2f W · ", -abs(w)) + tr("Đang dùng Pin", "On Battery")
        }
        if battery.isChargeBlocked || !battery.isCharging {
            if w < -1.0 {
                return String(format: "%.2f W · ", w) + tr("Trợ tải từ Pin", "Peak Battery Assist")
            }
            return "0.00 W · " + tr("Dùng nguồn trực tiếp (Đã ngắt sạc)", "Direct AC Power (Paused)")
        }
        return String(format: "+%.2f W · ", max(0.05, abs(w))) + tr("Đang sạc vào Pin", "Charging")
    }
}

private struct MiniSparkline: View {
    let label: String
    let values: [Double]
    let maxScale: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundColor(Tone.muted)
            GeometryReader { geo in
                Path { path in
                    let w = geo.size.width
                    let h = geo.size.height
                    let count = values.count
                    guard count >= 2, maxScale > 0 else { return }
                    let step = w / CGFloat(count - 1)
                    for (idx, val) in values.enumerated() {
                        let x = CGFloat(idx) * step
                        let norm = min(1.0, max(0.0, val / maxScale))
                        let y = h - CGFloat(norm) * (h - 2) - 1
                        if idx == 0 {
                            path.move(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
            .frame(height: 18)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }
}

private struct MetricTile: View {
    let title: String
    let value: String
    var subtitle: String? = nil
    let progress: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: FS.caption, weight: .semibold))
                .foregroundColor(Tone.muted)
            Text(value)
                .font(.system(size: FS.value, weight: .bold, design: .rounded))
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: FS.caption))
                    .foregroundColor(Tone.muted)
                    .lineLimit(1)
            }
            ProgressView(value: min(1.0, max(0.0, progress)))
                .tint(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: Rad.sm, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }
}

private struct NTFSRWCardView: View {
    @ObservedObject var ntfs: NTFSManager
    @State private var selectedMode: NTFSManager.NTFSInstallMode = .macFUSE

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "externaldrive.badge.checkmark")
                    .foregroundColor(ntfs.detectedDriver == .none ? Tone.warn : Tone.good)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("Đọc/Ghi Ổ NTFS Trực Tiếp (Tuxera / NTFS-3G)", "Direct NTFS Read/Write Manager"))
                        .font(.system(size: FS.title, weight: .semibold))
                    Text("Engine: \(ntfs.detectedDriver.displayTitle)")
                        .font(.system(size: FS.caption))
                        .foregroundColor(ntfs.detectedDriver == .none ? Tone.warn : Tone.muted)
                }
                Spacer()
                Button(action: { ntfs.refresh() }) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                        .foregroundColor(Tone.muted)
                }
                .buttonStyle(.plain)
                Toggle("", isOn: $ntfs.isAutoRemountEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .help(tr("Tự động chuyển ổ NTFS sang Đọc/Ghi ngay khi cắm", "Auto-remount NTFS drives as Read/Write on plug-in"))
            }

            if ntfs.detectedDriver != .tuxera && ntfs.detectedDriver != .paragon {
                VStack(alignment: .leading, spacing: 6) {
                    Picker("", selection: $selectedMode) {
                        Text(tr("Ổ rời chuẩn (macFUSE)", "Native Disks (macFUSE)"))
                            .tag(NTFSManager.NTFSInstallMode.macFUSE)
                        Text(tr("Cài nhanh (FUSE-T)", "Quick Mode (FUSE-T)"))
                            .tag(NTFSManager.NTFSInstallMode.fuseT)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    if selectedMode == .macFUSE {
                        HStack(alignment: .center, spacing: 6) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tr(
                                    "Khuyên dùng: Hiện từng ổ rời trực tiếp trong thanh bên Finder, tốc độ gốc ổn định.",
                                    "Recommended: Shows each drive directly in the Finder sidebar at native speed."
                                ))
                                .font(.system(size: 10))
                                .foregroundColor(Tone.muted)
                                Text(tr(
                                    "Máy chip M1–M4 cần bật Reduced Security trong Recovery (1 lần). Nếu hỏi quyền → bấm Mở Bảo mật → Cho phép.",
                                    "Apple Silicon requires Reduced Security in Recovery (once). If blocked → Open Security → Allow."
                                ))
                                .font(.system(size: 9))
                                .foregroundColor(Tone.muted.opacity(0.85))
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 4) {
                                Button(action: { ntfs.installOpenSourceDriver(mode: .macFUSE) }) {
                                    HStack(spacing: 4) {
                                        if ntfs.isInstallingDriver {
                                            ProgressView()
                                                .controlSize(.mini)
                                                .scaleEffect(0.75)
                                        }
                                        Text(
                                            ntfs.isInstallingDriver
                                                ? tr("Đang cài...", "Installing...")
                                                : (ntfs.detectedDriver == .macFUSE
                                                    ? tr("Đã kích hoạt ✓", "Active ✓")
                                                    : (ntfs.detectedDriver == .fuseT
                                                        ? tr("Chuyển sang macFUSE", "Switch to macFUSE")
                                                        : tr("Cài macFUSE (1 chạm)", "Install macFUSE")))
                                        )
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.mini)
                                .disabled(ntfs.isInstallingDriver || ntfs.detectedDriver == .macFUSE)

                                Button(tr("Mở Bảo mật", "Open Security")) {
                                    ntfs.openSecurityPrivacySettings()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)

                                if ntfs.hasFuseTNFSMounts || NTFSManager.isFuseTInstalled() {
                                    Button(tr("Gỡ FUSE-T cũ", "Remove FUSE-T")) {
                                        ntfs.cleanupConflictingFuseT()
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                            }
                        }
                    } else {
                        HStack(alignment: .center, spacing: 6) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tr(
                                    "Dùng nhanh không cần vào Recovery tắt bảo mật SIP — bấm là chạy ngay.",
                                    "Quick install without Recovery/SIP changes — works immediately."
                                ))
                                .font(.system(size: 10))
                                .foregroundColor(Tone.muted)
                                Text(tr(
                                    "Lưu ý: Finder sẽ gom ổ trong mục mạng 'fuse-t (NFS)' (có thể bấm Mở Finder ở danh sách dưới).",
                                    "Note: Finder groups drives under 'fuse-t (NFS)' network share (click Open below anytime)."
                                ))
                                .font(.system(size: 9))
                                .foregroundColor(Tone.muted.opacity(0.85))
                            }
                            Spacer()
                            Button(action: { ntfs.installOpenSourceDriver(mode: .fuseT) }) {
                                HStack(spacing: 4) {
                                    if ntfs.isInstallingDriver {
                                        ProgressView()
                                            .controlSize(.mini)
                                            .scaleEffect(0.75)
                                    }
                                    Text(
                                        ntfs.isInstallingDriver
                                            ? tr("Đang cài...", "Installing...")
                                            : (ntfs.detectedDriver == .fuseT
                                                ? tr("Đã kích hoạt ✓", "Active ✓")
                                                : (ntfs.detectedDriver == .macFUSE
                                                    ? tr("Chuyển sang FUSE-T", "Switch to FUSE-T")
                                                    : tr("Cài FUSE-T (1 chạm)", "Install FUSE-T")))
                                    )
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                            .disabled(ntfs.isInstallingDriver || ntfs.detectedDriver == .fuseT)
                        }
                    }
                }
                .padding(7)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.035)))
            }

            Text(tr(
                "🛡 Bảo vệ dữ liệu: Ghi đồng bộ (sync) trực tiếp xuống ổ & tự flush bộ nhớ đệm trước khi tháo.",
                "🛡 Data safety: Synchronous writes (sync) & pre-eject buffer flush prevent data loss."
            ))
            .font(.system(size: 9))
            .foregroundColor(Tone.muted.opacity(0.9))

            Toggle(isOn: $ntfs.isAutoUnmountOnSleepEnabled) {
                Text(tr(
                    "Tự ngắt ổ NTFS trước khi gập máy (Sleep)",
                    "Auto-unmount NTFS before Sleep"
                ))
                .font(.system(size: 10, weight: .medium))
            }
            .toggleStyle(.checkbox)
            .controlSize(.small)
            .help(tr(
                "Tự động đẩy ổ NTFS an toàn khi máy ngủ để tránh lỗi treo IOMediaBSDClient gây tự khởi động lại.",
                "Safely unmounts NTFS drives before sleep to prevent IOMediaBSDClient wake panics."
            ))

            if ntfs.volumes.isEmpty {
                Text(tr("Chưa có ổ định dạng NTFS nào đang cắm (ổ ExFAT / APFS đã đọc/ghi sẵn).", "No NTFS volume currently mounted (ExFAT / APFS drives are natively R/W)."))
                    .font(.system(size: 10))
                    .foregroundColor(Tone.muted)
            } else {
                Divider()
                ForEach(ntfs.volumes) { vol in
                    HStack(spacing: 6) {
                        Button(action: { ntfs.openInFinder(vol) }) {
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 4) {
                                    Text(vol.name)
                                        .font(.system(size: FS.caption, weight: .semibold))
                                        .lineLimit(1)
                                    Text(vol.isWritable ? tr("Đọc/Ghi", "R/W") : tr("Chỉ đọc", "Read-Only"))
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Capsule().fill((vol.isWritable ? Tone.good : Tone.warn).opacity(0.18)))
                                        .foregroundColor(vol.isWritable ? Tone.good : Tone.warn)
                                }
                                Text(String(format: "%.0fG / %.0fG • %@", vol.freeGB, vol.totalGB, vol.id.hasPrefix("fuset:") ? vol.fsSubtype : vol.id))
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundColor(Tone.muted)
                            }
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        if vol.isReadOnly {
                            Button(ntfs.busyPartitionID == vol.id ? "..." : tr("Mở Đọc/Ghi", "Enable R/W")) {
                                ntfs.enableReadWrite(for: vol)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                            .disabled(ntfs.busyPartitionID != nil)

                            Button(tr("Sửa khóa", "Repair")) {
                                ntfs.repairDirtyNTFS(for: vol)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .disabled(ntfs.busyPartitionID != nil)
                            .help(tr("Gỡ khóa Windows Fast Startup / Hibernate trên ổ NTFS", "Fix Windows Hibernate / Dirty Bit lock"))
                        } else {
                            Button(tr("Mở Finder", "Open")) {
                                ntfs.openInFinder(vol)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                }
            }

            if let msg = ntfs.statusMessage {
                Text(msg)
                    .font(.system(size: 10))
                    .foregroundColor(ntfs.statusIsError ? Tone.bad : Tone.good)
            }
        }
        .padding(10)
        .cardBackground()
    }
}

private struct KeyboardBacklightCardView: View {
    @ObservedObject var backlight: KeyboardBacklightManager

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "keyboard.badge.ellipsis")
                    .foregroundColor(backlight.brightness > 0.02 ? Tone.accent : Tone.muted)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("Đèn nền bàn phím", "Keyboard Backlight"))
                        .font(.system(size: FS.title, weight: .semibold))
                    Text(
                        backlight.isSupported
                            ? tr("Tăng giảm trực tiếp độ sáng phím MacBook", "Adjust MacBook keyboard LED brightness")
                            : tr("Không phát hiện đèn nền bàn phím tích hợp", "No built-in keyboard backlight detected")
                    )
                    .font(.system(size: FS.caption))
                    .foregroundColor(Tone.muted)
                }
                Spacer()
                Text("\(Int((backlight.brightness * 100).rounded()))%")
                    .font(.system(size: FS.label, weight: .semibold, design: .monospaced))
                    .foregroundColor(Tone.muted)
            }

            HStack(spacing: 8) {
                Button(action: { backlight.stepBrightness(delta: -0.15) }) {
                    Image(systemName: "sun.min")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Slider(
                    value: Binding(
                        get: { backlight.brightness },
                        set: { backlight.setBrightness($0) }
                    ),
                    in: 0.0...1.0
                )
                .controlSize(.small)

                Button(action: { backlight.stepBrightness(delta: 0.15) }) {
                    Image(systemName: "sun.max.fill")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
        .padding(10)
        .cardBackground()
    }
}

private struct PowerTimerCardView: View {
    @ObservedObject var powerTimer: PowerTimerManager
    @State private var customMinutesText: String = "15"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "timer")
                    .foregroundColor(powerTimer.isActive ? Tone.warn : Tone.muted)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("Hẹn giờ Ngủ / Tắt máy", "Sleep / Shutdown Timer"))
                        .font(.system(size: FS.title, weight: .semibold))
                    Text(
                        powerTimer.isActive
                            ? tr("Đang đếm ngược: \(powerTimer.remainingFormatted) → \(powerTimer.selectedAction.title)", "Countdown: \(powerTimer.remainingFormatted) → \(powerTimer.selectedAction.title)")
                            : tr("Tự ngủ hoặc tắt máy sau khi xong tác vụ", "Auto sleep or shut down after tasks finish")
                    )
                    .font(.system(size: FS.caption))
                    .foregroundColor(powerTimer.isActive ? Tone.warn : Tone.muted)
                }
                Spacer()
                if powerTimer.isActive {
                    UniformActionButton(tr("Hủy", "Cancel"), icon: "xmark", isPrimary: false, tint: Tone.bad, expandWidth: false) {
                        powerTimer.cancel()
                    }
                }
            }

            // Row 1: Equal-width single-line Action Mode tiles
            HStack(spacing: 5) {
                ForEach(PowerTimerAction.allCases) { act in
                    UniformChoiceTile(
                        act.title,
                        icon: act.icon,
                        isSelected: powerTimer.selectedAction == act,
                        activeColor: Tone.warn
                    ) {
                        powerTimer.selectedAction = act
                    }
                }
            }

            // Row 2: Equal-width quick preset durations
            HStack(spacing: 5) {
                ForEach([15, 30, 60, 90, 120], id: \.self) { mins in
                    UniformChoiceTile(
                        mins >= 60 && mins % 60 == 0 ? "\(mins / 60)h" : "\(mins)p",
                        isSelected: powerTimer.selectedMinutes == mins
                    ) {
                        powerTimer.selectedMinutes = mins
                        customMinutesText = "\(mins)"
                        powerTimer.startTimer(minutes: mins)
                    }
                }
            }

            // Row 3: Custom duration input (1..720 mins) + Start button
            HStack(spacing: 6) {
                Text(tr("Tuỳ chỉnh:", "Custom:"))
                    .font(.system(size: FS.caption, weight: .medium))
                    .foregroundColor(Tone.muted)

                Button(action: {
                    let next = max(1, powerTimer.selectedMinutes - 5)
                    powerTimer.selectedMinutes = next
                    customMinutesText = "\(next)"
                }) {
                    Image(systemName: "minus")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)

                TextField("Phút", text: $customMinutesText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: FS.label, weight: .semibold, design: .monospaced))
                    .multilineTextAlignment(.center)
                    .frame(width: 48)
                    .onSubmit {
                        applyCustomTextAndStart(startNow: false)
                    }
                    .onChange(of: customMinutesText) { _, newVal in
                        let digits = newVal.filter(\.isNumber)
                        if let parsed = Int(digits), parsed > 0 {
                            powerTimer.selectedMinutes = min(720, parsed)
                        }
                    }

                Text(tr("phút", "min"))
                    .font(.system(size: FS.caption))
                    .foregroundColor(Tone.muted)

                Button(action: {
                    let next = min(720, powerTimer.selectedMinutes + 15)
                    powerTimer.selectedMinutes = next
                    customMinutesText = "\(next)"
                }) {
                    Image(systemName: "plus")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                UniformActionButton(
                    powerTimer.isActive ? tr("Đặt lại (\(powerTimer.selectedMinutes)p)", "Restart (\(powerTimer.selectedMinutes)m)") : tr("Bắt đầu (\(powerTimer.selectedMinutes)p)", "Start (\(powerTimer.selectedMinutes)m)"),
                    icon: "play.fill",
                    isPrimary: true,
                    tint: Tone.accent,
                    expandWidth: false
                ) {
                    applyCustomTextAndStart(startNow: true)
                }
            }

            if let msg = powerTimer.statusMessage {
                Text(msg)
                    .font(.system(size: 10))
                    .foregroundColor(Tone.bad)
            }
        }
        .padding(10)
        .cardBackground()
        .onAppear {
            customMinutesText = "\(powerTimer.selectedMinutes)"
        }
    }

    private func applyCustomTextAndStart(startNow: Bool) {
        let digits = customMinutesText.filter(\.isNumber)
        let mins = max(1, min(720, Int(digits) ?? powerTimer.selectedMinutes))
        powerTimer.selectedMinutes = mins
        customMinutesText = "\(mins)"
        if startNow {
            powerTimer.startTimer(minutes: mins)
        }
    }
}

private struct QuickAudioCardView: View {
    @ObservedObject var audio: AudioDeviceManager
    @State private var showInputs = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "speaker.wave.2.bubble.left.fill")
                    .foregroundColor(Tone.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("Âm thanh Nhanh & Micro", "Quick Audio & Mic"))
                        .font(.system(size: FS.title, weight: .semibold))
                    Text(tr("Chuyển nhanh Loa / Tai nghe / Màn hình & Khóa Mic", "Instant Output / Input switcher & Global Mic Mute"))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                }
                Spacer()
                Button(action: { audio.toggleMicMute() }) {
                    HStack(spacing: 4) {
                        Image(systemName: audio.isMicMuted ? "mic.slash.fill" : "mic.fill")
                        Text(audio.isMicMuted ? tr("Mic Đang Tắt", "Mic Muted") : tr("Mic Đang Bật", "Mic Live"))
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill((audio.isMicMuted ? Tone.bad : Tone.good).opacity(0.18)))
                    .foregroundColor(audio.isMicMuted ? Tone.bad : Tone.good)
                }
                .buttonStyle(.plain)
            }

            if !audio.outputDevices.isEmpty {
                FlowLayout(spacing: 5) {
                    ForEach(audio.outputDevices) { out in
                        SelectableChipButton(out.name, isSelected: audio.currentOutputID == out.id) {
                            audio.selectOutput(out.id)
                        }
                    }
                }
            }

            if audio.inputDevices.count > 1 {
                Button(action: { showInputs.toggle() }) {
                    HStack(spacing: 4) {
                        Image(systemName: "mic")
                            .font(.system(size: 10))
                        let activeIn = audio.inputDevices.first(where: { $0.id == audio.currentInputID })?.name ?? "Micro"
                        Text(tr("Đầu vào Mic: \(activeIn)", "Mic Input: \(activeIn)"))
                            .font(.system(size: 10))
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: showInputs ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9))
                    }
                    .foregroundColor(Tone.muted)
                }
                .buttonStyle(.plain)

                if showInputs {
                    FlowLayout(spacing: 5) {
                        ForEach(audio.inputDevices) { inp in
                            SelectableChipButton(inp.name, isSelected: audio.currentInputID == inp.id, activeColor: Tone.good) {
                                audio.selectInput(inp.id)
                            }
                        }
                    }
                }
            }
        }
        .padding(10)
        .cardBackground()
    }
}

private struct BluetoothBatteryCardView: View {
    @ObservedObject var btBattery: BluetoothBatteryManager

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "battery.100.bolt")
                    .foregroundColor(Tone.good)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("Pin Phụ kiện Bluetooth (Chuột / Phím / Tai nghe)", "Bluetooth Accessory Batteries"))
                        .font(.system(size: FS.title, weight: .semibold))
                    Text(tr("Cảnh báo lên Tai Thỏ khi thiết bị tụt dưới \(btBattery.lowBatteryThreshold)%", "Alert on Notch when battery drops below \(btBattery.lowBatteryThreshold)%"))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                }
                Spacer()
                Button(action: { btBattery.refresh() }) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                Toggle("", isOn: $btBattery.lowBatteryAlertEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }

            if btBattery.devices.isEmpty {
                Text(tr("Chưa phát hiện phụ kiện Bluetooth báo pin (Magic Mouse, Keyboard, Logitech, AirPods...).", "No battery-reporting Bluetooth accessories detected."))
                    .font(.system(size: FS.caption))
                    .foregroundColor(Tone.muted)
            } else {
                VStack(spacing: 6) {
                    ForEach(btBattery.devices) { dev in
                        let barColor: Color = dev.batteryPercent <= 15 ? Tone.bad : (dev.batteryPercent <= 30 ? Tone.warn : Tone.good)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Image(systemName: dev.kind.icon)
                                    .font(.system(size: 11))
                                    .foregroundColor(barColor)
                                Text(dev.name)
                                    .font(.system(size: FS.label, weight: .semibold))
                                    .lineLimit(1)
                                if let sub = dev.subtitle {
                                    Text(sub)
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundColor(Tone.muted)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text("\(dev.batteryPercent)%")
                                    .font(.system(size: FS.label, weight: .bold, design: .monospaced))
                                    .foregroundColor(barColor)
                            }
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.10))
                                    Capsule()
                                        .fill(barColor)
                                        .frame(width: max(4, g.size.width * CGFloat(dev.batteryPercent) / 100.0))
                                }
                            }
                            .frame(height: 5)
                        }
                    }
                }
            }
        }
        .padding(10)
        .cardBackground()
    }
}
