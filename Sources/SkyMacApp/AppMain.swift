import SwiftUI
import AppKit
import CoreGraphics
import SkyMacCore

private func displayReconfigCallback(
    display: CGDirectDisplayID,
    flags: CGDisplayChangeSummaryFlags,
    userInfo: UnsafeMutableRawPointer?
) {
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            DisplayManager.shared.refreshDisplays()
        }
    }
}

@main
@MainActor
final class SkyMacApp: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var expandedWindow: NSWindow?
    private var popoverOutsideClickMonitor: Any?
    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var lastSleepDate: Date?
    private var isModalPanelOpen: Bool = false
    private let baseMenuBarIcon: NSImage = SkyMacApp.makeMenuBarIcon()
    private var lastMenuBarRenderKey: String = ""

    private let modules: [any SkyModule] = [
        PermissionsManager.shared,
        AppUpdaterManager.shared,
        DisplayManager.shared,
        VirtualDisplayManager.shared,
        ClipboardManager.shared,
        WindowSnapManager.shared,
        WindowSwitcherManager.shared,
        SystemMonitorManager.shared,
        DiskSpeedManager.shared,
        NTFSManager.shared,
        AudioDeviceManager.shared,
        KeyboardBacklightManager.shared,
        PowerTimerManager.shared,
        NetworkMonitorManager.shared,
        ProcessMonitorManager.shared,
        BatteryManager.shared,
        AirPodsManager.shared,
        BluetoothBatteryManager.shared,
        SkyAIManager.shared,
        FanManager.shared,
        CaffeinateManager.shared,
        EyeCareManager.shared,
        FinderCutPasteManager.shared,
        MouseBoostManager.shared,
        DropShelfManager.shared,
        PinScreenshotManager.shared,
        CleanModeManager.shared,
        HUDToastManager.shared,
        ScreenOCRManager.shared,
        ColorPickerManager.shared,
        ImageToolsManager.shared,
        ScreenRecorderManager.shared,
        CameraRawXmpManager.shared,
        DynamicIslandManager.shared,
        AdBlockManager.shared,
        SkyLinkManager.shared,
        VietnameseInputManager.shared,
        MouseFixManager.shared,
        MenuBarHiderManager.shared,
        QuickActionsManager.shared,
        ScreenshotManager.shared,
        SystemCleanerManager.shared,
        KeyInterceptor.shared
    ]

    static func main() {
        let app = NSApplication.shared
        let delegate = SkyMacApp()
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        installStandardEditMenu()
        AppThemeManager.shared.applyAppIcon()

        let pop = NSPopover()
        pop.contentSize = NSSize(width: 380, height: 570)
        pop.behavior = .transient
        pop.delegate = self
        let popHosting = NSHostingController(rootView: MainView(isExpandedWindow: false, onExpandWindow: { [weak self] in
            self?.openExpandedWindow()
        }))
        popHosting.sizingOptions = []
        popHosting.preferredContentSize = NSSize(width: 380, height: 570)
        pop.contentViewController = popHosting
        popover = pop

        SystemCleanerManager.shared.onModalPanelStateChange = { [weak self] isModal in
            guard let self else { return }
            self.isModalPanelOpen = isModal
            self.popover?.behavior = isModal ? .applicationDefined : .transient
        }
        AirPodsManager.shared.onTemporaryExternalFocusChange = { [weak self] isBusy in
            guard let self else { return }
            let wasPopoverShown = self.popover?.isShown == true
            self.isModalPanelOpen = isBusy
            self.popover?.behavior = isBusy ? .applicationDefined : .transient
            if !isBusy && wasPopoverShown {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    NSApp.activate(ignoringOtherApps: true)
                    self?.popover?.contentViewController?.view.window?.makeKeyAndOrderFront(nil)
                }
            }
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = Self.makeMenuBarIcon()
            button.image?.isTemplate = true
            button.toolTip = "SkyMyMac"
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.action = #selector(togglePopover)
            button.target = self
        }

        AccessibilityRecovery.handleLaunch()
        wireKeyInterceptor()
        SystemMonitorManager.shared.onStatsUpdate = { [weak self] in
            self?.refreshMenuBarTitle()
        }
        NetworkMonitorManager.shared.onStatsUpdate = { [weak self] in
            self?.refreshMenuBarTitle()
        }

        modules.forEach { $0.start() }
        CGDisplayRegisterReconfigurationCallback(displayReconfigCallback, nil)
        registerCentralSleepWakeObservers()
        refreshMenuBarTitle()
        SkyLogger.log("SkyMyMac v\(SkyLogger.appVersion) launched successfully.")
    }

    func applicationWillTerminate(_ notification: Notification) {
        let nc = NSWorkspace.shared.notificationCenter
        if let s = sleepObserver { nc.removeObserver(s); sleepObserver = nil }
        if let w = wakeObserver { nc.removeObserver(w); wakeObserver = nil }
        removePopoverOutsideMonitor()
        CGDisplayRemoveReconfigurationCallback(displayReconfigCallback, nil)
        SkyLinkWebPortal.shared.stop()
        KeyInterceptor.shared.stop()
        modules.reversed().forEach { $0.stop() }
    }

    private func registerCentralSleepWakeObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        sleepObserver = nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.lastSleepDate = Date()
                self.modules.forEach { $0.willSleep() }
            }
        }
        wakeObserver = nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let slept = self.lastSleepDate.map { max(0, Date().timeIntervalSince($0)) } ?? 0
                self.lastSleepDate = nil
                self.modules.forEach { $0.didWake(sleepDuration: slept) }
                KeyInterceptor.shared.ensureTapEnabled()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    DisplayManager.shared.refreshDisplays()
                }
            }
        }
    }

    /// Accessory (LSUIElement) apps have no default MainMenu, which disables ⌘V / ⌘C / ⌘X / ⌘A / ⌘Z
    /// inside SwiftUI TextField & SecureField controls. Installing a minimal hidden Edit menu restores them.
    private func installStandardEditMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit SkyMyMac", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            DisplayManager.shared.refreshDisplays()
            popover.contentSize = NSSize(width: 380, height: 570)
            popover.contentViewController?.preferredContentSize = NSSize(width: 380, height: 570)
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func popoverDidShow(_ notification: Notification) {
        installPopoverOutsideMonitor()
        syncUIVisibility()
    }

    func popoverDidClose(_ notification: Notification) {
        removePopoverOutsideMonitor()
        syncUIVisibility()
    }

    private func installPopoverOutsideMonitor() {
        removePopoverOutsideMonitor()
        popoverOutsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.popover.isShown, !self.isModalPanelOpen else { return }
                let mouseLoc = NSEvent.mouseLocation
                if let btnWin = self.statusItem?.button?.window, btnWin.frame.contains(mouseLoc) {
                    return
                }
                if let popWin = self.popover.contentViewController?.view.window, popWin.frame.contains(mouseLoc) {
                    return
                }
                self.popover.performClose(nil)
            }
        }
    }

    private func removePopoverOutsideMonitor() {
        if let monitor = popoverOutsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            popoverOutsideClickMonitor = nil
        }
    }

    private func syncUIVisibility() {
        let isAnySurfaceOpen = popover.isShown || (expandedWindow?.isVisible == true)
        modules.forEach { $0.setPopoverVisible(isAnySurfaceOpen) }
    }

    private func openExpandedWindow() {
        popover.performClose(nil)
        if let win = expandedWindow {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            syncUIVisibility()
            return
        }
        let hosting = NSHostingController(rootView: MainView(isExpandedWindow: true, onExpandWindow: nil))
        hosting.sizingOptions = []
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "SkyMyMac"
        win.titlebarAppearsTransparent = true
        win.isOpaque = false
        win.backgroundColor = .clear
        win.contentViewController = hosting
        win.setContentSize(NSSize(width: 680, height: 680))
        win.contentMinSize = NSSize(width: 560, height: 560)
        win.isReleasedWhenClosed = false
        win.center()
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: win,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async {
                self?.syncUIVisibility()
            }
        }
        expandedWindow = win
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        syncUIVisibility()
    }

    private func refreshMenuBarTitle() {
        guard let button = statusItem?.button else { return }
        let sys = SystemMonitorManager.shared
        let net = NetworkMonitorManager.shared

        var parts: [String] = []
        if let sysText = sys.formattedMenuBarSummary() {
            parts.append(sysText)
        }
        if let netText = net.formattedMenuBarSummary() {
            parts.append(netText)
        }
        let nextTitle = parts.isEmpty ? "" : (" " + parts.joined(separator: " · "))
        let compactKey: String
        if sys.compactMenuBarMode && (sys.showCPURAMMenuBar || (sys.showGPUMenuBar && sys.hasGPU)) {
            compactKey = "C\(Int(sys.cpuUsagePercent.rounded()))-R\(Int(sys.ramUsagePercent.rounded()))-G\(Int(sys.gpuUsagePercent.rounded()))-\(sys.showCPURAMMenuBar)-\(sys.showGPUMenuBar)"
        } else {
            compactKey = "icon-only"
        }
        let renderKey = "\(compactKey)|\(nextTitle)"
        guard renderKey != lastMenuBarRenderKey else { return }
        lastMenuBarRenderKey = renderKey

        let baseIcon = baseMenuBarIcon
        if let badge = sys.renderCompactMenuBarImage() {
            let spacing: CGFloat = 5
            let combinedSize = NSSize(
                width: baseIcon.size.width + spacing + badge.size.width,
                height: 18
            )
            let combined = NSImage(size: combinedSize, flipped: false) { _ in
                baseIcon.draw(in: NSRect(origin: .zero, size: baseIcon.size))
                badge.draw(in: NSRect(
                    x: baseIcon.size.width + spacing,
                    y: 0,
                    width: badge.size.width,
                    height: badge.size.height
                ))
                return true
            }
            combined.isTemplate = true
            button.image = combined
        } else {
            button.image = baseIcon
        }

        if !nextTitle.isEmpty {
            button.title = nextTitle
            button.imagePosition = .imageLeading
        } else {
            button.title = ""
            button.imagePosition = .imageOnly
        }
    }

    private static func makeMenuBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let box = rect.insetBy(dx: 1.5, dy: 1.5)
            let outline = NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4)
            outline.lineWidth = 1.4
            NSColor.labelColor.setStroke()
            outline.stroke()

            let cx = rect.midX
            let cy = rect.midY
            let bolt = NSBezierPath()
            bolt.move(to: NSPoint(x: cx + 0.7, y: cy + 4.8))
            bolt.line(to: NSPoint(x: cx - 3.0, y: cy - 0.3))
            bolt.line(to: NSPoint(x: cx - 0.2, y: cy - 0.3))
            bolt.line(to: NSPoint(x: cx - 0.8, y: cy - 4.8))
            bolt.line(to: NSPoint(x: cx + 3.0, y: cy + 0.4))
            bolt.line(to: NSPoint(x: cx + 0.1, y: cy + 0.4))
            bolt.close()
            NSColor.labelColor.setFill()
            bolt.fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    private func wireKeyInterceptor() {
        let interceptor = KeyInterceptor.shared
        interceptor.onBrightnessKey = { increase in
            DisplayManager.shared.adjustCursorDisplayBrightness(increase: increase)
        }
        interceptor.onClipboardHUDKey = { keyCode, flags in
            ClipboardManager.shared.handleHUDKey(keyCode, flags: flags)
        }
        interceptor.onWindowSwitcherKey = { keyCode, flags, isFlagsChanged in
            WindowSwitcherManager.shared.handleKey(keyCode, flags: flags, isFlagsChanged: isFlagsChanged)
        }
        interceptor.onFinderCutCopyPaste = { keyCode in
            FinderCutPasteManager.shared.handleKey(keyCode: keyCode)
        }
        interceptor.onVietnameseKey = { proxy, event, keyCode, flags in
            VietnameseInputManager.shared.handleKeyEvent(proxy: proxy, event: event, keyCode: keyCode, flags: flags)
        }
        interceptor.onMouseDown = {
            VietnameseInputManager.shared.resetBuffer()
        }
        interceptor.onRightMouseDown = { event in
            MouseBoostManager.shared.handleRightMouseDown(event)
        }
        interceptor.onFlagsChanged = { flags in
            PinScreenshotManager.shared.handleModifierFlagsChanged(flags)
        }
        interceptor.onCleanModeUnlock = {
            CleanModeManager.shared.unlock()
        }
        interceptor.onScrollWheel = { event in
            MouseFixManager.shared.handleScrollEvent(event)
        }
        interceptor.onOtherMouseDown = { event in
            if MouseBoostManager.shared.handleMiddleMouseDown(event) {
                return true
            }
            return MouseFixManager.shared.handleOtherMouseDown(event)
        }
        interceptor.onMissionControlChord = {
            let mcURL = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
            NSWorkspace.shared.openApplication(at: mcURL, configuration: NSWorkspace.OpenConfiguration())
        }
        interceptor.onShortcut = { [weak self] match in
            switch match.action {
            case .clipboard:
                guard ClipboardManager.shared.isMonitoringEnabled else { return false }
                DispatchQueue.main.async { ClipboardManager.shared.toggleHUDFromHotKey() }
                return true
            case .switchWindows:
                guard WindowSwitcherManager.shared.isEnabled else { return false }
                DispatchQueue.main.async { WindowSwitcherManager.shared.handleShortcut(reversed: match.reversed) }
                return true
            case .screenshot:
                DispatchQueue.main.async {
                    self?.popover.performClose(nil)
                    ScreenshotManager.shared.captureInteractiveToClipboard()
                }
                return true
            case .pinScreenshot:
                DispatchQueue.main.async {
                    self?.popover.performClose(nil)
                    PinScreenshotManager.shared.captureAndPin()
                }
                return true
            case .ocrCapture:
                DispatchQueue.main.async {
                    self?.popover.performClose(nil)
                    ScreenOCRManager.shared.captureInteractiveAndRecognize()
                }
                return true
            case .ocrTranslate:
                DispatchQueue.main.async {
                    self?.popover.performClose(nil)
                    ScreenOCRManager.shared.captureInteractiveAndTranslate()
                }
                return true
            case .colorPicker:
                DispatchQueue.main.async {
                    self?.popover.performClose(nil)
                    ColorPickerManager.shared.pickScreenColor()
                }
                return true
            case .screenRecord:
                DispatchQueue.main.async {
                    self?.popover.performClose(nil)
                    ScreenRecorderManager.shared.toggleRecordingShortcut()
                }
                return true
            case .cameraRawSaveXMP:
                guard CameraRawXmpManager.shared.hasOpenCameraRawWindow() else { return false }
                DispatchQueue.main.async {
                    CameraRawXmpManager.shared.triggerHotkeySave()
                }
                return true
            case .dropShelf:
                DispatchQueue.main.async { DropShelfManager.shared.toggleShelf() }
                return true
            case .micMute:
                DispatchQueue.main.async { AudioDeviceManager.shared.toggleMicMute() }
                return true
            case .mouseBoostMenu:
                DispatchQueue.main.async { MouseBoostManager.shared.presentContextMenuAtCursor() }
                return true
            case .mouseBoostArchive:
                DispatchQueue.main.async { MouseBoostManager.shared.compressFinderSelectionNow() }
                return true
            case .cleanKeyboard:
                DispatchQueue.main.async { CleanModeManager.shared.toggleLock() }
                return true
            case .toggleVietnamese:
                DispatchQueue.main.async { VietnameseInputManager.shared.toggleEnabled() }
                return true
            case .menuBarHider:
                DispatchQueue.main.async { MenuBarHiderManager.shared.toggleCollapse() }
                return true
            case .restorePrimaryDisplay:
                DispatchQueue.main.async { DisplayManager.shared.restorePrimaryDisplay() }
                return true
            case .leftHalf: DispatchQueue.main.async { WindowSnapManager.shared.perform(.leftHalf) }; return true
            case .rightHalf: DispatchQueue.main.async { WindowSnapManager.shared.perform(.rightHalf) }; return true
            case .topHalf: DispatchQueue.main.async { WindowSnapManager.shared.perform(.topHalf) }; return true
            case .bottomHalf: DispatchQueue.main.async { WindowSnapManager.shared.perform(.bottomHalf) }; return true
            case .topLeft: DispatchQueue.main.async { WindowSnapManager.shared.perform(.topLeft) }; return true
            case .topRight: DispatchQueue.main.async { WindowSnapManager.shared.perform(.topRight) }; return true
            case .bottomLeft: DispatchQueue.main.async { WindowSnapManager.shared.perform(.bottomLeft) }; return true
            case .bottomRight: DispatchQueue.main.async { WindowSnapManager.shared.perform(.bottomRight) }; return true
            case .maximize: DispatchQueue.main.async { WindowSnapManager.shared.perform(.maximize) }; return true
            case .center: DispatchQueue.main.async { WindowSnapManager.shared.perform(.center) }; return true
            case .restoreWindow: DispatchQueue.main.async { WindowSnapManager.shared.perform(.restore) }; return true
            case .nextDisplay: DispatchQueue.main.async { WindowSnapManager.shared.perform(.nextDisplay) }; return true
            case .previousDisplay: DispatchQueue.main.async { WindowSnapManager.shared.perform(.previousDisplay) }; return true
            }
        }
    }
}
