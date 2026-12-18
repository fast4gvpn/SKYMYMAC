import SwiftUI

public struct DisplaysTabView: View {
    @ObservedObject var displayManager: DisplayManager
    @ObservedObject var modeManager: DisplayModeManager
    @ObservedObject var permissions: PermissionsManager
    @ObservedObject var virtualDisplay: VirtualDisplayManager = .shared

    public init(
        displayManager: DisplayManager,
        modeManager: DisplayModeManager,
        permissions: PermissionsManager
    ) {
        self.displayManager = displayManager
        self.modeManager = modeManager
        self.permissions = permissions
    }

    public var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                PermissionsCard(permissions: permissions)

                if let alert = displayManager.statusAlert {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(Tone.warn)
                        Text(alert)
                            .font(.system(size: FS.caption))
                        Spacer()
                    }
                    .padding(8)
                    .cardBackground()
                }

                // Cursor-based F1/F2 brightness card + Emergency Restore
                HStack {
                    Image(systemName: "sun.max")
                        .foregroundColor(Tone.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("F1/F2 theo vị trí chuột", "Cursor-based F1/F2 Brightness"))
                            .font(.system(size: FS.body, weight: .semibold))
                        Text(tr("Chỉnh sáng màn hình ngoài bằng phím F1/F2", "Adjust external display with F1/F2 keys"))
                            .font(.system(size: FS.caption))
                            .foregroundColor(Tone.muted)
                    }
                    Spacer()
                    Toggle("", isOn: $displayManager.isCursorBasedBrightness)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                .padding(10)
                .cardBackground()

                ForEach(displayManager.monitors) { monitor in
                    DisplayCardView(
                        monitor: monitor,
                        canToggleOff: !monitor.isConnected || displayManager.canDisconnect(monitor),
                        catalog: modeManager.catalogs[monitor.id],
                        canUndo: modeManager.previous[monitor.id] != nil,
                        pendingRevertSeconds: modeManager.pendingRevertSeconds[monitor.id],
                        errorMessage: modeManager.errors[monitor.id],
                        onTogglePower: {
                            displayManager.toggleDisplayPower(for: monitor)
                        },
                        onBrightnessChange: { val in
                            displayManager.setBrightness(val, for: monitor.id)
                        },
                        onToggleDim: {
                            displayManager.toggleSoftDim(for: monitor.id)
                        },
                        onSelectResolution: { res in
                            modeManager.selectResolution(res, for: monitor.id)
                        },
                        onSelectMode: { mode in
                            modeManager.select(mode, for: monitor.id)
                        },
                        onSelectRotation: { deg in
                            displayManager.setRotation(deg, for: monitor.id)
                        },
                        onKeepMode: {
                            modeManager.keepMode(for: monitor.id)
                        },
                        onUndo: {
                            modeManager.undo(for: monitor.id)
                        }
                    )
                }

                if displayManager.monitors.contains(where: { !$0.isConnected }) {
                    Button(tr("Bật lại tất cả màn hình (⌃⌥⌘1)", "Restore All Displays (⌃⌥⌘1)")) {
                        displayManager.restorePrimaryDisplay()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                // Virtual / Dummy Display Card
                VirtualDisplayCardView(virtualDisplay: virtualDisplay)
            }
            .padding(10)
        }
    }
}

private struct DisplayCardView: View {
    let monitor: DisplayInfo
    let canToggleOff: Bool
    let catalog: DisplayModeCatalog?
    let canUndo: Bool
    let pendingRevertSeconds: Int?
    let errorMessage: String?
    let onTogglePower: () -> Void
    let onBrightnessChange: (Double) -> Void
    let onToggleDim: () -> Void
    let onSelectResolution: (DisplayResolution) -> Void
    let onSelectMode: (DisplayModeOption) -> Void
    let onSelectRotation: (Int) -> Void
    let onKeepMode: () -> Void
    let onUndo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: monitor.isBuiltIn ? "laptopcomputer" : "display")
                    .foregroundColor(monitor.isConnected ? Tone.accent : Tone.muted)
                VStack(alignment: .leading, spacing: 1) {
                    Text(monitor.name)
                        .font(.system(size: FS.title, weight: .semibold))
                        .foregroundColor(monitor.isConnected ? .primary : Tone.muted)
                    Text(monitor.resolution)
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                }
                Spacer()

                if monitor.isConnected && !monitor.isBuiltIn {
                    Button(action: onToggleDim) {
                        Image(systemName: monitor.isDimmed ? "moon.fill" : "moon")
                            .font(.system(size: FS.label))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help(tr("Làm tối mềm màn hình", "Soft-dim external display"))
                }

                Button(action: onTogglePower) {
                    Text(monitor.isConnected ? tr("Tắt", "Off") : tr("Bật", "On"))
                        .font(.system(size: FS.caption, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .tint(monitor.isConnected ? .secondary : Tone.good)
                .disabled(monitor.isConnected && !canToggleOff)
                .help(tr("Tắt/bật hẳn màn hình này để chỉ dùng 1 màn", "Turn off/on this display completely"))

                if monitor.isConnected {
                    Text("\(Int((monitor.brightness * 100).rounded()))%")
                        .font(.system(size: FS.label, weight: .semibold, design: .monospaced))
                        .foregroundColor(Tone.muted)
                        .frame(width: 34, alignment: .trailing)
                }
            }

            if monitor.isConnected {
                Slider(
                    value: Binding(
                        get: { monitor.brightness },
                        set: { onBrightnessChange($0) }
                    ),
                    in: (monitor.isBuiltIn ? 0.0 : 0.15)...1.0
                )
                .controlSize(.small)

                if let catalog, !catalog.resolutions.isEmpty {
                    Divider()
                    HStack(spacing: 6) {
                        Menu {
                            ForEach(catalog.resolutions) { res in
                                let isCurrent = res == catalog.current.resolution
                                Toggle(isOn: Binding(
                                    get: { isCurrent },
                                    set: { _ in onSelectResolution(res) }
                                )) {
                                    Text(isCurrent ? "\(res.title)  •  " + tr("Đang chọn", "Active") : res.title)
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "aspectratio")
                                Text(catalog.current.resolution.title)
                                    .lineLimit(1)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8, weight: .bold))
                            }
                            .font(.system(size: FS.label, weight: .semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Tone.accent.opacity(0.15)))
                            .foregroundColor(Tone.accent)
                        }
                        .menuStyle(.borderlessButton)

                        let rates = catalog.rates(for: catalog.current.resolution)
                        if rates.count > 1 {
                            Menu {
                                ForEach(rates) { mode in
                                    let isCurrent = mode.id == catalog.current.id
                                    Toggle(isOn: Binding(
                                        get: { isCurrent },
                                        set: { _ in onSelectMode(mode) }
                                    )) {
                                        Text(mode.refreshTitle)
                                    }
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    Text(catalog.current.refreshTitle)
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 8, weight: .bold))
                                }
                                .font(.system(size: FS.label, weight: .semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                            }
                            .menuStyle(.borderlessButton)
                        }

                        Spacer()

                        Menu {
                            ForEach([0, 90, 180, 270], id: \.self) { deg in
                                let isCurrent = monitor.rotation == deg
                                Toggle(isOn: Binding(
                                    get: { isCurrent },
                                    set: { _ in onSelectRotation(deg) }
                                )) {
                                    Text("\(deg)°")
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "rotate.right")
                                Text("\(monitor.rotation)°")
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8, weight: .bold))
                            }
                            .font(.system(size: FS.label, weight: .medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                        }
                        .menuStyle(.borderlessButton)

                        if canUndo {
                            Button(tr("Hoàn tác", "Undo"), action: onUndo)
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                        }
                    }
                    if let sec = pendingRevertSeconds {
                        HStack(spacing: 6) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 10))
                                .foregroundColor(Tone.warn)
                            Text(tr("Tự hoàn tác sau \(sec)s nếu không giữ", "Reverting in \(sec)s unless kept"))
                                .font(.system(size: FS.caption))
                                .foregroundColor(Tone.warn)
                            Spacer()
                            Button(tr("Giữ cấu hình", "Keep"), action: onKeepMode)
                                .buttonStyle(.borderedProminent)
                                .controlSize(.mini)
                        }
                        .padding(.top, 2)
                    }
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: FS.caption))
                    .foregroundColor(Tone.bad)
            }
        }
        .padding(10)
        .cardBackground()
    }
}

private struct VirtualDisplayCardView: View {
    @ObservedObject var virtualDisplay: VirtualDisplayManager
    @State private var isExpanded: Bool = false

    private let columns = [
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        isExpanded.toggle()
                    }
                }) {
                    HStack(spacing: 8) {
                        Image(systemName: "display.2")
                            .font(.system(size: 15))
                            .foregroundColor(virtualDisplay.isActive ? Tone.accent : Tone.muted)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(tr("Màn hình ảo (Dummy Display)", "Virtual Dummy Display"))
                                    .font(.system(size: FS.title, weight: .semibold))
                                if virtualDisplay.isActive {
                                    Text("\(virtualDisplay.selectedPreset.width)×\(virtualDisplay.selectedPreset.height)")
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Capsule().fill(Tone.accent.opacity(0.18)))
                                        .foregroundColor(Tone.accent)
                                }
                            }
                            Text(tr("Bấm để mở rộng tuỳ chọn độ phân giải ảo", "Click to expand virtual resolution presets"))
                                .font(.system(size: FS.caption))
                                .foregroundColor(Tone.muted)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Tone.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Toggle("", isOn: Binding(
                    get: { virtualDisplay.isActive },
                    set: { enabled in
                        virtualDisplay.setEnabled(enabled)
                        if enabled { isExpanded = true }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }

            if isExpanded {
                Divider()

                HStack {
                    Text(tr("Độ phân giải màn hình ảo", "Virtual Display Resolution"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(Tone.muted)
                    Spacer()
                    Text("\(virtualDisplay.selectedPreset.width)×\(virtualDisplay.selectedPreset.height) @ \(Int(virtualDisplay.selectedPreset.refreshHz))Hz")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundColor(Tone.accent)
                }

                LazyVGrid(columns: columns, spacing: 5) {
                    ForEach(VirtualDisplayPreset.allPresets) { preset in
                        let isSelected = preset.id == virtualDisplay.selectedPreset.id
                        Button(action: { virtualDisplay.selectedPreset = preset }) {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(isSelected ? Tone.accent : Tone.muted.opacity(0.45))
                                    .frame(width: 5, height: 5)
                                Text(preset.title)
                                    .font(.system(size: 10, weight: isSelected ? .semibold : .regular))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isSelected ? Tone.accent.opacity(0.16) : Color.primary.opacity(0.05))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(isSelected ? Tone.accent : Color.clear, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack {
                    SelectableChipButton(tr("Retina (HiDPI)", "Retina (HiDPI)"), isSelected: virtualDisplay.isHiDPI) {
                        virtualDisplay.isHiDPI.toggle()
                    }
                    Spacer()
                    Button(action: { virtualDisplay.toggleDarkenRealDisplay() }) {
                        Label(
                            virtualDisplay.isRealDisplayDarkened
                                ? tr("Sáng lại màn thật", "Restore Real Screen")
                                : tr("Tắt tối màn thật", "Dim Real Screen"),
                            systemImage: virtualDisplay.isRealDisplayDarkened ? "eye" : "eye.slash"
                        )
                        .font(.system(size: 10, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            if let err = virtualDisplay.statusError {
                Text(err)
                    .font(.system(size: 10))
                    .foregroundColor(Tone.bad)
            }
        }
        .padding(10)
        .cardBackground()
        .onAppear {
            if virtualDisplay.isActive {
                isExpanded = true
            }
        }
    }
}
