import Foundation
import AppKit
import Carbon
import ImageIO
import SwiftUI
import Combine

/// Pure helpers for Carbon hotkey conversion, remote-desktop paste settle timing, and
/// hardware-faithful Cmd+V injection (prevents TeamViewer/AnyDesk from typing literal "v").
public enum ClipboardPasteHelper {
    /// Four-char Carbon signature 'SKCB' (0x534B4342).
    public static let hotKeySignature: OSType = 0x534B4342

    /// Remote desktop / VM apps that need clipboard-sync settle time and explicit Command flagsChanged events.
    public static let remoteDesktopBundleIDs: Set<String> = [
        "com.teamviewer.TeamViewer",
        "com.philandro.anydesk",
        "com.carriez.rustdesk",
        "com.parsec.parsec",
        "tv.parsec.www",
        "com.microsoft.rdc.macos",
        "com.parallels.desktop.console",
        "com.vmware.fusion",
        "com.apple.ScreenSharing",
        "com.apple.ScreenContinuity",
        "com.realvnc.vncviewer",
        "com.nomachine.nxdock",
        "com.splashtop.Splashtop-Business"
    ]

    private static let pasteQueue = DispatchQueue(label: "com.skymymac.clipboard.paste", qos: .userInteractive)

    public static func carbonModifiers(from flags: CGEventFlags) -> UInt32 {
        var mods: UInt32 = 0
        if flags.contains(.maskCommand) { mods |= UInt32(cmdKey) }
        if flags.contains(.maskShift) { mods |= UInt32(shiftKey) }
        if flags.contains(.maskAlternate) { mods |= UInt32(optionKey) }
        if flags.contains(.maskControl) { mods |= UInt32(controlKey) }
        return mods
    }

    public static func isRemoteDesktopApp(_ bundleID: String?) -> Bool {
        guard let bid = bundleID, !bid.isEmpty else { return false }
        if remoteDesktopBundleIDs.contains(bid) { return true }
        let lower = bid.lowercased()
        let tokens = ["teamviewer", "anydesk", "rustdesk", "parsec", "parallels", "vmware", "remotedesktop", "vnc", "splashtop"]
        return tokens.contains { lower.contains($0) }
    }

    /// Adaptive settle delay before synthesizing Cmd+V:
    /// Remote desktop apps (TeamViewer, AnyDesk, RustDesk, VMs) need ~160ms to synchronize
    /// the updated macOS NSPasteboard to the remote machine before receiving Cmd+V.
    public static func pasteSettleDelay(forBundleID bundleID: String?) -> TimeInterval {
        isRemoteDesktopApp(bundleID) ? 0.16 : 0.055
    }

    /// Synthesizes a hardware-faithful Command+V sequence on a serial high-priority queue:
    /// 1. Waits briefly if Shift/Control/Option are still physically held (e.g. residual ⇧ from ⌘⇧C).
    /// 2. Posts explicit `flagsChanged` Command-down (virtualKey 55) before `V` so remote desktop
    ///    clients like TeamViewer latch Command/Ctrl instead of typing literal "v".
    /// 3. Uses `.combinedSessionState` with clean event suppression (Maccy pattern).
    /// 4. Cleanly releases Command if the physical Command key is not held.
    public static func synthesizeCommandV(remoteDesktopMode: Bool, initialDelay: TimeInterval) {
        pasteQueue.async {
            if initialDelay > 0 {
                Thread.sleep(forTimeInterval: initialDelay)
            }

            // Wait up to 120ms if user's fingers are still releasing Shift/Control/Option from ⌘⇧C
            let strayModifierKeys: [CGKeyCode] = [56, 60, 58, 61, 59, 62] // L/R Shift, Option, Control
            var waitedMs = 0
            while waitedMs < 120,
                  strayModifierKeys.contains(where: { CGEventSource.keyState(.hidSystemState, key: $0) }) {
                Thread.sleep(forTimeInterval: 0.015)
                waitedMs += 15
            }

            let src = CGEventSource(stateID: .combinedSessionState)
            src?.setLocalEventsFilterDuringSuppressionState(
                [.permitLocalMouseEvents, .permitSystemDefinedEvents],
                state: .eventSuppressionStateSuppressionInterval
            )

            let physicalCmdHeld = CGEventSource.keyState(.hidSystemState, key: 55)
                || CGEventSource.keyState(.hidSystemState, key: 54)
            let marker = VietnameseInputManager.syntheticEventMarker
            // Match physical Left Command HID flags (kCGEventFlagMaskCommand | NX_DEVICELCMDKEYMASK)
            // so Qt / TeamViewer / VM clients recognize the modifier identically to a hardware keypress.
            let leftCmdFlags = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x000008)

            // Step 1: Explicitly assert Left Command via flagsChanged so TeamViewer/Qt/Electron
            // registers Command as depressed BEFORE keyCode 9 ('V') arrives.
            if !physicalCmdHeld || remoteDesktopMode {
                if let cmdDown = CGEvent(keyboardEventSource: src, virtualKey: 55, keyDown: true) {
                    cmdDown.type = .flagsChanged
                    cmdDown.flags = leftCmdFlags
                    cmdDown.setIntegerValueField(.eventSourceUserData, value: marker)
                    cmdDown.post(tap: .cgSessionEventTap)
                }
                Thread.sleep(forTimeInterval: remoteDesktopMode ? 0.024 : 0.010)
            }

            // Step 2: KeyDown + KeyUp for V (kVK_ANSI_V = 9) with clean Left Command flag only
            if let vDown = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: true) {
                vDown.flags = leftCmdFlags
                vDown.setIntegerValueField(.eventSourceUserData, value: marker)
                vDown.post(tap: .cgSessionEventTap)
            }
            Thread.sleep(forTimeInterval: remoteDesktopMode ? 0.024 : 0.012)

            if let vUp = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: false) {
                vUp.flags = leftCmdFlags
                vUp.setIntegerValueField(.eventSourceUserData, value: marker)
                vUp.post(tap: .cgSessionEventTap)
            }

            // Step 3: Cleanly release synthetic Command modifier if user isn't physically holding Cmd
            if !physicalCmdHeld {
                Thread.sleep(forTimeInterval: remoteDesktopMode ? 0.020 : 0.010)
                if let cmdUp = CGEvent(keyboardEventSource: src, virtualKey: 55, keyDown: false) {
                    cmdUp.type = .flagsChanged
                    cmdUp.flags = []
                    cmdUp.setIntegerValueField(.eventSourceUserData, value: marker)
                    cmdUp.post(tap: .cgSessionEventTap)
                }
            }
        }
    }
}

/// Registers Clipboard global hotkeys via Carbon `RegisterEventHotKey` (same WindowServer-level
/// mechanism as Maccy). Works inside password fields (`IsSecureEventInputEnabled()`), Full-Screen
/// apps, and TeamViewer so `⌘⇧C` NEVER leaks to Chrome DevTools (F12).
@MainActor
private final class ClipboardCarbonHotKeyRegistrar {
    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [EventHotKeyRef] = []
    private let onTrigger: () -> Void

    init(onTrigger: @escaping () -> Void) {
        self.onTrigger = onTrigger
    }

    func register(bindings: [ShortcutBinding]) {
        unregisterAll()
        guard !bindings.isEmpty else { return }

        if eventHandlerRef == nil {
            var spec = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed)
            )
            let callback: EventHandlerUPP = { _, eventRef, userData in
                guard let eventRef, let userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr, hotKeyID.signature == ClipboardPasteHelper.hotKeySignature else {
                    return OSStatus(eventNotHandledErr)
                }
                let registrar = Unmanaged<ClipboardCarbonHotKeyRegistrar>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in
                    registrar.handleTriggered()
                }
                return noErr
            }
            let selfPtr = Unmanaged.passUnretained(self).toOpaque()
            InstallEventHandler(
                GetApplicationEventTarget(),
                callback,
                1,
                &spec,
                selfPtr,
                &eventHandlerRef
            )
        }

        for (idx, binding) in bindings.enumerated() {
            var ref: EventHotKeyRef?
            let carbonMods = ClipboardPasteHelper.carbonModifiers(from: binding.flags)
            let hotKeyID = EventHotKeyID(
                signature: ClipboardPasteHelper.hotKeySignature,
                id: UInt32(idx + 1)
            )
            let status = RegisterEventHotKey(
                UInt32(binding.keyCode),
                carbonMods,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr, let ref {
                hotKeyRefs.append(ref)
            }
        }
    }

    func unregisterAll() {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
    }

    private func handleTriggered() {
        onTrigger()
    }
}

@MainActor
public final class ClipboardManager: ObservableObject, SkyModule {
    public static let shared = ClipboardManager()
    public let moduleID = "clipboard"

    private enum Keys {
        static let enabled = "skymac_clipboard_enabled"
        static let maxItems = "skymac_clipboard_max_items"
        static let autoCleanupDays = "skymac_clipboard_cleanup_days"
        static let hudWidth = "skymac_clipboard_hud_width_v3"
        static let hudHeight = "skymac_clipboard_hud_height_v3"
    }

    @Published public var items: [ClipItem] = []
    @Published public var searchQuery: String = "" {
        didSet {
            KeyInterceptor.shared.isClipboardSearchEmpty = searchQuery.isEmpty
            clampSelection()
        }
    }
    @Published public var selectedFilter: ClipType = .all {
        didSet { clampSelection() }
    }
    @Published public var selectedIndex: Int = 0
    @Published public var isHUDVisible: Bool = false {
        didSet { KeyInterceptor.shared.isClipboardHUDVisible = isHUDVisible }
    }

    @Published public var isMonitoringEnabled: Bool {
        didSet {
            defaults.set(isMonitoringEnabled, forKey: Keys.enabled)
            KeyInterceptor.shared.isClipboardEnabled = isMonitoringEnabled
            syncTimer()
            syncCarbonHotKey()
        }
    }

    /// 0 means unlimited
    @Published public var maxItemsCount: Int {
        didSet {
            defaults.set(maxItemsCount, forKey: Keys.maxItems)
            trimItems()
            saveItems()
        }
    }

    /// 0 means never auto-delete
    @Published public var autoCleanupDays: Int {
        didSet {
            defaults.set(autoCleanupDays, forKey: Keys.autoCleanupDays)
            _ = applyRetentionPolicy()
        }
    }

    @Published public var cleanupMessage: String?
    @Published public var maccySyncMessage: String?

    @Published public var hudWidth: Double {
        didSet {
            let clamped = min(900, max(320, hudWidth))
            if hudWidth != clamped { hudWidth = clamped; return }
            defaults.set(clamped, forKey: Keys.hudWidth)
            applyHUDFrameSize()
        }
    }

    @Published public var hudHeight: Double {
        didSet {
            let clamped = min(900, max(280, hudHeight))
            if hudHeight != clamped { hudHeight = clamped; return }
            defaults.set(clamped, forKey: Keys.hudHeight)
            applyHUDFrameSize()
        }
    }

    private let defaults: UserDefaults
    private let storageDirectory: URL
    private let imagesDirectory: URL
    private let historyFileURL: URL
    private var pollTimer: Timer?
    private var lastChangeCount: Int
    private var hudPanel: ClipboardHUDPanel?
    private var previewPanel: NonKeyPreviewPanel?
    private let previewModel = ClipHoverPreviewModel()
    private var previewedItemID: UUID?
    private var hudDelegate: HUDWindowDelegate?
    private var hudHostingController: NSHostingController<ClipboardOverlayView>?
    private var rightClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var globalClickMonitor: Any?
    private weak var previousFrontmostApp: NSRunningApplication?
    private var suppressNextChangeCount: Int?
    private var isApplyingFrameFromCode = false
    private var lastHotKeyToggleTime: CFAbsoluteTime = 0
    private var isHotKeyRecordingPaused = false
    private var carbonHotKeyRegistrar: ClipboardCarbonHotKeyRegistrar?
    private var shortcutCancellable: AnyCancellable?
    private let manageSystemHotKey: Bool

    public var filteredItems: [ClipItem] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = items.filter { item in
            let typeMatch = (selectedFilter == .all || item.type == selectedFilter)
            let queryMatch = query.isEmpty
                || item.title.lowercased().contains(query)
                || item.detail.lowercased().contains(query)
                || (item.sourceAppName?.lowercased().contains(query) ?? false)
            return typeMatch && queryMatch
        }
        // Pinned items always appear first
        let pinned = base.filter(\.isPinned)
        let unpinned = base.filter { !$0.isPinned }
        return pinned + unpinned
    }

    public init(
        defaults: UserDefaults = .standard,
        storageDirectory: URL? = nil,
        startMonitoring: Bool = true
    ) {
        self.defaults = defaults
        self.manageSystemHotKey = startMonitoring
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let rootDir = storageDirectory ?? appSupport.appendingPathComponent("SkyMac/Clipboard", isDirectory: true)
        self.storageDirectory = rootDir
        self.imagesDirectory = rootDir.appendingPathComponent("Images", isDirectory: true)
        self.historyFileURL = rootDir.appendingPathComponent("history.json")
        self.lastChangeCount = NSPasteboard.general.changeCount

        if defaults.object(forKey: Keys.enabled) != nil {
            self.isMonitoringEnabled = defaults.bool(forKey: Keys.enabled)
        } else {
            self.isMonitoringEnabled = true
        }
        if defaults.object(forKey: Keys.maxItems) != nil {
            self.maxItemsCount = defaults.integer(forKey: Keys.maxItems)
        } else {
            self.maxItemsCount = 100
        }
        self.autoCleanupDays = defaults.integer(forKey: Keys.autoCleanupDays)
        let savedW = defaults.double(forKey: Keys.hudWidth)
        let savedH = defaults.double(forKey: Keys.hudHeight)
        self.hudWidth = savedW >= 320 ? min(900, savedW) : 480
        self.hudHeight = savedH >= 280 ? min(900, savedH) : 540

        try? FileManager.default.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: rootDir.path)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: imagesDirectory.path)
        loadItems()
        _ = applyRetentionPolicy()

        if startMonitoring {
            syncTimer()
        }
    }

    public func start() {
        KeyInterceptor.shared.isClipboardEnabled = isMonitoringEnabled
        syncTimer()
        if manageSystemHotKey {
            if carbonHotKeyRegistrar == nil {
                carbonHotKeyRegistrar = ClipboardCarbonHotKeyRegistrar { [weak self] in
                    self?.toggleHUDFromHotKey()
                }
            }
            if shortcutCancellable == nil {
                shortcutCancellable = ShortcutManager.shared.$configuration
                    .receive(on: RunLoop.main)
                    .sink { [weak self] _ in
                        self?.syncCarbonHotKey()
                    }
            }
            syncCarbonHotKey()
        }
    }

    public func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        carbonHotKeyRegistrar?.unregisterAll()
        hideHUD()
    }

    /// Temporarily pauses Carbon global hotkey registration while user records a custom shortcut.
    public func setHotKeyRecordingPaused(_ paused: Bool) {
        isHotKeyRecordingPaused = paused
        syncCarbonHotKey()
    }

    private func syncCarbonHotKey() {
        guard manageSystemHotKey, let registrar = carbonHotKeyRegistrar else { return }
        guard isMonitoringEnabled, !isHotKeyRecordingPaused else {
            registrar.unregisterAll()
            return
        }
        let bindings = ShortcutManager.shared.configuration.bindings[.clipboard] ?? []
        registrar.register(bindings: bindings)
    }

    /// Entry point shared by both CGEventTap (`KeyInterceptor`) and WindowServer Carbon HotKey.
    /// Debounced at 160ms so it can never double-toggle while guaranteeing response in password
    /// fields (`IsSecureEventInputEnabled()`), full-screen apps, and TeamViewer.
    public func toggleHUDFromHotKey() {
        guard isMonitoringEnabled else { return }
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastHotKeyToggleTime > 0.16 else { return }
        lastHotKeyToggleTime = now
        toggleHUD()
    }

    private func syncTimer() {
        pollTimer?.invalidate()
        pollTimer = nil
        guard isMonitoringEnabled else { return }
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkPasteboard()
            }
        }
        timer.tolerance = 0.4
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    public func checkPasteboard() {
        guard isMonitoringEnabled else { return }
        let pb = NSPasteboard.general
        let currentCount = pb.changeCount
        guard currentCount != lastChangeCount else { return }
        lastChangeCount = currentCount

        if suppressNextChangeCount == currentCount {
            suppressNextChangeCount = nil
            return
        }

        let frontApp = NSWorkspace.shared.frontmostApplication
        let bundleID = frontApp?.bundleIdentifier
        let appName = frontApp?.localizedName
        let types = pb.types ?? []

        if ClipboardPrivacy.isSensitive(bundleID: bundleID, pasteboardTypes: types) {
            return
        }

        // 1. File URLs
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            let paths = urls.map(\.path)
            let title = urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) " + tr("tệp tin", "files")
            let detail = paths.joined(separator: ", ")
            let item = ClipItem(
                type: .file,
                title: title,
                detail: detail,
                fileURLs: paths,
                sourceAppName: appName,
                sourceBundleID: bundleID
            )
            addItem(item)
            return
        }

        // 2. Text / URL / Color
        if let str = pb.string(forType: .string) {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }

            let type: ClipType
            var colorHex: String?
            if let hex = ClipboardPrivacy.parseHexColor(trimmed) {
                type = .color
                colorHex = hex
            } else if let url = URL(string: trimmed),
                      let scheme = url.scheme?.lowercased(),
                      ["http", "https"].contains(scheme),
                      url.host != nil {
                type = .url
            } else {
                type = .text
            }

            let singleLine = trimmed.replacingOccurrences(of: "\n", with: " ")
            let title = String(singleLine.prefix(120))
            let item = ClipItem(
                type: type,
                title: title,
                detail: trimmed,
                plainText: str,
                colorHex: colorHex,
                sourceAppName: appName,
                sourceBundleID: bundleID
            )
            addItem(item)
            return
        }

        // 3. Image (PNG/TIFF -> saved to disk asynchronously as PNG)
        if let tiffData = pb.data(forType: .tiff) ?? pb.data(forType: .png) {
            let imagesDir = imagesDirectory
            let appN = appName
            let bID = bundleID
            DispatchQueue.global(qos: .userInitiated).async {
                guard let rep = NSBitmapImageRep(data: tiffData),
                      let pngData = rep.representation(using: .png, properties: [:]) else { return }
                let hash = ClipboardPrivacy.sha256Hex(pngData)
                let fileName = "img-\(hash.prefix(12)).png"
                let destURL = imagesDir.appendingPathComponent(fileName)
                if !FileManager.default.fileExists(atPath: destURL.path) {
                    try? pngData.write(to: destURL, options: .atomic)
                    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destURL.path)
                }
                let dims = "\(rep.pixelsWide)×\(rep.pixelsHigh)"
                Task { @MainActor [weak self] in
                    let item = ClipItem(
                        type: .image,
                        title: tr("Hình ảnh", "Image") + " (\(dims))",
                        detail: dims,
                        imageFileName: fileName,
                        contentHash: hash,
                        sourceAppName: appN,
                        sourceBundleID: bID
                    )
                    self?.addItem(item)
                }
            }
        }
    }

    public func addItem(_ item: ClipItem) {
        // Deduplicate by content (preserve pin state if already pinned, move to top)
        var existingPinned = item.isPinned
        if let idx = items.firstIndex(where: { isSameContent($0, item) }) {
            existingPinned = existingPinned || items[idx].isPinned
            if items[idx].imageFileName != item.imageFileName {
                removeImageFile(for: items[idx])
            }
            items.remove(at: idx)
        }
        var inserted = item
        inserted.isPinned = existingPinned
        items.insert(inserted, at: 0)
        trimItems()
        saveItems()
        clampSelection()
    }

    private func isSameContent(_ lhs: ClipItem, _ rhs: ClipItem) -> Bool {
        if lhs.type != rhs.type { return false }
        switch lhs.type {
        case .text, .url, .color:
            return lhs.plainText == rhs.plainText
        case .file:
            return lhs.fileURLs == rhs.fileURLs
        case .image:
            if let lh = lhs.contentHash, let rh = rhs.contentHash {
                return lh == rh
            }
            return lhs.title == rhs.title && lhs.detail == rhs.detail
        case .all:
            return false
        }
    }

    private func deduplicateExistingItems() {
        var unique: [ClipItem] = []
        for item in items {
            if let existingIdx = unique.firstIndex(where: { isSameContent($0, item) }) {
                if item.isPinned { unique[existingIdx].isPinned = true }
                if item.imageFileName != unique[existingIdx].imageFileName {
                    removeImageFile(for: item)
                }
            } else {
                unique.append(item)
            }
        }
        items = unique
    }

    public func togglePin(_ item: ClipItem) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].isPinned.toggle()
        saveItems()
    }

    public func deleteItem(_ item: ClipItem) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        removeImageFile(for: items[idx])
        items.remove(at: idx)
        saveItems()
        clampSelection()
    }

    public func clearAllUnpinned() -> Int {
        let toRemove = items.filter { !$0.isPinned }
        toRemove.forEach { removeImageFile(for: $0) }
        items.removeAll { !$0.isPinned }
        saveItems()
        clampSelection()
        return toRemove.count
    }

    @discardableResult
    public func applyRetentionPolicy(now: Date = Date()) -> Int {
        guard autoCleanupDays > 0 else { return 0 }
        let cutoff = now.addingTimeInterval(-TimeInterval(autoCleanupDays) * 86400)
        let expired = items.filter { !$0.isPinned && $0.timestamp < cutoff }
        guard !expired.isEmpty else { return 0 }
        expired.forEach { removeImageFile(for: $0) }
        items.removeAll { !$0.isPinned && $0.timestamp < cutoff }
        saveItems()
        clampSelection()
        return expired.count
    }

    public func cleanupNow() {
        let removed = applyRetentionPolicy()
        cleanupMessage = removed > 0
            ? tr("Đã dọn \(removed) mục cũ.", "Cleaned \(removed) old items.")
            : tr("Không có mục cũ hơn \(autoCleanupDays) ngày.", "No items older than \(autoCleanupDays) days.")
    }

    private func trimItems() {
        guard maxItemsCount > 0 else { return }
        var unpinnedCount = items.filter { !$0.isPinned }.count
        while unpinnedCount > maxItemsCount {
            if let lastUnpinnedIdx = items.lastIndex(where: { !$0.isPinned }) {
                removeImageFile(for: items[lastUnpinnedIdx])
                items.remove(at: lastUnpinnedIdx)
                unpinnedCount -= 1
            } else {
                break
            }
        }
    }

    private func removeImageFile(for item: ClipItem) {
        guard let name = item.imageFileName else { return }
        let url = imagesDirectory.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: url)
    }

    public func imageURL(for item: ClipItem) -> URL? {
        guard let name = item.imageFileName else { return nil }
        return imagesDirectory.appendingPathComponent(name)
    }

    // MARK: - HUD & Pasting

    public func toggleHUD() {
        if isHUDVisible {
            hideHUD()
        } else {
            showHUD()
        }
    }

    public func showHUD() {
        // Capture anything copied milliseconds before opening the HUD
        checkPasteboard()

        selectedIndex = 0
        searchQuery = ""
        selectedFilter = .all
        let frontApp = NSWorkspace.shared.frontmostApplication
        if frontApp?.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousFrontmostApp = frontApp
        }

        if hudPanel == nil {
            isApplyingFrameFromCode = true
            let panel = ClipboardHUDPanel(
                contentRect: NSRect(x: 0, y: 0, width: hudWidth, height: hudHeight),
                styleMask: [.nonactivatingPanel, .titled, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            // Maccy-style floating panel: floats over Full-Screen apps, all Spaces, TeamViewer,
            // and becomes key for search/arrow keys WITHOUT deactivating the underlying app!
            panel.level = .popUpMenu
            panel.isFloatingPanel = true
            panel.hidesOnDeactivate = false
            panel.becomesKeyOnlyIfNeeded = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isMovableByWindowBackground = true
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.minSize = NSSize(width: 320, height: 280)
            panel.maxSize = NSSize(width: 900, height: 900)

            let hosting = NSHostingController(rootView: ClipboardOverlayView(manager: self))
            hosting.sizingOptions = []
            panel.contentViewController = hosting
            panel.setContentSize(NSSize(width: hudWidth, height: hudHeight))

            let delegate = HUDWindowDelegate(
                onResize: { [weak self] newSize in
                    guard let self, !self.isApplyingFrameFromCode else { return }
                    self.hudWidth = Double(newSize.width)
                    self.hudHeight = Double(newSize.height)
                },
                onResignKey: { [weak self] in
                    self?.hideHUD()
                }
            )
            panel.delegate = delegate
            self.hudDelegate = delegate
            self.hudPanel = panel
            self.hudHostingController = hosting
            isApplyingFrameFromCode = false
        }

        applyHUDFrameSize()
        // Always appear on the monitor where the user's cursor currently is (not just NSScreen.main)
        let mouseLoc = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) }) ?? NSScreen.main
        if let screen = targetScreen {
            let x = screen.visibleFrame.midX - CGFloat(hudWidth) / 2
            let y = screen.visibleFrame.midY - CGFloat(hudHeight) / 2
            hudPanel?.setFrameOrigin(NSPoint(x: x, y: y))
        }
        // Order front & take key focus WITHOUT NSApp.activate(ignoringOtherApps: true),
        // keeping TeamViewer / Full-Screen apps / password fields active and undisrupted.
        hudPanel?.orderFrontRegardless()
        hudPanel?.makeKey()
        isHUDVisible = true

        if rightClickMonitor == nil {
            rightClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { [weak self] event in
                guard let self, self.isHUDVisible else { return event }
                self.hideHUD()
                return nil
            }
        }
        // Local keyDown fallback ensures Esc/Up/Down/Enter/1-9 still work even when macOS
        // Secure Event Input (password field) blocks KeyInterceptor's CGEventTap.
        if localKeyMonitor == nil {
            localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.isHUDVisible else { return event }
                let cgFlags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
                if self.handleHUDKey(event.keyCode, flags: cgFlags) {
                    return nil
                }
                return event
            }
        }
        // Dismiss cleanly when clicking anywhere outside the floating panel
        if globalClickMonitor == nil {
            globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.isHUDVisible, let frame = self.hudPanel?.frame else { return }
                    let clickLoc = NSEvent.mouseLocation
                    if !frame.contains(clickLoc) {
                        self.hideHUD()
                    }
                }
            }
        }
    }

    private func applyHUDFrameSize() {
        guard let panel = hudPanel else { return }
        let targetSize = NSSize(width: hudWidth, height: hudHeight)
        let currentSize = panel.contentLayoutRect.size
        if abs(currentSize.width - targetSize.width) > 1 || abs(currentSize.height - targetSize.height) > 1 {
            isApplyingFrameFromCode = true
            panel.setContentSize(targetSize)
            isApplyingFrameFromCode = false
        }
    }

    @discardableResult
    public func syncFromMaccy(databaseURL: URL? = nil) -> Int {
        guard let url = databaseURL ?? MaccyImporter.locateDatabase() else {
            maccySyncMessage = tr("Không tìm thấy dữ liệu Maccy.", "Maccy database not found.")
            return 0
        }
        let imported = MaccyImporter.importItems(from: url, imagesDirectory: imagesDirectory, limit: 200)
        return mergeImportedItems(imported)
    }

    public func syncFromMaccyInBackground(databaseURL: URL? = nil) {
        guard let url = databaseURL ?? MaccyImporter.locateDatabase() else {
            maccySyncMessage = tr("Không tìm thấy dữ liệu Maccy.", "Maccy database not found.")
            return
        }
        let imagesDir = imagesDirectory
        maccySyncMessage = tr("Đang đồng bộ Maccy...", "Syncing from Maccy...")
        DispatchQueue.global(qos: .userInitiated).async {
            let imported = MaccyImporter.importItems(from: url, imagesDirectory: imagesDir, limit: 200)
            Task { @MainActor [weak self] in
                _ = self?.mergeImportedItems(imported)
            }
        }
    }

    private func mergeImportedItems(_ imported: [ClipItem]) -> Int {
        var added = 0
        for item in imported.reversed() {
            if let existingIdx = items.firstIndex(where: { isSameContent($0, item) }) {
                if item.isPinned { items[existingIdx].isPinned = true }
                if item.imageFileName != items[existingIdx].imageFileName {
                    removeImageFile(for: item)
                }
            } else {
                items.insert(item, at: 0)
                added += 1
            }
        }
        deduplicateExistingItems()
        items.sort { $0.timestamp > $1.timestamp }
        trimItems()
        saveItems()
        clampSelection()
        maccySyncMessage = added > 0
            ? tr("Đã đồng bộ \(added) mục từ Maccy.", "Synced \(added) items from Maccy.")
            : tr("Dữ liệu Maccy đã được đồng bộ đầy đủ.", "Already up to date with Maccy.")
        return added
    }

    public func hideHUD() {
        hideHoverPreview()
        if let monitor = rightClickMonitor {
            NSEvent.removeMonitor(monitor)
            rightClickMonitor = nil
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
        hudPanel?.orderOut(nil)
        isHUDVisible = false
    }

    public func showHoverPreview(for item: ClipItem) {
        guard isHUDVisible, let hudFrame = hudPanel?.frame else { return }
        previewedItemID = item.id
        previewModel.item = item
        previewModel.imageURL = imageURL(for: item)

        let panelWidth: CGFloat = 340
        let panelHeight: CGFloat = 300

        if previewPanel == nil {
            let p = NonKeyPreviewPanel(
                contentRect: NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight),
                styleMask: [.nonactivatingPanel, .borderless],
                backing: .buffered,
                defer: false
            )
            p.isFloatingPanel = true
            p.level = .popUpMenu
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true
            p.hidesOnDeactivate = false
            p.ignoresMouseEvents = true
            let hosting = NSHostingController(rootView: ClipHoverPreviewHostView(model: previewModel))
            hosting.sizingOptions = []
            p.contentViewController = hosting
            p.setContentSize(NSSize(width: panelWidth, height: panelHeight))
            previewPanel = p
        }

        guard let panel = previewPanel else { return }

        let screen = NSScreen.screens.first(where: { $0.frame.intersects(hudFrame) }) ?? NSScreen.main
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let preferRightX = hudFrame.maxX + 8
        let x = (preferRightX + panelWidth <= vf.maxX - 6)
            ? preferRightX
            : max(vf.minX + 6, hudFrame.minX - panelWidth - 8)
        let mouseY = NSEvent.mouseLocation.y
        let y = min(max(vf.minY + 10, mouseY - panelHeight * 0.5), vf.maxY - panelHeight - 10)

        panel.setFrameOrigin(NSPoint(x: x, y: y))
        panel.orderFrontRegardless()
    }

    public func hideHoverPreview(matching id: UUID? = nil) {
        if let id, previewedItemID != id { return }
        previewedItemID = nil
        previewPanel?.orderOut(nil)
    }

    public func selectNext() {
        let count = filteredItems.count
        guard count > 0 else { return }
        selectedIndex = (selectedIndex + 1) % count
    }

    public func selectPrevious() {
        let count = filteredItems.count
        guard count > 0 else { return }
        selectedIndex = (selectedIndex - 1 + count) % count
    }

    public func pasteSelectedItem() {
        let list = filteredItems
        guard selectedIndex >= 0, selectedIndex < list.count else { return }
        pasteItem(list[selectedIndex])
    }

    public func pasteItemAt(index: Int) {
        let list = filteredItems
        guard index >= 0, index < list.count else { return }
        pasteItem(list[index])
    }

    public func pasteItem(_ item: ClipItem) {
        let pb = NSPasteboard.general
        pb.clearContents()

        switch item.type {
        case .text, .url, .color, .all:
            if let text = item.plainText {
                pb.setString(text, forType: .string)
            }
        case .file:
            if let paths = item.fileURLs {
                let urls = paths.map { URL(fileURLWithPath: $0) as NSURL }
                pb.writeObjects(urls)
            }
        case .image:
            if let url = imageURL(for: item), let img = NSImage(contentsOf: url) {
                pb.writeObjects([img])
            }
        }

        suppressNextChangeCount = pb.changeCount
        lastChangeCount = pb.changeCount
        let targetApp = previousFrontmostApp
        let targetBundleID = targetApp?.bundleIdentifier ?? NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        hideHUD()

        // Only re-activate if the target app isn't already frontmost (with non-activating panel it usually already is!)
        if let targetApp, NSWorkspace.shared.frontmostApplication?.processIdentifier != targetApp.processIdentifier {
            targetApp.activate()
        }

        // Synthesize hardware-faithful Command+V with adaptive remote-desktop sync delay
        let isRemote = ClipboardPasteHelper.isRemoteDesktopApp(targetBundleID)
        let delay = ClipboardPasteHelper.pasteSettleDelay(forBundleID: targetBundleID)
        ClipboardPasteHelper.synthesizeCommandV(remoteDesktopMode: isRemote, initialDelay: delay)
    }

    public func handleHUDKey(_ keyCode: UInt16, flags: CGEventFlags) -> Bool {
        switch keyCode {
        case 53: // Esc
            hideHUD()
            return true
        case 125: // Down
            selectNext()
            return true
        case 126: // Up
            selectPrevious()
            return true
        case 36, 76: // Return / Enter
            pasteSelectedItem()
            return true
        case 35 where flags.contains(.maskAlternate): // Opt+P
            let list = filteredItems
            if selectedIndex < list.count { togglePin(list[selectedIndex]) }
            return true
        case 51 where flags.contains(.maskAlternate): // Opt+Delete
            let list = filteredItems
            if selectedIndex < list.count { deleteItem(list[selectedIndex]) }
            return true
        default:
            if searchQuery.isEmpty, flags.intersection(ShortcutBinding.modifierMask).isEmpty {
                let numberKeyCodes: [UInt16: Int] = [18: 0, 19: 1, 20: 2, 21: 3, 23: 4, 22: 5, 26: 6, 28: 7, 25: 8]
                if let idx = numberKeyCodes[keyCode] {
                    pasteItemAt(index: idx)
                    return true
                }
            }
            return false
        }
    }

    private func clampSelection() {
        let count = filteredItems.count
        if count == 0 {
            selectedIndex = 0
        } else if selectedIndex >= count {
            selectedIndex = count - 1
        }
    }

    // MARK: - Persistence

    private func loadItems() {
        guard let data = try? Data(contentsOf: historyFileURL),
              let decoded = try? JSONDecoder().decode([ClipItem].self, from: data) else {
            return
        }
        self.items = decoded
        deduplicateExistingItems()
    }

    private static let persistenceQueue = DispatchQueue(label: "com.skymymac.clipboard.persistence", qos: .utility)

    private func saveItems() {
        let snapshot = items
        let url = historyFileURL
        Self.persistenceQueue.async {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: url, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            }
        }
    }
}

@MainActor
private final class HUDWindowDelegate: NSObject, NSWindowDelegate {
    let onResize: (NSSize) -> Void
    let onResignKey: () -> Void

    init(onResize: @escaping (NSSize) -> Void, onResignKey: @escaping () -> Void) {
        self.onResize = onResize
        self.onResignKey = onResignKey
    }

    func windowDidResize(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        onResize(window.contentLayoutRect.size)
    }

    func windowDidResignKey(_ notification: Notification) {
        onResignKey()
    }
}

private final class ClipboardHUDPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class NonKeyPreviewPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
