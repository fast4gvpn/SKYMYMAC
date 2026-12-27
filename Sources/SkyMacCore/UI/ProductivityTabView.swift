import SwiftUI

public struct ProductivityTabView: View {
    @ObservedObject var clipboard: ClipboardManager
    @ObservedObject var snap: WindowSnapManager
    @ObservedObject var switcher: WindowSwitcherManager
    @ObservedObject var finderCutPaste: FinderCutPasteManager
    @ObservedObject var vietnameseInput: VietnameseInputManager
    @ObservedObject var mouseFix: MouseFixManager
    @ObservedObject var menuBarHider: MenuBarHiderManager
    @ObservedObject var quickActions: QuickActionsManager
    @ObservedObject var launchAtLogin: LaunchAtLoginManager
    @ObservedObject var shortcuts: ShortcutManager
    @ObservedObject var mouseBoost: MouseBoostManager = .shared
    @ObservedObject var dropShelf: DropShelfManager = .shared
    @ObservedObject var pinScreenshot: PinScreenshotManager = .shared
    @ObservedObject var cleanMode: CleanModeManager = .shared
    @ObservedObject var ocr: ScreenOCRManager = .shared
    @ObservedObject var colorPicker: ColorPickerManager = .shared
    @ObservedObject var imageTools: ImageToolsManager = .shared
    @ObservedObject var screenRecorder: ScreenRecorderManager = .shared
    @ObservedObject var hudToast: HUDToastManager = .shared
    @ObservedObject var displayManager: DisplayManager = .shared

    @State private var showShortcutEditor = false
    @State private var showSnippets = false
    @State private var snippetTrigger = ""
    @State private var snippetExpansion = ""
    @State private var editingAction: ShortcutAction?

    public init(
        clipboard: ClipboardManager,
        snap: WindowSnapManager,
        switcher: WindowSwitcherManager,
        finderCutPaste: FinderCutPasteManager,
        vietnameseInput: VietnameseInputManager,
        mouseFix: MouseFixManager,
        menuBarHider: MenuBarHiderManager,
        quickActions: QuickActionsManager,
        launchAtLogin: LaunchAtLoginManager,
        shortcuts: ShortcutManager
    ) {
        self.clipboard = clipboard
        self.snap = snap
        self.switcher = switcher
        self.finderCutPaste = finderCutPaste
        self.vietnameseInput = vietnameseInput
        self.mouseFix = mouseFix
        self.menuBarHider = menuBarHider
        self.quickActions = quickActions
        self.launchAtLogin = launchAtLogin
        self.shortcuts = shortcuts
    }

    public var body: some View {
        VStack(spacing: 0) {
            UniformSegmentedBar(
                items: [
                    (0, tr("Phổ thông (7)", "Everyday (7)")),
                    (1, tr("Chuyên sâu (7)", "Power User (7)"))
                ],
                selection: $displayManager.selectedProductivitySection
            )
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 4)

            switch displayManager.selectedProductivitySection {
            case 0:
                everydayBody
            default:
                powerUserBody
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(item: $editingAction) { action in
            ShortcutRecorderSheet(action: action, manager: shortcuts)
        }
    }

    /// Nhóm Phổ thông — 7 tiện ích cốt lõi dùng hàng ngày cho mọi người dùng Mac.
    private var everydayBody: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                HStack(spacing: 5) {
                    Image(systemName: "person.fill")
                        .font(.system(size: 10))
                        .foregroundColor(Tone.accent)
                    Text(tr("Các tiện ích thiết yếu dùng hàng ngày — gọn nhẹ, bật là dùng ngay", "Everyday essentials — clean & ready out of the box"))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                    Spacer()
                }
                .padding(.horizontal, 2)

                vietnameseInputCard
                mouseFixCard
                SkyAICardView(ai: .shared)
                DynamicIslandCardView(island: .shared)
                clipboardCard
                windowManagementCard
                menuBarHiderCard
            }
            .padding(10)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Nhóm Chuyên sâu — 7 công cụ nâng cao cho Dev, Thiết kế, Nhiếp ảnh & đa thiết bị.
    private var powerUserBody: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                HStack(spacing: 5) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 10))
                        .foregroundColor(Tone.accent)
                    Text(tr("Công cụ nâng cao cho công việc chuyên sâu, thiết kế, nhiếp ảnh & đa thiết bị", "Advanced tools for power users, creators, devs & multi-device workflows"))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                    Spacer()
                }
                .padding(.horizontal, 2)

                studioToolsCard
                SkyLinkCardView(skyLink: .shared)
                mouseBoostCard
                dropShelfAndPinCard
                CameraRawXmpCardView(
                    acr: .shared,
                    shortcuts: shortcuts,
                    onEditShortcut: { editingAction = .cameraRawSaveXMP }
                )
                AdBlockCardView(adBlock: .shared)
                quickMacActionsCard
            }
            .padding(10)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Everyday Cards

    private var vietnameseInputCard: some View {
        // Gõ Nhanh Vietnamese Input + Snippets Card
        VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "character.textbox")
                            .foregroundColor(Tone.accent)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(tr("Bộ gõ Tiếng Việt (Gõ Nhanh)", "Vietnamese Input (Gõ Nhanh)"))
                                .font(.system(size: FS.title, weight: .semibold))
                            Text(tr("Telex / VNI siêu nhẹ • Phím tắt ⌃Space", "Lightweight Telex / VNI • Shortcut ⌃Space"))
                                .font(.system(size: FS.caption))
                                .foregroundColor(Tone.muted)
                        }
                        Spacer()
                        Toggle("", isOn: $vietnameseInput.isEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }

                    if let conflictApp = vietnameseInput.externalIMEConflictApp {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(Tone.warn)
                                .font(.system(size: FS.caption))
                            Text(tr(
                                "\(conflictApp) đang chạy cùng lúc — hãy tắt 1 trong 2 để tránh nhảy chữ.",
                                "\(conflictApp) is also running — disable one to prevent key conflicts."
                            ))
                            .font(.system(size: FS.caption))
                            .foregroundColor(Tone.warn)
                        }
                    }

                    HStack(spacing: 6) {
                        Text(tr("Kiểu gõ:", "Method:"))
                            .font(.system(size: FS.caption))
                            .foregroundColor(Tone.muted)
                        ForEach(InputMethodMode.allCases) { mode in
                            SelectableChipButton(mode.title, isSelected: vietnameseInput.method == mode) {
                                vietnameseInput.method = mode
                            }
                        }
                        Spacer()
                        Button(tr("Gõ tắt (\(vietnameseInput.snippets.count))", "Snippets (\(vietnameseInput.snippets.count))")) {
                            showSnippets.toggle()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }

                    HStack(spacing: 6) {
                        Toggle(
                            tr("Tự chuyển EN khi vào app đồ hoạ / dựng phim / Code", "Smart Per-App VI/EN (Auto EN in Creative/Code apps)"),
                            isOn: $vietnameseInput.isSmartPerAppEnabled
                        )
                        .font(.system(size: FS.caption))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        Spacer()
                        let savedRulesCount = vietnameseInput.perAppModes.count + vietnameseInput.perAppDelayPresets.count + vietnameseInput.perAppInjectionOverrides.count
                        if savedRulesCount > 0 {
                            Button(tr("Xoá nhớ (\(savedRulesCount))", "Reset (\(savedRulesCount))")) {
                                vietnameseInput.clearPerAppRules()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .help(tr("Đặt lại toàn bộ tuỳ chỉnh VI/EN & Delay theo từng app", "Clear all per-app VI/EN & Delay overrides"))
                        }
                    }

                    // Per-App Delay & Injection Override (GoNhanh-style anti-swallow tuning for IDEs / Electron)
                    if !vietnameseInput.activeAppBundleID.isEmpty {
                        let bid = vietnameseInput.activeAppBundleID
                        HStack(spacing: 5) {
                            Text(tr("Delay (\(vietnameseInput.activeAppDisplayName)):", "Delay (\(vietnameseInput.activeAppDisplayName)):"))
                                .font(.system(size: FS.caption))
                                .foregroundColor(Tone.muted)
                                .lineLimit(1)
                            Picker("", selection: Binding(
                                get: { vietnameseInput.delayPreset(for: bid) },
                                set: { vietnameseInput.setDelayPreset($0, for: bid) }
                            )) {
                                ForEach(VietnameseDelayPreset.allCases) { p in
                                    Text(p.displayName).tag(p)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .controlSize(.mini)

                            Picker("", selection: Binding(
                                get: { vietnameseInput.injectionOverride(for: bid) },
                                set: { vietnameseInput.setInjectionOverride($0, for: bid) }
                            )) {
                                ForEach(VietnameseInjectionOverride.allCases) { m in
                                    Text(m.displayName).tag(m)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .controlSize(.mini)
                            .help(tr("Kiểu chèn phím (tăng lên 'Rất cao' nếu IDE/Electron bị nuốt chữ)", "Injection mode (use 'Very High' if an IDE/Electron app swallows letters)"))
                        }
                    }

                    if showSnippets {
                        Divider()
                        HStack(spacing: 4) {
                            TextField(";tks", text: $snippetTrigger)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 70)
                            TextField(tr("Nội dung mở rộng", "Expanded text"), text: $snippetExpansion)
                                .textFieldStyle(.roundedBorder)
                            Button("+") {
                                vietnameseInput.addSnippet(trigger: snippetTrigger, expansion: snippetExpansion)
                                snippetTrigger = ""
                                snippetExpansion = ""
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                        ForEach(vietnameseInput.snippets.sorted(by: { $0.key < $1.key }), id: \.key) { key, val in
                            HStack {
                                Text(key)
                                    .font(.system(size: FS.caption, weight: .semibold, design: .monospaced))
                                    .foregroundColor(Tone.accent)
                                Text("→ \(val)")
                                    .font(.system(size: FS.caption))
                                    .lineLimit(1)
                                Spacer()
                                Button(action: { vietnameseInput.removeSnippet(trigger: key) }) {
                                    Image(systemName: "trash")
                                        .font(.system(size: 10))
                                        .foregroundColor(Tone.bad)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
        }
        .padding(10)
        .cardBackground()
    }

    // MARK: - Power User Cards

    private var studioToolsCard: some View {
        // Studio Tools Card: Screen OCR, Color Picker, MP4 Screen Recorder, Quick Image Convert/Compress, HUD Toast
        VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "wand.and.stars")
                            .foregroundColor(Tone.accent)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(tr("Studio Nhanh: OCR • Chấm Màu • Quay MP4 • Nén Ảnh", "Quick Studio: OCR • Color Picker • MP4 Record • Image Tools"))
                                .font(.system(size: FS.title, weight: .semibold))
                            Text(tr("Bóc chữ Việt/Anh (⌘⇧O) • Chấm mã màu #HEX (⌘⇧P) • Quay vùng chọn .MP4 (⌘⇧R)", "Extract VI/EN text (⌘⇧O) • Pick #HEX (⌘⇧P) • Record .MP4 (⌘⇧R)"))
                                .font(.system(size: FS.caption))
                                .foregroundColor(Tone.muted)
                                .lineLimit(1)
                        }
                        Spacer()
                        HStack(spacing: 3) {
                            ForEach([30, 60], id: \.self) { rate in
                                SelectableChipButton("\(rate)fps", isSelected: screenRecorder.fps == rate) {
                                    screenRecorder.fps = rate
                                }
                            }
                        }
                    }

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                        UniformActionButton(
                            tr("Bóc chữ OCR (⌘⇧O)", "Screen OCR (⌘⇧O)"),
                            icon: "text.viewfinder",
                            isPrimary: true,
                            tint: Tone.accent
                        ) {
                            ocr.captureInteractiveAndRecognize()
                        }

                        let transShortcut = (shortcuts.configuration.bindings[.ocrTranslate] ?? []).map(\.title).joined(separator: ",")
                        UniformActionButton(
                            tr("OCR + Dịch (\(transShortcut.isEmpty ? "⌥⇧O" : transShortcut))", "OCR + Trans (\(transShortcut.isEmpty ? "⌥⇧O" : transShortcut))"),
                            icon: "character.bubble.fill",
                            tint: .cyan
                        ) {
                            ocr.captureInteractiveAndTranslate()
                        }

                        UniformActionButton(
                            tr("Chấm màu #HEX (⌘⇧P)", "Pick #HEX (⌘⇧P)"),
                            icon: "eyedropper.halffull",
                            tint: .orange
                        ) {
                            colorPicker.pickScreenColor()
                        }

                        UniformActionButton(
                            screenRecorder.isRecording
                                ? tr("Dừng & Lưu MP4 (\(screenRecorder.formattedDuration))", "Stop & Save MP4 (\(screenRecorder.formattedDuration))")
                                : tr("Quay vùng .MP4 (⌘⇧R)", "Record Area .MP4 (⌘⇧R)"),
                            icon: screenRecorder.isRecording ? "stop.circle.fill" : "record.circle.fill",
                            isPrimary: screenRecorder.isRecording,
                            tint: .red
                        ) {
                            screenRecorder.toggleRecordingShortcut()
                        }

                        UniformActionButton(
                            tr("Quay toàn màn .MP4", "Record Full Screen"),
                            icon: "menubar.dock.rectangle.badge.record",
                            tint: .red
                        ) {
                            screenRecorder.startFullScreenRecording()
                        }

                        UniformActionButton(
                            tr("Nén ảnh giảm ~70%", "Compress Images ~70%"),
                            icon: "arrow.down.right.and.arrow.up.left",
                            tint: Tone.good
                        ) {
                            imageTools.pickAndProcessImages(
                                operation: .compress(quality: 0.68),
                                modalHook: SystemCleanerManager.shared.onModalPanelStateChange
                            )
                        }

                        UniformActionButton(
                            tr("Đổi sang JPG (HEIC/WebP)", "Convert to JPG"),
                            icon: "photo.on.rectangle.angled",
                            tint: .primary
                        ) {
                            imageTools.pickAndProcessImages(
                                operation: .toJPEG(quality: 0.90),
                                modalHook: SystemCleanerManager.shared.onModalPanelStateChange
                            )
                        }
                    }

                    if !colorPicker.recentColors.isEmpty {
                        HStack(spacing: 5) {
                            Text(tr("Màu gần đây:", "Recent:"))
                                .font(.system(size: FS.caption))
                                .foregroundColor(Tone.muted)
                            ForEach(colorPicker.recentColors.prefix(6), id: \.self) { hex in
                                Button(action: { colorPicker.copyHex(hex) }) {
                                    HStack(spacing: 3) {
                                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                                            .fill(ColorPickerManager.swiftUIColor(fromHex: hex) ?? .clear)
                                            .frame(width: 11, height: 11)
                                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.primary.opacity(0.25), lineWidth: 0.5))
                                        Text(hex)
                                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                    }
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                                }
                                .buttonStyle(.plain)
                                .help(tr("Bấm để chép lại \(hex)", "Click to copy \(hex)"))
                            }
                            Spacer()
                        }
                    }

                    if let status = ocr.lastStatusMessage ?? screenRecorder.statusMessage ?? imageTools.lastSummaryText {
                        Text(status)
                            .font(.system(size: 10))
                            .foregroundColor(Tone.good)
                            .lineLimit(1)
                    }

                    Toggle(
                        tr("Hiện thông báo nổi siêu gọn (HUD Toast) khi chuyển VI/EN, Tắt Mic, OCR...", "Show minimal floating HUD Toast on VI/EN, Mic Mute, OCR..."),
                        isOn: $hudToast.isEnabled
                    )
                    .font(.system(size: FS.caption))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
        }
        .padding(10)
        .cardBackground()
    }

    private var mouseBoostCard: some View {
        // MouseBoost Pro Finder Right-Click Card
        VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "contextualmenu.and.cursorarrow")
                            .foregroundColor(Tone.accent)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(tr("Menu Chuột Phải Finder (MouseBoost)", "Finder Right-Click Menu (MouseBoost)"))
                                .font(.system(size: FS.title, weight: .semibold))
                            Text(tr("Tạo tệp mới, thư mục dự án, Copy Path, Mở Terminal, Xóa thẳng...", "New File, Project Tree, Copy Path, Open Terminal, Force Delete..."))
                                .font(.system(size: FS.caption))
                                .foregroundColor(Tone.muted)
                                .lineLimit(1)
                        }
                        Spacer()
                        if mouseBoost.isEnabled {
                            Button(tr("Mở thử", "Test")) {
                                mouseBoost.presentContextMenuAtCursor()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .help(tr("Mở thử menu MouseBoost ngay tại con trỏ (⌃⇧F)", "Open MouseBoost menu at cursor (⌃⇧F)"))
                        }
                        Toggle("", isOn: $mouseBoost.isEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }

                    if mouseBoost.isEnabled {
                        HStack(spacing: 6) {
                            ForEach(MouseBoostTrigger.allCases) { trig in
                                UniformChoiceTile(trig.title, isSelected: mouseBoost.trigger == trig) {
                                    mouseBoost.trigger = trig
                                }
                            }
                        }
                        if let status = mouseBoost.lastActionStatus {
                            Text(status)
                                .font(.system(size: 10))
                                .foregroundColor(Tone.good)
                        }
                    }
        }
        .padding(10)
        .cardBackground()
    }

    private var dropShelfAndPinCard: some View {
        // Floating Drop Shelf & Pin Screenshot Overlay Card
        VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "tray.2.fill")
                            .foregroundColor(Tone.accent)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(tr("Khay Kéo-Thả (Dropover) & Ghim Ảnh Nổi", "Drop Shelf & Pin Reference Overlay"))
                                .font(.system(size: FS.title, weight: .semibold))
                            Text(tr("Lắc chuột khi kéo file để mở khay • Ghim ảnh mẫu nổi trên mọi app", "Shake mouse while dragging files • Pin reference shots above apps"))
                                .font(.system(size: FS.caption))
                                .foregroundColor(Tone.muted)
                                .lineLimit(1)
                        }
                        Spacer()
                        Toggle("", isOn: $dropShelf.isEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }

                    HStack(spacing: 6) {
                        UniformActionButton(
                            dropShelf.isVisible ? tr("Ẩn Khay", "Hide Shelf") : tr("Mở Khay (⌃⇧D)", "Drop Shelf"),
                            icon: "tray.and.arrow.down.fill",
                            isPrimary: true
                        ) {
                            dropShelf.toggleShelf()
                        }

                        UniformActionButton(
                            tr("Chụp & Ghim", "Capture & Pin"),
                            icon: "pin.fill"
                        ) {
                            pinScreenshot.captureAndPin()
                        }

                        UniformActionButton(
                            tr("Ghim Clipboard", "Pin Clipboard"),
                            icon: "doc.on.clipboard"
                        ) {
                            _ = pinScreenshot.pinFromClipboard()
                        }
                    }

                    if !pinScreenshot.pinnedEntries.isEmpty {
                        HStack {
                            Text(tr("Đang ghim \(pinScreenshot.pinnedEntries.count) ảnh nổi trên màn hình", "\(pinScreenshot.pinnedEntries.count) pinned overlay(s) active"))
                                .font(.system(size: FS.caption))
                                .foregroundColor(Tone.warn)
                            Spacer()
                            Button(tr("Đóng tất cả", "Close All")) {
                                pinScreenshot.closeAll()
                            }
                            .buttonStyle(.bordered)
                            .tint(Tone.warn)
                            .controlSize(.mini)
                        }
                    }

                    Toggle(
                        tr("Tự dọn tệp khỏi khay sau khi kéo thả ra ngoài", "Auto-remove items from shelf after dragging out"),
                        isOn: $dropShelf.autoRemoveOnDragOut
                    )
                    .font(.system(size: FS.caption))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
        }
        .padding(10)
        .cardBackground()
    }

    private var mouseFixCard: some View {
        // Mac Mouse Fix Card
        VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "computermouse.fill")
                            .foregroundColor(Tone.accent)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(tr("Mac Mouse Fix (Chống ngược chuột)", "Mac Mouse Fix (Mouse Wheel)"))
                                .font(.system(size: FS.title, weight: .semibold))
                            Text(tr("Đảo cuộn riêng chuột ngoài, giữ nguyên Trackpad", "Invert external mouse scroll, keep Trackpad natural"))
                                .font(.system(size: FS.caption))
                                .foregroundColor(Tone.muted)
                        }
                        Spacer()
                        Toggle("", isOn: $mouseFix.isReverseScrollEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }

                    if mouseFix.isReverseScrollEnabled {
                        Toggle(tr("Đảo cả cuộn ngang chuột", "Invert horizontal mouse scroll"), isOn: $mouseFix.isReverseHorizontalEnabled)
                            .font(.system(size: FS.label))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }

                    Toggle(
                        tr("Cuộn mượt 120Hz (dừng cứng ở mép, không kéo khoảng đen)", "120Hz Smooth Scroll (hard stop at edges, no overscroll gap)"),
                        isOn: $mouseFix.isSmoothScrollEnabled
                    )
                    .font(.system(size: FS.label))
                    .toggleStyle(.switch)
                    .controlSize(.small)

                    if mouseFix.isSmoothScrollEnabled {
                        HStack(spacing: 6) {
                            Text(tr("Độ mượt:", "Feel:"))
                                .font(.system(size: FS.caption))
                                .foregroundColor(Tone.muted)
                            Picker("", selection: $mouseFix.smoothness) {
                                ForEach(MouseScrollSmoothness.allCases) { preset in
                                    Text(preset.displayName).tag(preset)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .controlSize(.mini)
                        }

                        Toggle(
                            tr("Giữ Shift + Lăn chuột → Cuộn ngang mượt (Excel / Figma / Timeline)", "Shift + Scroll → Smooth horizontal scroll"),
                            isOn: $mouseFix.isShiftHorizontalScrollEnabled
                        )
                        .font(.system(size: FS.caption))
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                        Toggle(
                            tr("Hiệu ứng nảy đàn hồi mép trang (kiểu Trackpad)", "Trackpad-style elastic edge bounce"),
                            isOn: $mouseFix.isElasticBounceEnabled
                        )
                        .font(.system(size: FS.caption))
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                        if !mouseFix.lastExternalAppBundleID.isEmpty {
                            HStack(spacing: 6) {
                                let excluded = mouseFix.isAppExcluded(mouseFix.lastExternalAppBundleID)
                                Text(tr("App vừa dùng: \(mouseFix.lastExternalAppName)", "Last app: \(mouseFix.lastExternalAppName)"))
                                    .font(.system(size: FS.caption))
                                    .foregroundColor(Tone.muted)
                                    .lineLimit(1)
                                Spacer()
                                Button(excluded ? tr("Bật lại cuộn mượt", "Re-enable Smooth") : tr("Loại trừ app này", "Exclude App")) {
                                    mouseFix.toggleExcludeApp(bundleID: mouseFix.lastExternalAppBundleID)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                    }

                    HStack {
                        Text(tr("Tốc độ cuộn con lăn:", "Scroll speed:"))
                            .font(.system(size: FS.caption))
                            .foregroundColor(Tone.muted)
                        Slider(value: $mouseFix.scrollMultiplier, in: 0.2...4.0, step: 0.05)
                            .controlSize(.mini)
                        Text(String(format: "%.2fx", mouseFix.scrollMultiplier))
                            .font(.system(size: FS.caption, weight: .semibold, design: .monospaced))
                            .foregroundColor(abs(mouseFix.scrollMultiplier - 1.0) > 0.01 ? Tone.accent : Tone.muted)
                            .frame(width: 44, alignment: .trailing)
                    }

                    Toggle(tr("Nút hông chuột Back / Forward (⌘[ / ⌘])", "Side buttons Back / Forward (⌘[ / ⌘])"), isOn: $mouseFix.isSideButtonsEnabled)
                        .font(.system(size: FS.label))
                        .toggleStyle(.switch)
                        .controlSize(.small)

                    Toggle(
                        tr("Bấm đồng thời Chuột Trái + Phải → Mở Mission Control (như vuốt 3 ngón)", "Simultaneous Left + Right Click → Open Mission Control"),
                        isOn: $mouseFix.isMissionControlChordEnabled
                    )
                    .font(.system(size: FS.label))
                    .toggleStyle(.switch)
                    .controlSize(.small)
        }
        .padding(10)
        .cardBackground()
    }

    private var clipboardCard: some View {
        // Clipboard Card (Maccy + Resizable + Maccy Sync)
        VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "doc.on.clipboard")
                            .foregroundColor(Tone.accent)
                        Text(tr("Lịch sử Clipboard (Maccy)", "Clipboard History (Maccy)"))
                            .font(.system(size: FS.title, weight: .semibold))
                        Spacer()
                        Button(tr("Mở HUD", "Open HUD")) {
                            clipboard.showHUD()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        Toggle("", isOn: $clipboard.isMonitoringEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }

                    HStack {
                        let clipBinding = (shortcuts.configuration.bindings[.clipboard] ?? []).map(\.title).joined(separator: ", ")
                        Button(action: { editingAction = .clipboard }) {
                            Label(
                                tr("Phím tắt: \(clipBinding.isEmpty ? "Chưa gán" : clipBinding)", "Shortcut: \(clipBinding.isEmpty ? "None" : clipBinding)"),
                                systemImage: "keyboard"
                            )
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)

                        Button(tr("Đồng bộ từ Maccy", "Sync from Maccy")) {
                            clipboard.syncFromMaccyInBackground()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        if let msg = clipboard.maccySyncMessage {
                            Text(msg)
                                .font(.system(size: FS.caption))
                                .foregroundColor(Tone.good)
                                .lineLimit(1)
                        }
                        Spacer()
                    }

                    VStack(spacing: 4) {
                        HStack {
                            Text(tr("Rộng HUD:", "HUD Width:"))
                                .font(.system(size: FS.caption))
                                .foregroundColor(Tone.muted)
                            Slider(value: $clipboard.hudWidth, in: 320...900, step: 10)
                                .controlSize(.mini)
                            Text("\(Int(clipboard.hudWidth))")
                                .font(.system(size: FS.caption, design: .monospaced))
                                .frame(width: 32, alignment: .trailing)
                        }
                        HStack {
                            Text(tr("Cao HUD:", "HUD Height:"))
                                .font(.system(size: FS.caption))
                                .foregroundColor(Tone.muted)
                            Slider(value: $clipboard.hudHeight, in: 280...900, step: 10)
                                .controlSize(.mini)
                            Text("\(Int(clipboard.hudHeight))")
                                .font(.system(size: FS.caption, design: .monospaced))
                                .frame(width: 32, alignment: .trailing)
                        }
                    }

                    HStack(spacing: 5) {
                        Text(tr("Giới hạn:", "Limit:"))
                            .font(.system(size: FS.caption))
                            .foregroundColor(Tone.muted)
                        ForEach([50, 100, 200, 500, 0], id: \.self) { limit in
                            SelectableChipButton(limit == 0 ? "∞" : "\(limit)", isSelected: clipboard.maxItemsCount == limit) {
                                clipboard.maxItemsCount = limit
                            }
                        }
                    }

                    HStack(spacing: 5) {
                        Text(tr("Tự động xoá:", "Auto-clean:"))
                            .font(.system(size: FS.caption))
                            .foregroundColor(Tone.muted)
                        ForEach([0, 7, 30, 90], id: \.self) { days in
                            SelectableChipButton(days == 0 ? tr("Tắt", "Off") : "\(days)d", isSelected: clipboard.autoCleanupDays == days) {
                                clipboard.autoCleanupDays = days
                            }
                        }
                        Spacer()
                        Button(tr("Xoá hết", "Clear")) {
                            _ = clipboard.clearAllUnpinned()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .foregroundColor(Tone.bad)
                    }
        }
        .padding(10)
        .cardBackground()
    }

    private var menuBarHiderCard: some View {
        // Menu Bar Hider Card (with clear instructions & shortcut)
        VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: "menubar.rectangle")
                            .foregroundColor(Tone.accent)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(tr("Thu gọn Menu Bar (Hidden Bar)", "Menu Bar Hider (Hidden Bar)"))
                                .font(.system(size: FS.title, weight: .semibold))
                            Text(tr(
                                "Giữ ⌘ và kéo các icon muốn ẩn sang bên trái dấu ‹ • Bấm ‹/› hoặc ⌥⌘B để ẩn/hiện",
                                "Hold ⌘ and drag icons left of ‹ • Click ‹/› or press ⌥⌘B to toggle"
                            ))
                            .font(.system(size: FS.caption))
                            .foregroundColor(Tone.muted)
                        }
                        Spacer()
                        Toggle("", isOn: $menuBarHider.isEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                    if menuBarHider.isEnabled {
                        HStack {
                            SelectableChipButton(
                                menuBarHider.isCollapsed ? tr("Đang ẩn — Bấm để mở (⌥⌘B)", "Hidden — Click to Expand (⌥⌘B)") : tr("Đang hiện — Bấm để ẩn (⌥⌘B)", "Visible — Click to Hide (⌥⌘B)"),
                                isSelected: menuBarHider.isCollapsed
                            ) {
                                menuBarHider.toggleCollapse()
                            }
                            Spacer()
                        }
                    }
        }
        .padding(10)
        .cardBackground()
    }

    private var quickMacActionsCard: some View {
        // Quick Mac Actions Card
        VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "bolt.circle.fill")
                            .foregroundColor(Tone.warn)
                        Text(tr("Thao tác nhanh Mac", "Mac Quick Actions"))
                            .font(.system(size: FS.title, weight: .semibold))
                        Spacer()
                    }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                        UniformChoiceTile(
                            quickActions.showHiddenFiles ? tr("Đang hiện file ẩn", "Hidden Files: ON") : tr("Hiện tệp ẩn", "Show Hidden Files"),
                            icon: quickActions.showHiddenFiles ? "eye.fill" : "eye",
                            isSelected: quickActions.showHiddenFiles
                        ) {
                            quickActions.toggleHiddenFiles()
                        }
                        UniformActionButton(tr("Làm sạch DNS", "Flush DNS"), icon: "network", tint: .primary) {
                            quickActions.flushDNSCache()
                        }
                        UniformActionButton(tr("Khởi động lại Finder", "Restart Finder"), icon: "arrow.clockwise", tint: .primary) {
                            quickActions.restartFinder()
                        }
                        UniformActionButton(tr("Tắt màn hình", "Sleep Display"), icon: "moon.fill", tint: .primary) {
                            quickActions.sleepDisplayNow()
                        }
                        UniformActionButton(tr("Khóa phím lau máy (30s)", "Clean Keys (30s)"), icon: "sparkles", tint: .cyan) {
                            cleanMode.startCleaning(seconds: 30)
                        }
                        UniformActionButton(tr("Khóa phím lau máy (60s)", "Clean Keys (60s)"), icon: "sparkles", tint: .cyan) {
                            cleanMode.startCleaning(seconds: 60)
                        }
                    }
                    if let status = quickActions.statusMessage {
                        Text(status)
                            .font(.system(size: FS.caption))
                            .foregroundColor(Tone.good)
                    }
        }
        .padding(10)
        .cardBackground()
    }

    private var windowManagementCard: some View {
        // Window Management & Shortcuts Card
        VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "macwindow.on.rectangle")
                            .foregroundColor(Tone.accent)
                        Text(tr("Cửa sổ & Phím tắt", "Windows & Shortcuts"))
                            .font(.system(size: FS.title, weight: .semibold))
                        Spacer()
                        Button(tr("Chụp & Chú thích", "Annotate Shot")) {
                            ScreenshotManager.shared.captureInteractiveToClipboard()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        Button(tr("Phím tắt", "Shortcuts")) {
                            showShortcutEditor.toggle()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }

                    Toggle(tr("Chia cửa sổ nhanh (Rectangle)", "Window Snapping (Rectangle)"), isOn: $snap.isSnapEnabled)
                        .font(.system(size: FS.label))
                        .toggleStyle(.switch)
                        .controlSize(.small)

                    Toggle(tr("Chuyển cửa sổ trực quan (Alt+Tab)", "Window Switcher (Alt+Tab)"), isOn: $switcher.isEnabled)
                        .font(.system(size: FS.label))
                        .toggleStyle(.switch)
                        .controlSize(.small)

                    Toggle(tr("Cắt & Dán trong Finder (⌘X → ⌘V)", "Finder Cut & Paste (⌘X → ⌘V)"), isOn: $finderCutPaste.isEnabled)
                        .font(.system(size: FS.label))
                        .toggleStyle(.switch)
                        .controlSize(.small)

                    if showShortcutEditor {
                        Divider()
                        VStack(spacing: 4) {
                            ForEach(ShortcutAction.allCases) { action in
                                HStack {
                                    Text(action.title)
                                        .font(.system(size: FS.caption))
                                    Spacer()
                                    let titles = (shortcuts.configuration.bindings[action] ?? []).map(\.title).joined(separator: ", ")
                                    Button(titles.isEmpty ? tr("Gán phím", "Assign") : titles) {
                                        editingAction = action
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                    .font(.system(size: FS.caption, weight: .semibold, design: .monospaced))
                                }
                            }
                            HStack {
                                Spacer()
                                Button(tr("Khôi phục mặc định", "Reset Defaults")) {
                                    shortcuts.restoreAll()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                    }
        }
        .padding(10)
        .cardBackground()
    }
}

private struct AdBlockCardView: View {
    @ObservedObject var adBlock: AdBlockManager
    @State private var showWhitelist: Bool = false
    @State private var newDomain: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: adBlock.isEnabled ? "shield.checkered" : "shield.slash")
                    .foregroundColor(adBlock.isEnabled ? Tone.good : Tone.muted)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(tr("Chặn Quảng Cáo Toàn Máy (AdBlock)", "System-Wide AdBlocker"))
                            .font(.system(size: FS.title, weight: .semibold))
                        if adBlock.isEnabled && adBlock.blockedCount > 0 {
                            Text("\(AdBlockManager.formattedCount(adBlock.blockedCount))")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Tone.good.opacity(0.18)))
                                .foregroundColor(Tone.good)
                        }
                    }
                    Text(adBlock.level.subtitle)
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                        .lineLimit(1)
                }
                Spacer()
                if adBlock.isBusy {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.75)
                }
                Toggle("", isOn: Binding(
                    get: { adBlock.isEnabled },
                    set: { adBlock.setEnabled($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(adBlock.isBusy)
            }

            HStack(spacing: 6) {
                Text(tr("Mức lọc:", "Level:"))
                    .font(.system(size: FS.caption))
                    .foregroundColor(Tone.muted)
                Picker("", selection: Binding(
                    get: { adBlock.level },
                    set: { adBlock.setLevel($0) }
                )) {
                    ForEach(AdBlockLevel.allCases, id: \.self) { lvl in
                        Text(lvl.title).tag(lvl)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(adBlock.isBusy)
            }

            HStack(spacing: 6) {
                Text("DNS:")
                    .font(.system(size: FS.caption))
                    .foregroundColor(Tone.muted)
                Picker("", selection: Binding(
                    get: { adBlock.dnsMode },
                    set: { adBlock.setDNSMode($0) }
                )) {
                    ForEach(AdBlockDNSMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(adBlock.isBusy)
            }

            HStack(spacing: 6) {
                Button(action: { adBlock.refreshFilters() }) {
                    Label(tr("Cập nhật bộ lọc", "Update Filters"), systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(adBlock.isBusy)

                Button(action: { adBlock.flushDNSCache() }) {
                    Label(tr("Xả cache DNS", "Flush DNS"), systemImage: "bolt.horizontal")
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Spacer()

                Button(action: { showWhitelist.toggle() }) {
                    Text(tr("Ngoại lệ (\(adBlock.whitelist.count))", "Whitelist (\(adBlock.whitelist.count))"))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            if showWhitelist {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        TextField(tr("Nhập tên miền bỏ qua (vd: tiki.vn)", "Domain to allow (e.g. tiki.vn)"), text: $newDomain)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 10))
                            .onSubmit {
                                adBlock.addWhitelistDomain(newDomain)
                                newDomain = ""
                            }
                        Button(tr("Thêm", "Add")) {
                            adBlock.addWhitelistDomain(newDomain)
                            newDomain = ""
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                        .disabled(newDomain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if adBlock.whitelist.isEmpty {
                        Text(tr("Chưa có tên miền ngoại lệ nào.", "No whitelisted domains yet."))
                            .font(.system(size: 9.5))
                            .foregroundColor(Tone.muted)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                ForEach(adBlock.whitelist, id: \.self) { domain in
                                    HStack(spacing: 3) {
                                        Text(domain)
                                            .font(.system(size: 9.5, design: .monospaced))
                                        Button(action: { adBlock.removeWhitelistDomain(domain) }) {
                                            Image(systemName: "xmark.circle.fill")
                                                .font(.system(size: 9))
                                                .foregroundColor(Tone.muted)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                                }
                            }
                        }
                    }
                }
                .padding(7)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.035)))
            }

            if let msg = adBlock.statusMessage {
                Text(msg)
                    .font(.system(size: 10))
                    .foregroundColor(adBlock.statusIsError ? Tone.bad : Tone.good)
            }
        }
        .padding(10)
        .cardBackground()
    }
}

private struct DynamicIslandCardView: View {
    @ObservedObject var island: DynamicIslandManager

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "macbook.gen2")
                    .foregroundColor(island.isEnabled ? Tone.accent : Tone.muted)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(tr("Dynamic Island Tai Thỏ (SkyIsland)", "Dynamic Island Notch (SkyIsland)"))
                            .font(.system(size: FS.title, weight: .semibold))
                        if island.isEnabled {
                            Text("Live Lyrics")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Tone.accent.opacity(0.18)))
                                .foregroundColor(Tone.accent)
                        }
                    }
                    Text(tr("Biến tai thỏ Mac thành đảo kính mờ phát nhạc, chạy lời bài hát & phím tắt nhanh", "Liquid Glass Notch with Now Playing, Live Synced Lyrics & Quick Actions"))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Toggle("", isOn: $island.isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }

            if island.isEnabled {
                HStack(spacing: 6) {
                    Text(tr("Hiển thị:", "Mode:"))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                    Picker("", selection: $island.displayMode) {
                        ForEach(DynamicIslandDisplayMode.allCases, id: \.self) { m in
                            Text(m.title).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], alignment: .leading, spacing: 6) {
                    Toggle(tr("Lời bài hát đồng bộ", "Live Lyrics"), isOn: $island.showLyrics)
                        .font(.system(size: FS.caption))
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                    Toggle(tr("Rê chuột mở rộng", "Expand on Hover"), isOn: $island.expandOnHover)
                        .font(.system(size: FS.caption))
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                    Toggle(tr("Live Lock Screen", "Lock Screen Live"), isOn: $island.isLockScreenActivityEnabled)
                        .font(.system(size: FS.caption))
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                    Toggle(tr("Lịch họp Calendar", "Calendar"), isOn: $island.calendarMeetingEnabled)
                        .font(.system(size: FS.caption))
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                    Toggle(tr("Nhắc uống nước", "Hydration"), isOn: $island.hydrationReminderEnabled)
                        .font(.system(size: FS.caption))
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                    Toggle(tr("HUD Âm lượng/Sáng", "Vol/Bright HUD"), isOn: $island.volumeBrightnessHudEnabled)
                        .font(.system(size: FS.caption))
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                    Toggle(tr("Lịch Âm trên Notch", "Lunar on Notch"), isOn: $island.showLunarOnCollapsed)
                        .font(.system(size: FS.caption))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }

                // 5 Interactive Notch Mascots (NotchNeik)
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("Linh vật Notch tương tác (5 nhân vật):", "Interactive Notch Mascot:"))
                        .font(.system(size: FS.caption, weight: .semibold))
                        .foregroundColor(Tone.muted)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
                        ForEach(NotchMascotKind.allCases) { kind in
                            UniformChoiceTile(
                                kind.displayName,
                                isSelected: island.mascotKind == kind,
                                activeColor: kind == .off ? Tone.accent : kind.accentTint
                            ) {
                                withAnimation(.spring(response: 0.32, dampingFraction: 0.74)) {
                                    island.mascotKind = kind
                                }
                            }
                        }
                    }
                }

                // 5 Animated Border / Liquid Glass 2.0 Effect Selector
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("Hiệu ứng viền & Kính Lỏng 2.0:", "Liquid Glass 2.0 & Border Effect:"))
                        .font(.system(size: FS.caption, weight: .semibold))
                        .foregroundColor(Tone.muted)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                        ForEach(IslandBorderEffect.allCases) { eff in
                            UniformChoiceTile(
                                eff.displayName,
                                icon: eff.icon,
                                isSelected: island.borderEffect == eff,
                                activeColor: island.visualTheme.accentColor
                            ) {
                                withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) {
                                    island.borderEffect = eff
                                }
                            }
                        }
                    }
                }

                // Visual 12-Theme & Skin Swatch Gallery
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("12 Chủ đề & Skin phong cảnh:", "12 Visual Themes & Skins:"))
                        .font(.system(size: FS.caption, weight: .semibold))
                        .foregroundColor(Tone.muted)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                        ForEach(IslandVisualTheme.allCases) { t in
                            let selected = island.visualTheme == t
                            Button {
                                withAnimation(.spring(response: 0.36, dampingFraction: 0.76)) {
                                    island.visualTheme = t
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(LinearGradient(colors: [t.accentColor, t.secondaryGlow], startPoint: .topLeading, endPoint: .bottomTrailing))
                                        .frame(width: 9, height: 9)
                                        .shadow(color: t.accentColor.opacity(0.8), radius: 3)
                                    Text(t.displayName)
                                        .font(.system(size: 9.5, weight: selected ? .bold : .medium))
                                        .foregroundColor(.white.opacity(selected ? 1.0 : 0.84))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(LinearGradient(colors: t.backgroundTint, startPoint: .topLeading, endPoint: .bottomTrailing))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .stroke(
                                            selected
                                                ? LinearGradient(colors: [t.accentColor, t.secondaryGlow], startPoint: .leading, endPoint: .trailing)
                                                : LinearGradient(colors: [Color.white.opacity(0.14), Color.white.opacity(0.06)], startPoint: .leading, endPoint: .trailing),
                                            lineWidth: selected ? 1.5 : 0.7
                                        )
                                )
                                .shadow(color: selected ? t.accentColor.opacity(0.45) : .clear, radius: 5, y: 1)
                            }
                            .buttonStyle(TactileScaleButtonStyle(hoverGlow: t.accentColor))
                        }
                    }
                }

                HStack(spacing: 8) {
                    Text(tr("Độ mờ Glass:", "Glass Opacity:"))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                        .frame(width: 82, alignment: .leading)
                    Slider(value: $island.glassOpacity, in: 0.0...0.90)
                        .controlSize(.mini)
                    Text("\(Int((island.glassOpacity * 100).rounded()))%")
                        .font(.system(size: FS.caption, design: .monospaced))
                        .foregroundColor(Tone.muted)
                        .frame(width: 34, alignment: .trailing)
                }

                HStack(spacing: 8) {
                    Text(tr("Độ dài Tai Thỏ:", "Notch Width:"))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                        .frame(width: 92, alignment: .leading)
                    Slider(value: $island.collapsedWidthScale, in: 0.75...2.20, step: 0.05)
                        .controlSize(.mini)
                    Text("\(Int((island.collapsedWidthScale * 100).rounded()))%")
                        .font(.system(size: FS.caption, design: .monospaced))
                        .foregroundColor(Tone.muted)
                        .frame(width: 38, alignment: .trailing)
                }

                HStack(spacing: 8) {
                    Text(tr("Kích thước Popup:", "Popup Scale:"))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                        .frame(width: 92, alignment: .leading)
                    Slider(value: $island.islandScale, in: 0.75...1.70, step: 0.05)
                        .controlSize(.mini)
                    Text("\(Int((island.islandScale * 100).rounded()))%")
                        .font(.system(size: FS.caption, design: .monospaced))
                        .foregroundColor(Tone.muted)
                        .frame(width: 38, alignment: .trailing)
                }

                HStack(spacing: 12) {
                    Toggle(tr("Tự ẩn khi Fullscreen", "Hide in Fullscreen"), isOn: $island.hideInFullscreen)
                        .font(.system(size: FS.caption))
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                    Spacer()

                    Button(island.isExpanded ? tr("Thu gọn đảo", "Collapse") : tr("Mở thử đảo", "Preview Expand")) {
                        island.toggleExpanded()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
        }
        .padding(10)
        .cardBackground()
    }
}

private struct SkyAICardView: View {
    @ObservedObject var ai: SkyAIManager
    @State private var showSettings = false
    @State private var showAdvanced = false
    @State private var revealKey = false
    @State private var draftApiKey = ""
    @State private var draftModel = ""
    @State private var draftEndpoint = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .foregroundStyle(LinearGradient(colors: [.pink, Tone.accent, .cyan], startPoint: .topLeading, endPoint: .bottomTrailing))
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(tr("SkyAI — Trợ lý Tai Thỏ", "SkyAI — Notch Assistant"))
                            .font(.system(size: FS.title, weight: .semibold))
                        Text(ai.activeBrainBadge)
                            .font(.system(size: 8.5, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill((ai.hasConfiguredAI ? Tone.good : Tone.accent).opacity(0.18)))
                            .foregroundColor(ai.hasConfiguredAI ? Tone.good : Tone.accent)
                    }
                    Text(tr("Trò chuyện giọng nói Neural miễn phí, hỏi thời tiết/lịch/máy Mac, Apple Intelligence & AI Cloud", "Free Neural Voice Chat, Weather/Calendar/Mac Q&A, Apple Intelligence & Cloud AI"))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button(tr("Mở AI", "Open")) {
                    DynamicIslandManager.shared.openSkyAI(startVoice: false)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
            }

            // Voice & Personality Section (Works immediately with ZERO API Key!)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(tr("Giọng nói:", "Voice:"))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                    Picker("", selection: $ai.voicePreset) {
                        ForEach(SkyAIVoicePreset.allCases) { p in
                            Text(p.displayName).tag(p)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.mini)

                    Button(action: {
                        if ai.isSpeaking { ai.toggleSpeakLastResponse() }
                        else { ai.testSelectedVoice() }
                    }) {
                        Image(systemName: ai.isSpeaking ? "stop.fill" : "play.fill")
                            .font(.system(size: 9))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help(tr("Nghe thử giọng đọc đã chọn", "Preview selected voice"))
                }

                HStack(spacing: 6) {
                    Text(tr("Nguồn giọng:", "TTS Engine:"))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                    Picker("", selection: $ai.voiceEngineKind) {
                        ForEach(SkyAIVoiceEngineKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.mini)

                    Spacer()

                    Picker("", selection: $ai.personality) {
                        ForEach(SkyAIPersonality.allCases) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.mini)
                    .help(tr("Phong cách trả lời của SkyAI", "SkyAI conversation tone"))
                }

                HStack(spacing: 8) {
                    Toggle(tr("Tự đọc khi trò chuyện", "Auto-speak voice chat"), isOn: $ai.autoSpeakVoiceReplies)
                        .font(.system(size: FS.caption))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                    Spacer()
                    Toggle(tr("Tìm kiếm thực tế", "Live Web Search"), isOn: $ai.liveSearchEnabled)
                        .font(.system(size: FS.caption))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }

                HStack(spacing: 6) {
                    Text(tr("Thành phố thời tiết:", "Weather city:"))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                    TextField("Hà Nội", text: $ai.defaultCity)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 10))
                        .frame(maxWidth: 130)
                    Spacer()
                    if !SkyAIVoiceEngine.hasEnhancedVietnameseSystemVoice {
                        Button(tr("Tải giọng Offline đẹp", "Offline Voice")) {
                            SkyAIVoiceEngine.openMacOSSpokenContentSettings()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .help(tr("Mở Cài đặt Mac để tải gói giọng Linh Enhanced/Premium dùng khi mất mạng", "Open macOS settings to download Enhanced offline voice"))
                    }
                }

                // On-device Apple Intelligence toggle & real availability status
                VStack(alignment: .leading, spacing: 2) {
                    Toggle(
                        tr("Tận dụng Apple Intelligence trên máy (macOS 26+, miễn phí, offline)", "Use on-device Apple Intelligence (macOS 26+, free, offline)"),
                        isOn: $ai.useAppleIntelligence
                    )
                    .font(.system(size: FS.caption))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    Text(SkyAIAppleIntelligence.statusDescription)
                        .font(.system(size: 9))
                        .foregroundColor(SkyAIAppleIntelligence.isAvailableNow ? Tone.good : Tone.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.04)))

            HStack(spacing: 6) {
                Text(tr("Nguồn AI:", "Provider:"))
                    .font(.system(size: FS.caption))
                    .foregroundColor(Tone.muted)
                Picker("", selection: $ai.provider) {
                    ForEach(SkyAIProvider.allCases) { p in
                        Text(p.displayName).tag(p)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.mini)
                Spacer()
                Button(showSettings ? tr("Ẩn cài đặt", "Hide") : tr("Cài API Key", "API Key")) {
                    showSettings.toggle()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            if showSettings || !ai.hasConfiguredAI {
                VStack(alignment: .leading, spacing: 6) {
                    if ai.provider != .ollama {
                        HStack(spacing: 4) {
                            Group {
                                if revealKey {
                                    TextField(tr("Dán API Key (\(ai.provider.rawValue.uppercased()))...", "Paste API Key..."), text: $draftApiKey)
                                } else {
                                    SecureField(tr("Dán API Key (\(ai.provider.rawValue.uppercased()))...", "Paste API Key..."), text: $draftApiKey)
                                }
                            }
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 10.5))
                            .onSubmit { saveKeyNow() }

                            Button(action: { revealKey.toggle() }) {
                                Image(systemName: revealKey ? "eye.slash" : "eye")
                                    .font(.system(size: 10.5))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .help(revealKey ? tr("Ẩn Key", "Hide Key") : tr("Hiện Key", "Show Key"))

                            Button(tr("Dán", "Paste")) {
                                if let pasted = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
                                   !pasted.isEmpty {
                                    draftApiKey = pasted
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .help(tr("Dán nhanh API Key từ Clipboard", "Paste API Key from Clipboard"))
                        }
                    }

                    // Primary Save & Test + Free Key + optional Advanced toggle
                    HStack(spacing: 5) {
                        Button(action: saveKeyNow) {
                            HStack(spacing: 4) {
                                if case .testing = ai.connectionState {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "checkmark.shield.fill")
                                        .font(.system(size: 10))
                                }
                                Text(tr("Lưu & Kiểm tra", "Save & Test"))
                                    .font(.system(size: 10, weight: .semibold))
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                        .disabled({
                            if case .testing = ai.connectionState { return true }
                            return false
                        }())

                        if ai.provider == .gemini {
                            Button(tr("Lấy Key Free", "Free Key")) {
                                ai.openFreeGeminiKeyPage()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }

                        Spacer()

                        if ai.provider == .gemini || ai.provider == .openai {
                            Button(action: { showAdvanced.toggle() }) {
                                Text(showAdvanced ? tr("Ẩn nâng cao ▴", "Hide Advanced ▴") : tr("Nâng cao ▾", "Advanced ▾"))
                                    .font(.system(size: 9.5))
                                    .foregroundColor(Tone.muted)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // Connection status feedback
                    switch ai.connectionState {
                    case .idle:
                        if ai.hasConfiguredAI {
                            Text(tr("Đang dùng tự động: \(ai.modelName)", "Auto model: \(ai.modelName)"))
                                .font(.system(size: 9.5))
                                .foregroundColor(Tone.muted)
                        }
                    case .testing:
                        Text(tr("Đang kiểm tra kết nối & tự chọn model phù hợp...", "Testing connection & auto-selecting model..."))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundColor(Tone.accent)
                    case .connected(let resolved):
                        Label(
                            tr("Đã lưu & kết nối thành công • Tự động: \(resolved)", "Saved & connected • Model: \(resolved)"),
                            systemImage: "checkmark.circle.fill"
                        )
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(Tone.good)
                        .fixedSize(horizontal: false, vertical: true)
                    case .failed(let reason):
                        Label(reason, systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundColor(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // Model / Endpoint only shown when Advanced is expanded or for Ollama / Custom API
                    if showAdvanced || ai.provider == .ollama || ai.provider == .custom {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text("Model:")
                                    .font(.system(size: FS.caption))
                                    .foregroundColor(Tone.muted)
                                TextField(ai.provider.defaultModel, text: $draftModel)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 10, design: .monospaced))
                                    .onSubmit { saveKeyNow() }
                            }
                            if ai.provider == .ollama || ai.provider == .custom {
                                HStack(spacing: 6) {
                                    Text("URL:")
                                        .font(.system(size: FS.caption))
                                        .foregroundColor(Tone.muted)
                                    TextField(ai.provider.defaultEndpoint, text: $draftEndpoint)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 10, design: .monospaced))
                                        .onSubmit { saveKeyNow() }
                                }
                            }
                        }
                        .padding(.top, 2)
                    }
                }
            }
        }
        .padding(10)
        .cardBackground()
        .onAppear {
            syncDraftsFromManager()
        }
        .onChange(of: ai.provider) { _, newProvider in
            draftModel = newProvider.defaultModel
            draftEndpoint = newProvider.defaultEndpoint
        }
    }

    private func syncDraftsFromManager() {
        draftApiKey = ai.apiKey
        draftModel = ai.modelName
        draftEndpoint = ai.customEndpoint
    }

    private func saveKeyNow() {
        let modelToSave: String? = (showAdvanced || ai.provider == .ollama || ai.provider == .custom) ? draftModel : nil
        let endpointToSave: String? = (ai.provider == .ollama || ai.provider == .custom) ? draftEndpoint : nil
        ai.saveAndVerifyConfiguration(
            newApiKey: draftApiKey,
            customModel: modelToSave,
            endpoint: endpointToSave
        )
    }
}

private struct SkyLinkCardView: View {
    @ObservedObject var skyLink: SkyLinkManager
    @ObservedObject var webPortal: SkyLinkWebPortal = .shared
    @State private var handoffText: String = ""
    @State private var manualIP: String = ""
    @State private var showManualIP: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "laptopcomputer.and.iphone")
                    .foregroundColor(skyLink.isEnabled ? Tone.accent : Tone.muted)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(tr("SkyLink — Share File Mac / Win / Android / iOS", "SkyLink — Mac / Win / Android / iOS Share"))
                            .font(.system(size: FS.title, weight: .semibold))
                        if skyLink.isEnabled {
                            Text(skyLink.peers.isEmpty ? tr("Đang dò...", "Scanning...") : "\(skyLink.peers.count) PC")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill((skyLink.peers.isEmpty ? Tone.warn : Tone.good).opacity(0.18)))
                                .foregroundColor(skyLink.peers.isEmpty ? Tone.warn : Tone.good)
                        }
                    }
                    Text(tr("Copy–Paste 2 chiều (Văn bản & Ảnh), Handoff Web & Gửi Tệp mã hoá AES-256", "2-way Clipboard (Text & Image), Web Handoff & AES-256 File Drop"))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Toggle("", isOn: $skyLink.isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }

            if skyLink.isEnabled {
                HStack(spacing: 6) {
                    Text(tr("IP LAN của máy Mac:", "Mac LAN IP:"))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                    Text(skyLink.localLANIP)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(Tone.accent)
                    Button(tr("Chép", "Copy")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(skyLink.localLANIP, forType: .string)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    Spacer()
                }

                HStack(spacing: 6) {
                    Text(tr("Mã PIN 6 số (nhập khớp trên bản Windows):", "6-digit PIN (match on Windows):"))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                    TextField("123456", text: $skyLink.pairingPIN)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .frame(width: 76)
                    Button(action: { skyLink.regeneratePIN() }) {
                        Image(systemName: "dice")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help(tr("Tạo ngẫu nhiên mã PIN mới", "Generate new PIN"))

                    Spacer()

                    Button(tr("Nhập IP tay", "Manual IP")) {
                        showManualIP.toggle()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }

                if showManualIP {
                    HStack(spacing: 6) {
                        TextField(tr("IP máy Windows (vd: 192.168.1.25)", "Windows IP (e.g. 192.168.1.25)"), text: $manualIP)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 10))
                            .onSubmit {
                                skyLink.addManualPeer(ip: manualIP)
                                manualIP = ""
                            }
                        Button(tr("Kết nối", "Connect")) {
                            skyLink.addManualPeer(ip: manualIP)
                            manualIP = ""
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                    }
                }

                if !skyLink.peers.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(skyLink.peers) { peer in
                                HStack(spacing: 4) {
                                    Image(systemName: "pc")
                                        .font(.system(size: 9))
                                        .foregroundColor(Tone.good)
                                    Text("\(peer.name) (\(peer.host))")
                                        .font(.system(size: 9.5, weight: .medium))
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Tone.good.opacity(0.14)))
                            }
                        }
                    }
                }

                HStack(spacing: 6) {
                    TextField(tr("Gửi nhanh Link web sang Windows (Handoff)...", "Send Web URL to Windows (Handoff)..."), text: $handoffText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 10))
                        .onSubmit {
                            skyLink.sendHandoffURL(handoffText)
                            handoffText = ""
                        }
                    Button(tr("Gửi Link", "Send URL")) {
                        skyLink.sendHandoffURL(handoffText)
                        handoffText = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                    .disabled(handoffText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button(action: {
                        skyLink.pickAndSendFile(modalHook: SystemCleanerManager.shared.onModalPanelStateChange)
                    }) {
                        Label(tr("Gửi Tệp", "Send File"), systemImage: "paperplane.fill")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }

                if let status = skyLink.lastStatus {
                    Text(status)
                        .font(.system(size: 9.5))
                        .foregroundColor(Tone.accent)
                        .lineLimit(1)
                }

                Divider().opacity(0.4)

                // Web Drop Portal + QR Code for Android / iOS / iPad / Windows (zero app install)
                HStack(spacing: 6) {
                    Image(systemName: "qrcode")
                        .foregroundColor(webPortal.isRunning ? Tone.good : Tone.muted)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tr("Cổng QR chia sẻ Android / iOS / Windows", "QR Web Drop (Android / iOS / Windows)"))
                            .font(.system(size: FS.caption, weight: .semibold))
                        Text(tr("Quét QR bằng Camera điện thoại — gửi/nhận file & chữ không cần cài app", "Scan QR with phone camera — send/receive files & clipboard without app"))
                            .font(.system(size: 9))
                            .foregroundColor(Tone.muted)
                    }
                    Spacer()
                    Button(webPortal.isRunning ? tr("Tắt QR", "Stop QR") : tr("Bật QR", "Start QR")) {
                        webPortal.toggle()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }

                if webPortal.isRunning {
                    HStack(alignment: .top, spacing: 10) {
                        if let qr = webPortal.qrCodeImage(size: 96) {
                            Image(nsImage: qr)
                                .interpolation(.none)
                                .resizable()
                                .frame(width: 96, height: 96)
                                .padding(4)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white))
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            Text(webPortal.portalURLString)
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundColor(Tone.accent)
                                .textSelection(.enabled)
                                .lineLimit(2)
                            HStack(spacing: 5) {
                                Button(tr("Chọn tệp chia sẻ (\(webPortal.sharedFiles.count))", "Share Files (\(webPortal.sharedFiles.count))")) {
                                    webPortal.pickFilesToShare()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                if !webPortal.sharedFiles.isEmpty {
                                    Button(tr("Xoá DS", "Clear")) {
                                        webPortal.clearSharedFiles()
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                            }
                            if let msg = webPortal.lastPortalMessage {
                                Text(msg)
                                    .font(.system(size: 9))
                                    .foregroundColor(Tone.good)
                                    .lineLimit(2)
                            }
                        }
                    }
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
                }
            }
        }
        .padding(10)
        .cardBackground()
    }
}

private struct CameraRawXmpCardView: View {
    @ObservedObject var acr: CameraRawXmpManager
    @ObservedObject var shortcuts: ShortcutManager
    let onEditShortcut: () -> Void

    var body: some View {
        let shortcutLabel = (shortcuts.configuration.bindings[.cameraRawSaveXMP] ?? ShortcutAction.cameraRawSaveXMP.defaults)
            .map(\.title)
            .joined(separator: ",")
        let displayKey = shortcutLabel.isEmpty ? "⌥⇧S" : shortcutLabel

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "camera.aperture")
                    .foregroundColor(acr.isEnabled ? Tone.accent : Tone.muted)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("Lưu XMP Camera Raw (Không cần Done)", "Camera Raw XMP Quick Save"))
                        .font(.system(size: FS.title, weight: .semibold))
                    Text(tr("Chống mất màu khi văng Photoshop/Bridge • Dùng chung quyền Trợ năng", "Prevent lost edits on ACR crash • Shares SkyMyMac Accessibility"))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                        .lineLimit(1)
                }
                Spacer()
                Button(action: onEditShortcut) {
                    Label(displayKey, systemImage: "keyboard")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help(tr("Đổi phím tắt lưu XMP Camera Raw", "Customize Camera Raw XMP shortcut"))

                Toggle("", isOn: $acr.isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }

            if acr.isEnabled {
                HStack(spacing: 6) {
                    UniformActionButton(
                        tr("Lưu tất cả (\(displayKey))", "Save All (\(displayKey))"),
                        icon: "square.and.arrow.down.on.square.fill",
                        isPrimary: true,
                        tint: Tone.accent
                    ) {
                        acr.triggerManualSave(selectAll: true)
                    }
                    .disabled(acr.isSaving || acr.isCalibrating)

                    UniformActionButton(
                        tr("Chỉ ảnh này", "Current Only"),
                        icon: "photo",
                        tint: .primary
                    ) {
                        acr.triggerManualSave(selectAll: false)
                    }
                    .disabled(acr.isSaving || acr.isCalibrating)
                }

                HStack(spacing: 6) {
                    Toggle(
                        tr("Nhắc lưu định kỳ (chỉ lưu khi bấm OK):", "Periodic HUD reminder (confirm before save):"),
                        isOn: $acr.reminderEnabled
                    )
                    .font(.system(size: FS.caption))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    Spacer()
                }

                if acr.reminderEnabled {
                    HStack(spacing: 5) {
                        Text(tr("Chu kỳ nhắc:", "Interval:"))
                            .font(.system(size: FS.caption))
                            .foregroundColor(Tone.muted)
                        ForEach([2, 3, 5, 10], id: \.self) { mins in
                            SelectableChipButton("\(mins)p", isSelected: acr.intervalMinutes == mins) {
                                acr.intervalMinutes = mins
                            }
                        }
                        Spacer()
                    }
                }

                HStack(spacing: 10) {
                    Toggle(
                        tr("Phím tắt lưu TẤT CẢ (⌘A → XMP → ⌘⇧A)", "Hotkey saves ALL (⌘A → XMP → ⌘⇧A)"),
                        isOn: $acr.hotkeySaveAll
                    )
                    .font(.system(size: FS.caption))
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                    Spacer()

                    Toggle(tr("Âm báo", "Sound"), isOn: $acr.soundEnabled)
                        .font(.system(size: FS.caption))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }

                HStack(spacing: 6) {
                    Button(action: { acr.runManualCalibrate() }) {
                        Label(
                            acr.isCalibrating ? tr("Đang định vị…", "Calibrating…") : tr("Định vị nút ••• (3s)", "Calibrate ••• (3s)"),
                            systemImage: "scope"
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(acr.isSaving || acr.isCalibrating)

                    Button(action: {
                        acr.pickBackupFolder(modalHook: SystemCleanerManager.shared.onModalPanelStateChange)
                    }) {
                        Label(
                            acr.backupFolderPath.isEmpty
                                ? tr("Backup .xmp…", "Backup .xmp…")
                                : (acr.backupFolderPath as NSString).lastPathComponent,
                            systemImage: "folder.badge.plus"
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    if !acr.backupFolderPath.isEmpty {
                        Button(action: { acr.openBackupFolder() }) {
                            Image(systemName: "arrow.up.forward.square")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .help(tr("Mở thư mục .xmp_backup", "Open .xmp_backup folder"))
                    }
                    Spacer()
                }

                if !acr.statusMessage.isEmpty {
                    Text(acr.statusMessage)
                        .font(.system(size: 10))
                        .foregroundColor(Tone.good)
                        .lineLimit(2)
                }
            }
        }
        .padding(10)
        .cardBackground()
    }
}
