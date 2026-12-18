import AppKit
import ApplicationServices
import Combine
import SwiftUI

// MARK: - Camera Raw Window Model & Outcome

public struct ACRWindowInfo: @unchecked Sendable {
    public let pid: pid_t
    public let appElement: AXUIElement
    public let windowElement: AXUIElement
    public let appName: String
    public let windowTitle: String
    public let frame: CGRect
    /// Dynamically computed horizontal center of Camera Raw's right-hand vertical tool rail (logical points)
    public let rightRailCenterX: Double
}

public enum ACRSaveOutcome: String, Sendable {
    case saved
    case upToDate
    case notInCameraRaw
    case permissionDenied
    case menuNotFound
}

// MARK: - XMP Rolling Backup Watcher

public final class XmpBackupWatcher: @unchecked Sendable {
    private var timer: Timer?
    private var seenHashes: [String: String] = [:]
    private let maxVersionsPerFile = 10
    private let lock = NSLock()
    private let folderPathProvider: () -> String?

    public init(folderPathProvider: @escaping () -> String?) {
        self.folderPathProvider = folderPathProvider
    }

    public func start() {
        stop()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.timer?.invalidate()
            self.timer = Timer.scheduledTimer(withTimeInterval: 8.0, repeats: true) { [weak self] _ in
                self?.scanAsync()
            }
            self.scanAsync()
        }
    }

    public func stop() {
        DispatchQueue.main.async { [weak self] in
            self?.timer?.invalidate()
            self?.timer = nil
        }
    }

    public func resetCache() {
        lock.lock()
        seenHashes.removeAll()
        lock.unlock()
    }

    public func scanAsync() {
        guard let folderPath = folderPathProvider(), !folderPath.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.scanOnce(folderPath: folderPath)
        }
    }

    public func scanOnce(folderPath: String) {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: folderPath, isDirectory: &isDir), isDir.boolValue else { return }
        guard let items = try? fm.contentsOfDirectory(atPath: folderPath) else { return }

        let backupDir = (folderPath as NSString).appendingPathComponent(".xmp_backup")
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd_HHmmss"

        for name in items {
            guard name.lowercased().hasSuffix(".xmp") else { continue }
            let fullPath = (folderPath as NSString).appendingPathComponent(name)
            guard let attrs = try? fm.attributesOfItem(atPath: fullPath),
                  let modDate = attrs[.modificationDate] as? Date,
                  let size = attrs[.size] as? NSNumber else { continue }

            let fingerprint = "\(Int64(modDate.timeIntervalSince1970 * 1000))_\(size.int64Value)"
            lock.lock()
            let prev = seenHashes[fullPath]
            if prev == fingerprint {
                lock.unlock()
                continue
            }
            let isFirstSeen = (prev == nil)
            seenHashes[fullPath] = fingerprint
            lock.unlock()

            try? fm.createDirectory(atPath: backupDir, withIntermediateDirectories: true)
            let stem = (name as NSString).deletingPathExtension
            let existingBackups = ((try? fm.contentsOfDirectory(atPath: backupDir)) ?? [])
                .filter { $0.hasPrefix(stem + "_") && $0.lowercased().hasSuffix(".xmp") }
                .sorted()

            if isFirstSeen && !existingBackups.isEmpty { continue }

            let stamp = df.string(from: Date())
            let destName = "\(stem)_\(stamp).xmp"
            let destPath = (backupDir as NSString).appendingPathComponent(destName)
            if !fm.fileExists(atPath: destPath) {
                try? fm.copyItem(atPath: fullPath, toPath: destPath)
            }

            let updated = ((try? fm.contentsOfDirectory(atPath: backupDir)) ?? [])
                .filter { $0.hasPrefix(stem + "_") && $0.lowercased().hasSuffix(".xmp") }
                .sorted()
            if updated.count > maxVersionsPerFile {
                for old in updated.prefix(updated.count - maxVersionsPerFile) {
                    try? fm.removeItem(atPath: (backupDir as NSString).appendingPathComponent(old))
                }
            }
        }
    }
}

// MARK: - Non-Intrusive Floating Reminder HUD Panel

@MainActor
final class ACRReminderHUD {
    private var panel: NSPanel?
    private var titleLabel: NSTextField?
    private var subtitleLabel: NSTextField?
    private var saveAllButton: NSButton?

    var onSaveAll: (() -> Void)?
    var onSaveCurrent: (() -> Void)?
    var onSnooze: (() -> Void)?

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    func show(minutesElapsed: Int, shortcutTitle: String) {
        if panel == nil {
            buildPanel()
        }
        titleLabel?.stringValue = tr(
            "Nhắc lưu màu Camera Raw (\(minutesElapsed) phút)",
            "Camera Raw XMP Reminder (\(minutesElapsed)m)"
        )
        subtitleLabel?.stringValue = tr(
            "Bấm để lưu XMP không cần Done — hoặc nhấn \(shortcutTitle) bất cứ lúc nào.",
            "Click to save XMP without closing Done — or press \(shortcutTitle) anytime."
        )
        saveAllButton?.title = tr("Lưu tất cả (\(shortcutTitle))", "Save All (\(shortcutTitle))")
        positionTopRight()
        panel?.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func buildPanel() {
        let width: CGFloat = 348
        let height: CGFloat = 114
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        p.isReleasedWhenClosed = false
        p.isFloatingPanel = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.isMovableByWindowBackground = true
        p.backgroundColor = NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.15, alpha: 0.96)
        p.hasShadow = true
        p.hidesOnDeactivate = false

        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        root.wantsLayer = true
        root.layer?.cornerRadius = 12
        root.layer?.borderWidth = 1
        root.layer?.borderColor = NSColor(calibratedRed: 0.22, green: 0.48, blue: 0.88, alpha: 0.80).cgColor

        let title = NSTextField(labelWithString: "Nhắc lưu màu Camera Raw")
        title.frame = NSRect(x: 14, y: 82, width: width - 28, height: 20)
        title.font = NSFont.boldSystemFont(ofSize: 13)
        title.textColor = .white
        root.addSubview(title)
        self.titleLabel = title

        let sub = NSTextField(labelWithString: "Bấm để lưu XMP không cần Done.")
        sub.frame = NSRect(x: 14, y: 54, width: width - 28, height: 26)
        sub.font = NSFont.systemFont(ofSize: 11)
        sub.textColor = NSColor(calibratedWhite: 0.78, alpha: 1)
        sub.maximumNumberOfLines = 2
        root.addSubview(sub)
        self.subtitleLabel = sub

        let btnAll = NSButton(title: "Lưu tất cả (⌥⇧S)", target: self, action: #selector(handleSaveAll))
        btnAll.bezelStyle = .rounded
        btnAll.contentTintColor = .white
        btnAll.bezelColor = NSColor.systemBlue
        btnAll.frame = NSRect(x: 12, y: 12, width: 144, height: 30)
        root.addSubview(btnAll)
        self.saveAllButton = btnAll

        let btnOne = NSButton(title: tr("Chỉ ảnh này", "Current Only"), target: self, action: #selector(handleSaveCurrent))
        btnOne.bezelStyle = .rounded
        btnOne.frame = NSRect(x: 160, y: 12, width: 96, height: 30)
        root.addSubview(btnOne)

        let btnLater = NSButton(title: tr("Để sau", "Later"), target: self, action: #selector(handleSnooze))
        btnLater.bezelStyle = .rounded
        btnLater.frame = NSRect(x: 260, y: 12, width: 76, height: 30)
        root.addSubview(btnLater)

        p.contentView = root
        self.panel = p
    }

    private func positionTopRight() {
        guard let p = panel else { return }
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else { return }
        let x = visible.maxX - p.frame.width - 18
        let y = visible.maxY - p.frame.height - 18
        p.setFrameOrigin(NSPoint(x: x, y: y))
    }

    @objc private func handleSaveAll() {
        hide()
        onSaveAll?()
    }

    @objc private func handleSaveCurrent() {
        hide()
        onSaveCurrent?()
    }

    @objc private func handleSnooze() {
        hide()
        onSnooze?()
    }
}

// MARK: - Camera Raw Safe Accessibility Controller (Zero-Escape Guarantee)

public enum CameraRawXmpController {
    private static let exportMenuTitles = [
        "Export Settings to XMP",
        "Xuất cài đặt sang XMP"
    ]

    public static func hasAccessibilityPermission(prompt: Bool = false) -> Bool {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(opts)
    }

    public static func secondsSinceLastInput() -> Double {
        let types: [CGEventType] = [.mouseMoved, .leftMouseDown, .leftMouseDragged, .keyDown, .scrollWheel]
        return types
            .map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }
            .min() ?? 9999
    }

    public static func isMainCameraRawTitle(_ title: String) -> Bool {
        guard title.localizedCaseInsensitiveContains("Camera Raw") else { return false }
        let blocked = ["Preferences", "Save", "Export", "Workflow", "Settings", "Preset", "Snapshot", "Progress"]
        for word in blocked {
            if title.localizedCaseInsensitiveContains(word) { return false }
        }
        return true
    }

    public static func isValidRightRailOffset(_ dxFromRight: Double) -> Bool {
        dxFromRight >= 4.0 && dxFromRight <= 55.0
    }

    public static func findCameraRawWindow(allowBackground: Bool = false, fallbackDxFromRight: Double = 19.0) -> ACRWindowInfo? {
        var candidates: [NSRunningApplication] = []
        if allowBackground {
            candidates = NSWorkspace.shared.runningApplications.filter { isAdobeHostApp($0) }
        } else if let front = NSWorkspace.shared.frontmostApplication, isAdobeHostApp(front) {
            candidates = [front]
        }

        for app in candidates {
            let appEl = AXUIElementCreateApplication(app.processIdentifier)
            var winEl: AXUIElement?
            if !allowBackground {
                var focusedRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &focusedRef) == .success,
                   let f = focusedRef {
                    winEl = (f as! AXUIElement)
                }
            } else {
                var winsRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &winsRef) == .success,
                   let wins = winsRef as? [AXUIElement] {
                    winEl = wins.first { w in
                        guard let t = copyStringAttr(w, kAXTitleAttribute) else { return false }
                        return isMainCameraRawTitle(t)
                    }
                }
            }

            guard let w = winEl,
                  let title = copyStringAttr(w, kAXTitleAttribute),
                  isMainCameraRawTitle(title),
                  let frame = copyFrame(w),
                  frame.width > 500, frame.height > 400 else {
                continue
            }

            let railX = computeRightRailCenterX(window: w, frame: frame, fallbackDx: fallbackDxFromRight)
            return ACRWindowInfo(
                pid: app.processIdentifier,
                appElement: appEl,
                windowElement: w,
                appName: app.localizedName ?? "Adobe",
                windowTitle: title,
                frame: frame,
                rightRailCenterX: railX
            )
        }
        return nil
    }

    private static func isAdobeHostApp(_ app: NSRunningApplication) -> Bool {
        let name = app.localizedName ?? ""
        let bid = app.bundleIdentifier ?? ""
        return name.localizedCaseInsensitiveContains("Photoshop")
            || name.localizedCaseInsensitiveContains("Bridge")
            || bid.localizedCaseInsensitiveContains("adobe.photoshop")
            || bid.localizedCaseInsensitiveContains("adobe.bridge")
    }

    private static func computeRightRailCenterX(window: AXUIElement, frame: CGRect, fallbackDx: Double) -> Double {
        var childrenRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(window, kAXChildrenAttribute as CFString, &childrenRef) == .success,
           let children = childrenRef as? [AXUIElement] {
            var bestScrollMaxX: Double = 0
            for el in children {
                guard copyStringAttr(el, kAXRoleAttribute) == (kAXScrollBarRole as String),
                      let f = copyFrame(el),
                      f.height > 150,
                      f.midX > frame.midX,
                      f.maxX < frame.maxX - 16,
                      f.maxX > frame.maxX - 70 else { continue }
                if Double(f.maxX) > bestScrollMaxX {
                    bestScrollMaxX = Double(f.maxX)
                }
            }
            if bestScrollMaxX > 0 {
                return (bestScrollMaxX + Double(frame.maxX)) / 2.0
            }
        }
        return Double(frame.maxX) - fallbackDx
    }

    /// Safely dismisses any open popup menu by clicking the neutral window titlebar.
    /// NEVER sends Escape key (Escape = Cancel in Camera Raw and closes the session!).
    private static func safeDismissMenu(info: ACRWindowInfo) {
        let titleBarNeutral = CGPoint(x: info.frame.midX, y: info.frame.minY + 12.0)
        postClick(at: titleBarNeutral)
        usleep(80_000)
    }

    /// Returns true if a numeric/text input box currently has keyboard focus
    public static func isTextFieldFocused(info: ACRWindowInfo) -> Bool {
        var focRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(info.appElement, kAXFocusedUIElementAttribute as CFString, &focRef) == .success,
              let foc = focRef else { return false }
        let role = copyStringAttr(foc as! AXUIElement, kAXRoleAttribute) ?? ""
        return role == (kAXTextFieldRole as String)
            || role == (kAXTextAreaRole as String)
            || role == (kAXComboBoxRole as String)
    }

    /// Waits until Camera Raw finishes writing XMP files (no progress dialog/sheet open and AX responsive)
    /// before restoring single-image selection via Cmd+Shift+A.
    private static func waitUntilCameraRawIdle(info: ACRWindowInfo, maxSeconds: Double = 12.0) {
        let deadline = Date().addingTimeInterval(maxSeconds)
        var consecutiveReady = 0
        usleep(280_000)
        while Date() < deadline {
            var focusedRef: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(info.appElement, kAXFocusedWindowAttribute as CFString, &focusedRef)
            if err == .success, let f = focusedRef,
               let title = copyStringAttr(f as! AXUIElement, kAXTitleAttribute),
               isMainCameraRawTitle(title),
               !hasProgressOrSheet(window: f as! AXUIElement) {
                consecutiveReady += 1
                if consecutiveReady >= 3 {
                    return
                }
            } else {
                consecutiveReady = 0
            }
            usleep(120_000)
        }
    }

    private static func hasProgressOrSheet(window: AXUIElement) -> Bool {
        var chRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXChildrenAttribute as CFString, &chRef) == .success,
              let children = chRef as? [AXUIElement] else { return false }
        for el in children {
            let role = copyStringAttr(el, kAXRoleAttribute) ?? ""
            if role == (kAXSheetRole as String) || role == (kAXProgressIndicatorRole as String) {
                return true
            }
        }
        return false
    }

    /// Triggers "Export Settings to XMP" via the right-rail "•••" button with strict menu verification.
    /// When selectAll is true: Cmd+A -> Export Settings to XMP -> waitUntilCameraRawIdle -> Cmd+Shift+A (x2 idempotent).
    public static func exportXMP(info: ACRWindowInfo, dyFromTop: Double, selectAll: Bool = true) -> ACRSaveOutcome {
        guard hasAccessibilityPermission(prompt: false) else { return .permissionDenied }

        if let app = NSRunningApplication(processIdentifier: info.pid), !app.isActive {
            app.activate()
            usleep(180_000)
        }

        guard let titleNow = copyStringAttr(info.windowElement, kAXTitleAttribute),
              isMainCameraRawTitle(titleNow) else {
            return .notInCameraRaw
        }

        let savedCursor = CGEvent(source: nil)?.location ?? .zero
        let clickPoint = CGPoint(
            x: info.rightRailCenterX,
            y: Double(info.frame.minY) + dyFromTop
        )

        // If user was typing in a numeric text box, click neutral titlebar once so Cmd+A targets the filmstrip
        if selectAll && isTextFieldFocused(info: info) {
            safeDismissMenu(info: info)
            usleep(80_000)
        }

        let didSelectAll = selectAll && !isTextFieldFocused(info: info)
        if didSelectAll {
            postKeyCombo(virtualKey: 0, flags: .maskCommand) // Cmd+A = Select All
            usleep(200_000)
        }

        postClick(at: clickPoint)

        var foundItem: AXUIElement?
        for _ in 0..<12 {
            usleep(45_000)
            if let item = locateExportXMPMenuItem(info: info, anchorClick: clickPoint) {
                foundItem = item
                break
            }
        }

        var didTriggerExport = false

        defer {
            if didSelectAll {
                if didTriggerExport {
                    waitUntilCameraRawIdle(info: info, maxSeconds: 12.0)
                } else {
                    usleep(120_000)
                }
                // Send Cmd+Shift+A twice (idempotent = Select only main image)
                postKeyCombo(virtualKey: 0, flags: [.maskCommand, .maskShift])
                usleep(180_000)
                postKeyCombo(virtualKey: 0, flags: [.maskCommand, .maskShift])
            }
            CGWarpMouseCursorPosition(savedCursor)
            CGAssociateMouseAndMouseCursorPosition(1)
        }

        guard let menuItem = foundItem else {
            safeDismissMenu(info: info)
            return .menuNotFound
        }

        var enabledRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(menuItem, kAXEnabledAttribute as CFString, &enabledRef) == .success,
           let enabled = enabledRef as? Bool, !enabled {
            safeDismissMenu(info: info)
            return .upToDate
        }

        let itemFrameBefore = copyFrame(menuItem)
        let pressErr = AXUIElementPerformAction(menuItem, kAXPressAction as CFString)
        usleep(120_000)

        let stillOpenAfterPress = locateExportXMPMenuItem(info: info, anchorClick: clickPoint) != nil
        if pressErr == .success && !stillOpenAfterPress {
            didTriggerExport = true
            return .saved
        }

        if let itemFrame = itemFrameBefore, itemFrame.width > 20, itemFrame.height > 8 {
            let itemCenter = CGPoint(x: itemFrame.midX, y: itemFrame.midY)
            postClick(at: itemCenter)
            didTriggerExport = true
            return .saved
        }

        safeDismissMenu(info: info)
        return .menuNotFound
    }

    private static func locateExportXMPMenuItem(info: ACRWindowInfo, anchorClick: CGPoint) -> AXUIElement? {
        let probeOffsets: [(Double, Double)] = [
            (-110, 60), (-110, 140), (-110, 220), (-110, -60), (-110, -140), (-180, 100)
        ]
        let systemWide = AXUIElementCreateSystemWide()
        for (ox, oy) in probeOffsets {
            let px = Float(anchorClick.x + ox)
            let py = Float(anchorClick.y + oy)
            for root in [info.appElement, systemWide] {
                var hitRef: AXUIElement?
                if AXUIElementCopyElementAtPosition(root, px, py, &hitRef) == .success, let hit = hitRef {
                    if let menu = enclosingMenu(of: hit), let item = findExportItemInMenu(menu) {
                        return item
                    }
                }
            }
        }

        for root in [systemWide, info.appElement] {
            var focRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(root, kAXFocusedUIElementAttribute as CFString, &focRef) == .success,
               let foc = focRef {
                let focEl = foc as! AXUIElement
                if let menu = enclosingMenu(of: focEl), let item = findExportItemInMenu(menu) {
                    return item
                }
            }
        }

        for root in [info.appElement, info.windowElement] {
            if let item = searchMenuTree(root, depth: 0) {
                return item
            }
        }
        return nil
    }

    private static func enclosingMenu(of element: AXUIElement) -> AXUIElement? {
        var cur: AXUIElement? = element
        for _ in 0..<5 {
            guard let el = cur else { return nil }
            let role = copyStringAttr(el, kAXRoleAttribute) ?? ""
            if role == (kAXMenuRole as String) { return el }
            var parentRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXParentAttribute as CFString, &parentRef) == .success,
               let p = parentRef {
                cur = (p as! AXUIElement)
            } else {
                return nil
            }
        }
        return nil
    }

    private static func findExportItemInMenu(_ menu: AXUIElement) -> AXUIElement? {
        var chRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menu, kAXChildrenAttribute as CFString, &chRef) == .success,
              let items = chRef as? [AXUIElement] else { return nil }

        var exportItem: AXUIElement?
        var hasKnownSibling = false
        for item in items {
            guard let title = copyStringAttr(item, kAXTitleAttribute) else { continue }
            for target in exportMenuTitles {
                if title.localizedCaseInsensitiveContains(target) {
                    exportItem = item
                }
            }
            if title.localizedCaseInsensitiveContains("Reset to Default")
                || title.localizedCaseInsensitiveContains("Save Settings")
                || title.localizedCaseInsensitiveContains("Load Settings")
                || title.localizedCaseInsensitiveContains("Update DNG") {
                hasKnownSibling = true
            }
        }
        return (exportItem != nil && hasKnownSibling) ? exportItem : nil
    }

    private static func searchMenuTree(_ root: AXUIElement, depth: Int) -> AXUIElement? {
        if depth > 4 { return nil }
        if copyStringAttr(root, kAXRoleAttribute) == (kAXMenuRole as String) {
            return findExportItemInMenu(root)
        }
        var chRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(root, kAXChildrenAttribute as CFString, &chRef) == .success,
           let children = chRef as? [AXUIElement] {
            for child in children {
                let role = copyStringAttr(child, kAXRoleAttribute) ?? ""
                if role == (kAXMenuRole as String) || role == (kAXWindowRole as String) || role == (kAXGroupRole as String) {
                    if let hit = searchMenuTree(child, depth: depth + 1) { return hit }
                }
            }
        }
        return nil
    }

    /// Visually locates the right-rail horizontal "•••" icon without trial-clicking (requires Screen Recording permission).
    public static func detectDotsYByVision(info: ACRWindowInfo) -> Double? {
        guard CGPreflightScreenCaptureAccess() else { return nil }
        let sx = Int(round(info.frame.maxX - 38))
        let sy = Int(round(info.frame.minY + 40))
        let sw = 36
        let sh = Int(round(min(600.0, Double(info.frame.height) - 100.0)))
        guard sh > 100 else { return nil }

        let tmpPath = "/tmp/skymymac-acr-rail-\(getpid()).png"
        defer { try? FileManager.default.removeItem(atPath: tmpPath) }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        proc.arguments = ["-x", "-t", "png", "-R\(sx),\(sy),\(sw),\(sh)", tmpPath]
        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            return nil
        }
        guard proc.terminationStatus == 0,
              let img = NSImage(contentsOfFile: tmpPath),
              let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else {
            return nil
        }
        let w = rep.pixelsWide
        let h = rep.pixelsHigh
        guard w > 10, h > 100 else { return nil }
        let scaleY = Double(h) / Double(sh)

        var bands: [(start: Int, end: Int)] = []
        var inBand = false
        var bandStart = 0
        for y in 0..<h {
            var maxLum = 0.0
            for x in (w / 6)..<(w - w / 6) {
                if let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) {
                    let lum = Double(c.redComponent + c.greenComponent + c.blueComponent) / 3.0
                    if lum > maxLum { maxLum = lum }
                }
            }
            if maxLum > 0.38 && !inBand {
                inBand = true
                bandStart = y
            } else if maxLum <= 0.38 && inBand {
                inBand = false
                bands.append((bandStart, y))
            }
        }

        for idx in 0..<bands.count {
            let b = bands[idx]
            let heightPt = Double(b.end - b.start) / scaleY
            guard heightPt >= 1.5 && heightPt <= 7.5 else { continue }
            let nextStart = (idx + 1 < bands.count) ? bands[idx + 1].start : h
            let gapBelowPt = Double(nextStart - b.end) / scaleY
            if gapBelowPt >= 80.0 {
                let midPt = (Double(b.start + b.end) / 2.0) / scaleY
                return 40.0 + midPt
            }
        }
        return nil
    }

    private static func copyStringAttr(_ el: AXUIElement, _ attr: String) -> String? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &ref) == .success else { return nil }
        return ref as? String
    }

    private static func copyFrame(_ el: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef, let sizeVal = sizeRef else { return nil }
        var pt = CGPoint.zero
        var sz = CGSize.zero
        guard AXValueGetValue(posVal as! AXValue, .cgPoint, &pt),
              AXValueGetValue(sizeVal as! AXValue, .cgSize, &sz) else { return nil }
        return CGRect(origin: pt, size: sz)
    }

    private static func postClick(at point: CGPoint) {
        let src = CGEventSource(stateID: .hidSystemState)
        let move = CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)
        let down = CGEvent(mouseEventSource: src, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left)
        let up = CGEvent(mouseEventSource: src, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left)
        move?.post(tap: .cghidEventTap)
        usleep(25_000)
        down?.post(tap: .cghidEventTap)
        usleep(30_000)
        up?.post(tap: .cghidEventTap)
    }

    private static func postKeyCombo(virtualKey: CGKeyCode, flags: CGEventFlags) {
        let src = CGEventSource(stateID: .hidSystemState)
        let down = CGEvent(keyboardEventSource: src, virtualKey: virtualKey, keyDown: true)
        let up = CGEvent(keyboardEventSource: src, virtualKey: virtualKey, keyDown: false)
        down?.flags = flags
        up?.flags = flags
        down?.post(tap: .cghidEventTap)
        usleep(25_000)
        up?.post(tap: .cghidEventTap)
    }
}

// MARK: - SkyMyMac Camera Raw XMP Manager Module

@MainActor
public final class CameraRawXmpManager: ObservableObject, SkyModule {
    public static let shared = CameraRawXmpManager()
    public let moduleID = "camera_raw_xmp"

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let enabled = "skymac_acr_xmp_enabled"
        static let reminderEnabled = "skymac_acr_xmp_reminder_enabled"
        static let intervalMinutes = "skymac_acr_xmp_interval_minutes"
        static let hotkeySaveAll = "skymac_acr_xmp_hotkey_save_all"
        static let soundEnabled = "skymac_acr_xmp_sound_enabled"
        static let dxFromRight = "skymac_acr_xmp_dx_from_right"
        static let dyFromTop = "skymac_acr_xmp_dy_from_top"
        static let backupFolderPath = "skymac_acr_xmp_backup_folder"
    }

    @Published public var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Keys.enabled)
            if isEnabled {
                startTimers()
            } else {
                stopTimers()
                hud.hide()
            }
        }
    }

    @Published public var reminderEnabled: Bool {
        didSet {
            defaults.set(reminderEnabled, forKey: Keys.reminderEnabled)
            if !reminderEnabled { hud.hide() }
        }
    }

    @Published public var intervalMinutes: Int {
        didSet {
            let clamped = max(1, min(30, intervalMinutes))
            if clamped != intervalMinutes { intervalMinutes = clamped; return }
            defaults.set(clamped, forKey: Keys.intervalMinutes)
            lastSaveOrSnoozeDate = Date()
        }
    }

    @Published public var hotkeySaveAll: Bool {
        didSet { defaults.set(hotkeySaveAll, forKey: Keys.hotkeySaveAll) }
    }

    @Published public var soundEnabled: Bool {
        didSet { defaults.set(soundEnabled, forKey: Keys.soundEnabled) }
    }

    @Published public var backupFolderPath: String {
        didSet {
            defaults.set(backupFolderPath, forKey: Keys.backupFolderPath)
            backupWatcher.resetCache()
            if !backupFolderPath.isEmpty {
                backupWatcher.scanAsync()
            }
        }
    }

    @Published public private(set) var isSaving: Bool = false
    @Published public private(set) var isCalibrating: Bool = false
    @Published public private(set) var statusMessage: String = ""

    public var dxFromRight: Double {
        get {
            let v = defaults.double(forKey: Keys.dxFromRight)
            return (v >= 6 && v <= 50) ? v : 19.0
        }
        set { defaults.set(newValue, forKey: Keys.dxFromRight) }
    }

    public var dyFromTop: Double {
        get {
            let v = defaults.double(forKey: Keys.dyFromTop)
            return (v >= 150 && v <= 900) ? v : 360.0
        }
        set { defaults.set(newValue, forKey: Keys.dyFromTop) }
    }

    private let hud = ACRReminderHUD()
    private lazy var backupWatcher = XmpBackupWatcher { [weak self] in
        self?.defaults.string(forKey: Keys.backupFolderPath)
    }

    private var pollTimer: Timer?
    private var lastSaveOrSnoozeDate = Date()
    private var dirtySinceLastPrompt = false

    private init() {
        self.isEnabled = defaults.object(forKey: Keys.enabled) == nil ? true : defaults.bool(forKey: Keys.enabled)
        self.reminderEnabled = defaults.object(forKey: Keys.reminderEnabled) == nil ? true : defaults.bool(forKey: Keys.reminderEnabled)
        let savedMins = defaults.integer(forKey: Keys.intervalMinutes)
        self.intervalMinutes = savedMins >= 1 ? savedMins : 3
        self.hotkeySaveAll = defaults.object(forKey: Keys.hotkeySaveAll) == nil ? true : defaults.bool(forKey: Keys.hotkeySaveAll)
        self.soundEnabled = defaults.object(forKey: Keys.soundEnabled) == nil ? true : defaults.bool(forKey: Keys.soundEnabled)
        self.backupFolderPath = defaults.string(forKey: Keys.backupFolderPath) ?? ""

        hud.onSaveAll = { [weak self] in
            self?.triggerManualSave(selectAll: true)
        }
        hud.onSaveCurrent = { [weak self] in
            self?.triggerManualSave(selectAll: false)
        }
        hud.onSnooze = { [weak self] in
            guard let self else { return }
            self.lastSaveOrSnoozeDate = Date()
            self.dirtySinceLastPrompt = false
            self.statusMessage = tr(
                "Đã hẹn nhắc lại sau \(self.intervalMinutes) phút",
                "Snoozed for \(self.intervalMinutes) min"
            )
        }
    }

    public var currentShortcutTitle: String {
        let bindings = ShortcutManager.shared.configuration.bindings[.cameraRawSaveXMP] ?? ShortcutAction.cameraRawSaveXMP.defaults
        let joined = bindings.map(\.title).joined(separator: ",")
        return joined.isEmpty ? "⌥⇧S" : joined
    }

    public func start() {
        guard isEnabled else { return }
        startTimers()
    }

    public func stop() {
        stopTimers()
        hud.hide()
    }

    public func willSleep() {
        stopTimers()
        hud.hide()
    }

    public func didWake(sleepDuration: TimeInterval) {
        if isEnabled {
            lastSaveOrSnoozeDate = Date()
            dirtySinceLastPrompt = false
            startTimers()
        }
    }

    private func startTimers() {
        backupWatcher.start()
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
    }

    private func stopTimers() {
        pollTimer?.invalidate()
        pollTimer = nil
        backupWatcher.stop()
    }

    /// Used by KeyInterceptor before consuming the hotkey so non-ACR apps remain completely unaffected.
    public func hasOpenCameraRawWindow() -> Bool {
        guard isEnabled, CameraRawXmpController.hasAccessibilityPermission(prompt: false) else { return false }
        return CameraRawXmpController.findCameraRawWindow(allowBackground: true, fallbackDxFromRight: dxFromRight) != nil
    }

    /// Periodic tick NEVER clicks or sends keys automatically!
    /// It ONLY shows the non-activating floating confirmation HUD after `intervalMinutes` of active editing.
    private func tick() {
        guard isEnabled, !isSaving, !isCalibrating else { return }
        guard CameraRawXmpController.hasAccessibilityPermission(prompt: false) else { return }

        guard CameraRawXmpController.findCameraRawWindow(allowBackground: false, fallbackDxFromRight: dxFromRight) != nil else {
            if hud.isVisible { hud.hide() }
            return
        }

        if CameraRawXmpController.secondsSinceLastInput() < 3.0 {
            dirtySinceLastPrompt = true
        }

        guard reminderEnabled, dirtySinceLastPrompt, !hud.isVisible else { return }
        let elapsed = Date().timeIntervalSince(lastSaveOrSnoozeDate)
        if elapsed >= Double(intervalMinutes * 60) {
            let mins = max(1, Int(round(elapsed / 60.0)))
            hud.show(minutesElapsed: mins, shortcutTitle: currentShortcutTitle)
            statusMessage = tr("Đã \(mins) phút — chờ bạn xác nhận lưu XMP", "\(mins)m elapsed — waiting for confirmation")
        }
    }

    public func triggerHotkeySave() {
        triggerManualSave(selectAll: hotkeySaveAll)
    }

    public func triggerManualSave(selectAll: Bool) {
        guard !isSaving, !isCalibrating else { return }
        hud.hide()

        guard CameraRawXmpController.hasAccessibilityPermission(prompt: false) else {
            statusMessage = tr("Cần cấp quyền Trợ năng (Accessibility) cho SkyMyMac", "Accessibility permission required")
            HUDToastManager.shared.show(icon: "exclamationmark.triangle.fill", title: "Camera Raw XMP", subtitle: statusMessage, tint: Tone.warn, duration: 2.0)
            return
        }

        let fallbackDx = dxFromRight
        let savedDy = dyFromTop
        guard let acr = CameraRawXmpController.findCameraRawWindow(allowBackground: true, fallbackDxFromRight: fallbackDx) else {
            statusMessage = tr("Chưa thấy cửa sổ Camera Raw đang mở", "No open Camera Raw window found")
            HUDToastManager.shared.show(icon: "camera.aperture", title: "Camera Raw XMP", subtitle: statusMessage, tint: Tone.muted, duration: 1.6)
            return
        }

        isSaving = true
        statusMessage = selectAll
            ? tr("Đang lưu TẤT CẢ XMP (⌘A → XMP → ⌘⇧A)…", "Saving ALL XMP (⌘A → XMP → ⌘⇧A)…")
            : tr("Đang lưu XMP ảnh hiện tại…", "Saving current image XMP…")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var targetDy = savedDy
            if let visionY = CameraRawXmpController.detectDotsYByVision(info: acr) {
                targetDy = visionY
                DispatchQueue.main.async {
                    self?.dyFromTop = visionY
                }
            }

            let outcome = CameraRawXmpController.exportXMP(
                info: acr,
                dyFromTop: targetDy,
                selectAll: selectAll
            )

            DispatchQueue.main.async {
                guard let self else { return }
                self.isSaving = false
                let tf = DateFormatter()
                tf.dateFormat = "HH:mm:ss"
                let nowStr = tf.string(from: Date())

                switch outcome {
                case .saved:
                    self.lastSaveOrSnoozeDate = Date()
                    self.dirtySinceLastPrompt = false
                    let msg = selectAll
                        ? tr("Đã lưu TẤT CẢ XMP lúc \(nowStr) ✓", "Saved ALL XMP at \(nowStr) ✓")
                        : tr("Đã lưu XMP ảnh hiện tại lúc \(nowStr) ✓", "Saved current XMP at \(nowStr) ✓")
                    self.statusMessage = msg
                    self.backupWatcher.scanAsync()
                    HUDToastManager.shared.show(icon: "checkmark.circle.fill", title: "Camera Raw XMP", subtitle: msg, tint: Tone.good, duration: 1.8)
                    if self.soundEnabled {
                        NSSound(named: NSSound.Name("Tink"))?.play()
                    }
                case .upToDate:
                    self.lastSaveOrSnoozeDate = Date()
                    self.dirtySinceLastPrompt = false
                    self.statusMessage = tr("XMP đã mới nhất (\(nowStr))", "XMP already up to date (\(nowStr))")
                    HUDToastManager.shared.show(icon: "checkmark.seal", title: "Camera Raw XMP", subtitle: self.statusMessage, tint: Tone.accent, duration: 1.5)
                case .menuNotFound:
                    self.statusMessage = tr("Chưa khớp nút ••• mép phải — bấm Định vị (3s)", "Right-rail ••• not found — run 3s Calibration")
                    HUDToastManager.shared.show(icon: "exclamationmark.triangle.fill", title: "Camera Raw XMP", subtitle: self.statusMessage, tint: Tone.warn, duration: 2.6)
                case .permissionDenied:
                    self.statusMessage = tr("Chưa có quyền Trợ năng cho SkyMyMac", "Accessibility permission missing")
                case .notInCameraRaw:
                    self.statusMessage = tr("Cửa sổ Camera Raw đã đóng", "Camera Raw window closed")
                }
            }
        }
    }

    public func runManualCalibrate() {
        guard !isSaving, !isCalibrating else { return }
        guard CameraRawXmpController.hasAccessibilityPermission(prompt: false) else {
            statusMessage = tr("Cần quyền Trợ năng (Accessibility)", "Accessibility permission required")
            return
        }
        hud.hide()
        isCalibrating = true
        let fallbackDx = dxFromRight
        statusMessage = tr("Đưa chuột vào nút ••• MÉP PHẢI Camera Raw (3s)…", "Hover over RIGHT-RAIL ••• in Camera Raw (3s)…")
        HUDToastManager.shared.show(icon: "scope", title: "Định vị nút ••• (3s)", subtitle: tr("Trỏ chuột vào nút ••• ở mép PHẢI Camera Raw", "Point at the right-rail ••• button"), tint: Tone.accent, duration: 2.8)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            for sec in [3, 2, 1] {
                DispatchQueue.main.async {
                    self?.statusMessage = tr("Trỏ vào nút ••• mép PHẢI Camera Raw (\(sec)s)…", "Point at right-rail ••• (\(sec)s)…")
                }
                sleep(1)
            }

            guard let acr = CameraRawXmpController.findCameraRawWindow(allowBackground: false, fallbackDxFromRight: fallbackDx),
                  let mousePt = CGEvent(source: nil)?.location else {
                DispatchQueue.main.async {
                    self?.isCalibrating = false
                    self?.statusMessage = tr("Thất bại: cửa sổ Camera Raw chưa nằm phía trước", "Failed: Camera Raw window not in front")
                }
                return
            }

            let dx = Double(acr.frame.maxX) - Double(mousePt.x)
            guard CameraRawXmpController.isValidRightRailOffset(dx) else {
                DispatchQueue.main.async {
                    self?.isCalibrating = false
                    self?.statusMessage = tr("Sai vị trí: hãy trỏ vào nút ••• ở thanh dọc MÉP PHẢI", "Invalid position: must be on the RIGHT-HAND tool rail")
                    HUDToastManager.shared.show(icon: "xmark.circle.fill", title: "Sai vị trí", subtitle: self?.statusMessage, tint: Tone.bad, duration: 2.5)
                }
                return
            }

            let dy = max(120.0, Double(mousePt.y) - Double(acr.frame.minY))
            DispatchQueue.main.async {
                self?.dxFromRight = dx
                self?.dyFromTop = dy
            }

            let outcome = CameraRawXmpController.exportXMP(info: acr, dyFromTop: dy, selectAll: false)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isCalibrating = false
                if outcome == .saved || outcome == .upToDate {
                    self.lastSaveOrSnoozeDate = Date()
                    self.dirtySinceLastPrompt = false
                    self.statusMessage = tr("Định vị & Lưu XMP thành công ✓", "Calibrated & Saved XMP ✓")
                    HUDToastManager.shared.show(icon: "checkmark.circle.fill", title: "Định vị thành công ✓", subtitle: "dx=\(Int(dx))pt · dy=\(Int(dy))pt", tint: Tone.good, duration: 2.0)
                } else {
                    self.statusMessage = tr("Vị trí chưa mở được menu XMP — thử trỏ chính xác hơn", "Could not open XMP menu at pointer — retry")
                }
            }
        }
    }

    public func pickBackupFolder(modalHook: ((Bool) -> Void)? = nil) {
        modalHook?(true)
        defer { modalHook?(false) }
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = tr("Chọn thư mục ảnh RAW", "Choose RAW Folder")
        if panel.runModal() == .OK, let url = panel.url {
            backupFolderPath = url.path
            statusMessage = tr("Đang backup lịch sử XMP tại: \(url.lastPathComponent)", "Backing up XMP history in: \(url.lastPathComponent)")
        }
    }

    public func openBackupFolder() {
        guard !backupFolderPath.isEmpty else { return }
        let backup = (backupFolderPath as NSString).appendingPathComponent(".xmp_backup")
        try? FileManager.default.createDirectory(atPath: backup, withIntermediateDirectories: true)
        NSWorkspace.shared.open(URL(fileURLWithPath: backup))
    }
}
