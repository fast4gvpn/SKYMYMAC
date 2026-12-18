import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Combine

public enum VietnameseDelayPreset: Int, CaseIterable, Identifiable, Codable, Sendable {
    case auto = -1
    case none = 0
    case low = 1
    case medium = 2
    case high = 3
    case veryHigh = 4

    public var id: Int { rawValue }

    @MainActor
    public var displayName: String {
        switch self {
        case .auto: return tr("Tự động", "Auto")
        case .none: return tr("Không", "None")
        case .low: return tr("Thấp", "Low")
        case .medium: return tr("Vừa", "Medium")
        case .high: return tr("Cao", "High")
        case .veryHigh: return tr("Rất cao", "Very High")
        }
    }

    /// Delay tuple: (backspace µs, wait µs, text µs) — matching GoNhanh `DelayPreset.delays`.
    public var delays: (UInt32, UInt32, UInt32)? {
        switch self {
        case .auto: return nil
        case .none: return (200, 800, 500)
        case .low: return (1000, 3000, 1500)
        case .medium: return (3000, 8000, 3000)
        case .high: return (8000, 25000, 8000)
        case .veryHigh: return (12000, 25000, 12000)
        }
    }
}

public enum VietnameseInjectionOverride: Int, CaseIterable, Identifiable, Codable, Sendable {
    case auto = -1
    case fast = 0
    case slow = 1
    case charByChar = 2
    case selection = 3
    case emptyCharPrefix = 4

    public var id: Int { rawValue }

    @MainActor
    public var displayName: String {
        switch self {
        case .auto: return tr("Tự động", "Auto")
        case .fast: return "Fast"
        case .slow: return "Slow (IDE/Electron)"
        case .charByChar: return "Char-by-char"
        case .selection: return "Selection"
        case .emptyCharPrefix: return "Empty char"
        }
    }
}

@MainActor
public final class VietnameseInputManager: ObservableObject, SkyModule {
    public static let shared = VietnameseInputManager()
    public let moduleID = "vietnamese_input"
    public nonisolated static let syntheticEventMarker: Int64 = 0x534B_594D

    private enum InjectionMode: Equatable {
        case fast(UInt32, UInt32, UInt32)
        case slow(UInt32, UInt32, UInt32)
        case charByChar(UInt32, UInt32, UInt32)
        case selection(UInt32, UInt32, UInt32)
        case emptyCharPrefix(UInt32, UInt32, UInt32)
        case axDirect
        case passthrough
    }

    private enum Keys {
        static let enabled = "skymymac_vi_input_enabled"
        static let method = "skymymac_vi_input_method"
        static let snippets = "skymymac_vi_snippets"
        static let smartPerApp = "skymymac_vi_smart_per_app"
        static let perAppModes = "skymymac_vi_per_app_modes"
        static let perAppDelays = "skymymac_vi_per_app_delays"
        static let perAppOverrides = "skymymac_vi_per_app_overrides"
    }

    @Published public var isEnabled: Bool {
        didSet {
            if !isApplyingSmartAppSwitch {
                UserDefaults.standard.set(isEnabled, forKey: Keys.enabled)
                globalPreferredEnabled = isEnabled
                recordCurrentAppPreferenceIfNeeded(isEnabled)
            }
            KeyInterceptor.shared.isVietnameseInputEnabled = isEnabled
            if !isEnabled { engine.reset() }
            refreshExternalIMEConflict()
        }
    }

    @Published public var isSmartPerAppEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isSmartPerAppEnabled, forKey: Keys.smartPerApp)
            if isSmartPerAppEnabled {
                applySmartAppSwitch(for: NSWorkspace.shared.frontmostApplication)
            }
        }
    }

    @Published public private(set) var perAppModes: [String: Bool] {
        didSet {
            UserDefaults.standard.set(perAppModes, forKey: Keys.perAppModes)
        }
    }

    @Published public private(set) var perAppDelayPresets: [String: Int] {
        didSet {
            UserDefaults.standard.set(perAppDelayPresets, forKey: Keys.perAppDelays)
            cachedMode = nil
        }
    }

    @Published public private(set) var perAppInjectionOverrides: [String: Int] {
        didSet {
            UserDefaults.standard.set(perAppInjectionOverrides, forKey: Keys.perAppOverrides)
            cachedMode = nil
        }
    }

    @Published public private(set) var activeAppDisplayName: String = ""
    @Published public private(set) var activeAppBundleID: String = ""

    @Published public var method: InputMethodMode {
        didSet {
            UserDefaults.standard.set(method.rawValue, forKey: Keys.method)
            engine.method = method
            engine.reset()
        }
    }

    @Published public var snippets: [String: String] {
        didSet {
            UserDefaults.standard.set(snippets, forKey: Keys.snippets)
            engine.snippets = snippets
        }
    }

    @Published public private(set) var externalIMEConflictApp: String?

    private let engine = VietnameseInputEngine()
    private let injectionSemaphore = DispatchSemaphore(value: 1)
    private var appObserver: NSObjectProtocol?
    private var cachedMode: (mode: InjectionMode, bundleID: String, time: CFAbsoluteTime)?
    private var globalPreferredEnabled: Bool = false
    private var isApplyingSmartAppSwitch: Bool = false
    private var lastExternalBundleID: String = ""
    private var lastExternalAppName: String = ""

    /// Creative/Video/Terminal apps where single-key shortcuts (`J/K/L`, `I/O`, `V`, `C`, `W`)
    /// should default to English (`EN`) unless the user explicitly enables `VI` inside them.
    public nonisolated static func defaultSmartState(for bundleID: String, globalFallback: Bool) -> Bool {
        let bid = bundleID.lowercased()
        let englishPrefixes = [
            "com.adobe.",
            "com.blackmagic-design.",
            "com.autodesk.",
            "net.maxon."
        ]
        if englishPrefixes.contains(where: { bid.hasPrefix($0) }) {
            return false
        }
        let englishExact: Set<String> = [
            "com.apple.finalcut",
            "com.apple.motion",
            "com.lemon.lvoverseas",
            "org.blenderfoundation.blender",
            "com.apple.terminal",
            "com.googlecode.iterm2",
            "dev.warp.warp-stable",
            "com.mitchellh.ghostty",
            "net.kovidgoyal.kitty",
            "io.alacritty",
            "com.apple.dt.xcode"
        ]
        if englishExact.contains(bid) {
            return false
        }
        return globalFallback
    }

    private static let breakKeyCodes: Set<UInt16> = [
        48, 53, 115, 116, 117, 119, 121, 123, 124, 125, 126, // Tab, Esc, Home/PgUp/Del/End/PgDn, Arrows
        47, 43, 44, 39, 33, 30, 42, 27, 24, 50 // . , / ' [ ] \ - = `
    ]
    private static let numberKeyCodes: Set<UInt16> = [18, 19, 20, 21, 23, 22, 26, 28, 25, 29]

    private static let browserBundleIDs: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.canary", "com.google.Chrome.beta",
        "org.chromium.Chromium", "com.brave.Browser", "com.brave.Browser.beta", "com.brave.Browser.nightly",
        "com.microsoft.edgemac", "com.microsoft.edgemac.Beta", "com.microsoft.edgemac.Dev", "com.microsoft.edgemac.Canary",
        "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly",
        "company.thebrowser.Browser", "company.thebrowser.Arc", "company.thebrowser.dia",
        "com.vivaldi.Vivaldi", "com.opera.Opera", "com.operasoftware.Opera", "com.operasoftware.OperaGX",
        "com.duckduckgo.macos.browser", "ai.perplexity.comet", "com.openai.atlas", "com.kagi.kagimacOS"
    ]

    private static let slowEditorBundleIDs: Set<String> = [
        "com.google.android.studio", "com.google.android.studio-EAP",
        "com.google.antigravity-ide", "com.microsoft.VSCode", "com.todesktop.cursor",
        "com.visualstudio.code.oss", "com.vscodium",
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable",
        "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "io.alacritty",
        "dev.zed.Zed", "com.sublimetext.4", "com.sublimetext.3", "notion.id",
        "com.todesktop.230313mzl4w4u92",
        "com.tinyspeck.slackmacgap", "com.hnc.Discord",
        "ru.keepcoder.Telegram", "org.telegram.desktop",
        "com.vng.zalo", "vn.com.vng.zalo",
        "net.whatsapp.WhatsApp", "com.facebook.archon",
        "com.figma.Desktop", "md.obsidian", "com.linear",
        "com.openai.chat", "com.anthropic.claudefordesktop"
    ]

    private init() {
        let savedEnabled = UserDefaults.standard.bool(forKey: Keys.enabled)
        self.globalPreferredEnabled = savedEnabled
        if UserDefaults.standard.object(forKey: Keys.smartPerApp) != nil {
            self.isSmartPerAppEnabled = UserDefaults.standard.bool(forKey: Keys.smartPerApp)
        } else {
            self.isSmartPerAppEnabled = true
        }
        self.perAppModes = (UserDefaults.standard.dictionary(forKey: Keys.perAppModes) as? [String: Bool]) ?? [:]
        self.perAppDelayPresets = (UserDefaults.standard.dictionary(forKey: Keys.perAppDelays) as? [String: Int]) ?? [:]
        self.perAppInjectionOverrides = (UserDefaults.standard.dictionary(forKey: Keys.perAppOverrides) as? [String: Int]) ?? [:]
        self.isEnabled = savedEnabled
        if let raw = UserDefaults.standard.string(forKey: Keys.method),
           let saved = InputMethodMode(rawValue: raw) {
            self.method = saved
        } else {
            self.method = .telex
        }
        self.snippets = (UserDefaults.standard.dictionary(forKey: Keys.snippets) as? [String: String]) ?? [
            ";chao": "Xin chào,",
            ";tks": "Cảm ơn bạn rất nhiều!"
        ]
        engine.method = method
        engine.snippets = snippets
        refreshExternalIMEConflict()
    }

    public func start() {
        KeyInterceptor.shared.isVietnameseInputEnabled = isEnabled
        refreshExternalIMEConflict()
        applySmartAppSwitch(for: NSWorkspace.shared.frontmostApplication)
        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor [weak self] in
                self?.engine.reset()
                self?.cachedMode = nil
                self?.applySmartAppSwitch(for: app ?? NSWorkspace.shared.frontmostApplication)
                self?.refreshExternalIMEConflict()
            }
        }
    }

    private func applySmartAppSwitch(for app: NSRunningApplication?) {
        guard let app, let bid = app.bundleIdentifier, !bid.isEmpty else { return }
        // Ignore SkyMyMac's own popover activation so clicking our menu bar icon keeps tracking the target app
        if bid == Bundle.main.bundleIdentifier || bid == "com.opensource.skymymac" {
            return
        }
        lastExternalBundleID = bid
        lastExternalAppName = app.localizedName ?? bid
        activeAppDisplayName = lastExternalAppName
        activeAppBundleID = bid

        guard isSmartPerAppEnabled else { return }
        let desired = perAppModes[bid] ?? Self.defaultSmartState(for: bid, globalFallback: globalPreferredEnabled)
        if desired != isEnabled {
            isApplyingSmartAppSwitch = true
            isEnabled = desired
            isApplyingSmartAppSwitch = false
        }
    }

    public func delayPreset(for bundleID: String) -> VietnameseDelayPreset {
        guard let raw = perAppDelayPresets[bundleID], let parsed = VietnameseDelayPreset(rawValue: raw) else {
            return .auto
        }
        return parsed
    }

    public func setDelayPreset(_ preset: VietnameseDelayPreset, for bundleID: String) {
        guard !bundleID.isEmpty else { return }
        if preset == .auto {
            perAppDelayPresets.removeValue(forKey: bundleID)
        } else {
            perAppDelayPresets[bundleID] = preset.rawValue
        }
    }

    public func injectionOverride(for bundleID: String) -> VietnameseInjectionOverride {
        guard let raw = perAppInjectionOverrides[bundleID], let parsed = VietnameseInjectionOverride(rawValue: raw) else {
            return .auto
        }
        return parsed
    }

    public func setInjectionOverride(_ overrideMode: VietnameseInjectionOverride, for bundleID: String) {
        guard !bundleID.isEmpty else { return }
        if overrideMode == .auto {
            perAppInjectionOverrides.removeValue(forKey: bundleID)
        } else {
            perAppInjectionOverrides[bundleID] = overrideMode.rawValue
        }
    }

    public nonisolated static func resolveDelayTuple(
        base: (UInt32, UInt32, UInt32),
        preset: VietnameseDelayPreset
    ) -> (UInt32, UInt32, UInt32) {
        preset.delays ?? base
    }

    private func recordCurrentAppPreferenceIfNeeded(_ state: Bool) {
        guard isSmartPerAppEnabled else { return }
        let targetBid: String
        if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
           front != Bundle.main.bundleIdentifier,
           front != "com.opensource.skymymac" {
            targetBid = front
        } else {
            targetBid = lastExternalBundleID
        }
        guard !targetBid.isEmpty else { return }
        perAppModes[targetBid] = state
    }

    public func clearPerAppRules() {
        perAppModes.removeAll()
        perAppDelayPresets.removeAll()
        perAppInjectionOverrides.removeAll()
    }

    public func stop() {
        engine.reset()
        if let appObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appObserver)
            self.appObserver = nil
        }
    }

    public func setPopoverVisible(_ visible: Bool) {
        if visible { refreshExternalIMEConflict() }
    }

    public func refreshExternalIMEConflict() {
        guard isEnabled else {
            externalIMEConflictApp = nil
            return
        }
        let conflicting = NSWorkspace.shared.runningApplications.first { app in
            let name = (app.localizedName ?? "").lowercased()
            let bid = (app.bundleIdentifier ?? "").lowercased()
            return name.contains("gonhanh") || bid.contains("gonhanh") || name.contains("evkey") || name.contains("unikey")
        }
        externalIMEConflictApp = conflicting?.localizedName
    }

    public func toggleEnabled() {
        isEnabled.toggle()
        HUDToastManager.shared.show(
            icon: isEnabled ? "character.textbox" : "keyboard",
            title: isEnabled ? tr("Gõ Tiếng Việt (VI)", "Vietnamese Input (VI)") : tr("Gõ Tiếng Anh (EN)", "English Input (EN)"),
            subtitle: isEnabled ? method.title : tr("Đã tạm tắt bộ gõ", "Direct English typing"),
            tint: isEnabled ? Tone.good : Tone.muted,
            duration: 0.95
        )
    }

    public func resetBuffer() {
        engine.reset()
        cachedMode = nil
    }

    public func addSnippet(trigger: String, expansion: String) {
        let key = trigger.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let val = expansion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !val.isEmpty else { return }
        snippets[key] = val
    }

    public func removeSnippet(trigger: String) {
        snippets.removeValue(forKey: trigger)
    }

    public func handleKeyEvent(proxy: CGEventTapProxy, event: CGEvent, keyCode: UInt16, flags: CGEventFlags) -> Bool {
        guard isEnabled else { return false }

        // Never intercept password fields or macOS Secure Event Input sessions
        if IsSecureEventInputEnabled() {
            engine.reset()
            cachedMode = nil
            return false
        }

        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
            engine.reset()
            return false
        }

        let blockingMods = flags.intersection([.maskCommand, .maskControl, .maskAlternate])
        if !blockingMods.isEmpty {
            engine.reset()
            return false
        }

        if keyCode == 51 {
            engine.handleBackspace()
            return false
        }

        if keyCode == 48 || keyCode == 36 || keyCode == 76 || keyCode == 53 {
            cachedMode = nil
        }

        let mode = detectInjectionMode()
        if case .passthrough = mode {
            engine.reset()
            return false
        }

        if keyCode == 49 || keyCode == 36 || keyCode == 76 {
            if let snippetResult = engine.processWordBoundarySnippet(isSpace: keyCode == 49) {
                injectReplacement(snippetResult, appendSpace: keyCode == 49, mode: mode, proxy: proxy)
                if keyCode != 49 {
                    postReturnKey(proxy: proxy)
                }
                return true
            }
            return false
        }

        let isShift = flags.contains(.maskShift)
        if Self.breakKeyCodes.contains(keyCode) || (isShift && Self.numberKeyCodes.contains(keyCode)) {
            engine.reset()
            return false
        }

        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &chars)
        guard length == 1, let scalar = UnicodeScalar(chars[0]) else {
            engine.reset()
            return false
        }

        let ch = Character(scalar)
        guard let result = engine.process(character: ch) else {
            return false
        }

        injectReplacement(result, appendSpace: false, mode: mode, proxy: proxy)
        return true
    }

    /// Mirrors GoNhanh's `detectMethod()` with a 200ms cache so AX role lookup runs at most once per 200ms.
    private func detectInjectionMode() -> InjectionMode {
        let now = CFAbsoluteTimeGetCurrent()
        let frontBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        if let cached = cachedMode, cached.bundleID == frontBundle, now - cached.time < 0.2 {
            return cached.mode
        }

        var bundleId = frontBundle
        var role: String?
        var subrole: String?
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, 0.05)
        var focusedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
           let el = focusedRef {
            let axEl = el as! AXUIElement
            var roleVal: CFTypeRef?
            if AXUIElementCopyAttributeValue(axEl, kAXRoleAttribute as CFString, &roleVal) == .success {
                role = roleVal as? String
            }
            var subroleVal: CFTypeRef?
            if AXUIElementCopyAttributeValue(axEl, kAXSubroleAttribute as CFString, &subroleVal) == .success {
                subrole = subroleVal as? String
            }
            var pid: pid_t = 0
            if AXUIElementGetPid(axEl, &pid) == .success,
               let ownerBid = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier {
                bundleId = ownerBid
            }
        }

        var baseMode: InjectionMode
        if role == "AXSecureTextField" || subrole == "AXSecureTextField" || IsSecureEventInputEnabled() {
            baseMode = .passthrough
        } else if ["com.apple.ScreenContinuity", "com.carriez.rustdesk", "com.philandro.anydesk", "com.teamviewer.TeamViewer"].contains(bundleId) {
            baseMode = .passthrough
        } else if role == "AXComboBox" || role == "AXSearchField" {
            baseMode = .selection(1000, 3000, 2000)
        } else if bundleId == "com.apple.Spotlight" || bundleId == "com.apple.systemuiserver" {
            baseMode = .axDirect
        } else if bundleId == "com.apple.Safari" || bundleId == "com.apple.SafariTechnologyPreview" {
            baseMode = (role == "AXTextField") ? .emptyCharPrefix(3000, 8000, 3000) : .charByChar(3000, 8000, 3000)
        } else if Self.browserBundleIDs.contains(bundleId) {
            // Matching GoNhanh RustBridge.swift:2011: emptyCharPrefix + medium delays for all Chromium/Firefox/Arc browsers
            baseMode = .emptyCharPrefix(3000, 8000, 3000)
        } else if bundleId == "com.microsoft.Word" || bundleId == "com.microsoft.Excel" {
            baseMode = .slow(3000, 8000, 3000)
        } else if bundleId == "com.microsoft.Outlook" {
            baseMode = .slow(8000, 15000, 8000)
        } else if bundleId == "notion.id"
                    || bundleId == "com.google.android.studio"
                    || bundleId == "com.google.android.studio-EAP"
                    || bundleId.lowercased().contains("android.studio")
                    || bundleId == "com.google.antigravity-ide"
                    || bundleId == "com.todesktop.230313mzl4w4u92"
                    || bundleId == "com.anthropic.claudefordesktop" {
            // Heavy JCEF / Electron / IDE chat panes (Android Studio, Antigravity, Notion, Claude): GoNhanh "Very High" preset
            baseMode = .slow(12000, 25000, 12000)
        } else if Self.slowEditorBundleIDs.contains(bundleId)
                    || bundleId.hasPrefix("com.jetbrains")
                    || bundleId.lowercased().contains("electron") {
            // Code editors, JetBrains IDEs & terminals: GoNhanh "High" preset (8ms / 25ms / 8ms)
            baseMode = .slow(8000, 25000, 8000)
        } else if bundleId.hasPrefix("com.adobe.") {
            baseMode = .charByChar(3000, 8000, 3000)
        } else {
            baseMode = .fast(1000, 3000, 1500)
        }

        // Apply per-app user delay & injection overrides (GoNhanh PerAppConfig style)
        let mode = applyPerAppOverrides(to: baseMode, bundleID: bundleId)
        cachedMode = (mode, frontBundle, now)
        return mode
    }

    private func applyPerAppOverrides(to base: InjectionMode, bundleID: String) -> InjectionMode {
        guard case .passthrough = base else {
            let preset = delayPreset(for: bundleID)
            let overrideMethod = injectionOverride(for: bundleID)
            if preset == .auto && overrideMethod == .auto {
                return base
            }

            let baseDelays: (UInt32, UInt32, UInt32)
            switch base {
            case .fast(let a, let b, let c),
                 .slow(let a, let b, let c),
                 .charByChar(let a, let b, let c),
                 .selection(let a, let b, let c),
                 .emptyCharPrefix(let a, let b, let c):
                baseDelays = (a, b, c)
            case .axDirect, .passthrough:
                baseDelays = (1000, 3000, 1500)
            }

            let d = Self.resolveDelayTuple(base: baseDelays, preset: preset)
            switch overrideMethod {
            case .auto:
                switch base {
                case .fast: return .fast(d.0, d.1, d.2)
                case .slow: return .slow(d.0, d.1, d.2)
                case .charByChar: return .charByChar(d.0, d.1, d.2)
                case .selection: return .selection(d.0, d.1, d.2)
                case .emptyCharPrefix: return .emptyCharPrefix(d.0, d.1, d.2)
                case .axDirect: return .axDirect
                case .passthrough: return .passthrough
                }
            case .fast: return .fast(d.0, d.1, d.2)
            case .slow: return .slow(d.0, d.1, d.2)
            case .charByChar: return .charByChar(d.0, d.1, d.2)
            case .selection: return .selection(d.0, d.1, d.2)
            case .emptyCharPrefix: return .emptyCharPrefix(d.0, d.1, d.2)
            }
        }
        return base
    }

    private func injectReplacement(_ result: KeyTransformResult, appendSpace: Bool, mode: InjectionMode, proxy: CGEventTapProxy) {
        injectionSemaphore.wait()
        defer { injectionSemaphore.signal() }

        let text = appendSpace ? (result.replacement + " ") : result.replacement

        // Exact GoNhanh RustBridge.swift architecture:
        // Post via `.cgSessionEventTap` with atomic chunkSize=20 (except `.charByChar` which uses chunkSize=1),
        // and 20ms post-injection settle time for `.slow` apps (IDEs / Electron / JCEF / Terminals).
        switch mode {
        case .selection(let d0, let d1, let d2):
            injectViaSelection(bs: result.backspaceCount, text: text, delays: (d0, d1, d2))
            usleep(5000)
        case .axDirect:
            if !injectViaAXWithRetry(bs: result.backspaceCount, text: text) {
                injectViaAutocomplete(bs: result.backspaceCount, text: text, proxy: proxy)
            }
            usleep(5000)
        case .emptyCharPrefix(let d0, let d1, let d2):
            injectViaBackspace(bs: result.backspaceCount, text: text, delays: (d0, d1, d2), charByChar: false, emptyCharPrefix: true)
            usleep(5000)
        case .charByChar(let d0, let d1, let d2):
            injectViaBackspace(bs: result.backspaceCount, text: text, delays: (d0, d1, d2), charByChar: true, emptyCharPrefix: false)
            usleep(5000)
        case .slow(let d0, let d1, let d2):
            injectViaBackspace(bs: result.backspaceCount, text: text, delays: (d0, d1, d2), charByChar: false, emptyCharPrefix: false)
            usleep(20000)
        case .fast(let d0, let d1, let d2):
            injectViaBackspace(bs: result.backspaceCount, text: text, delays: (d0, d1, d2), charByChar: false, emptyCharPrefix: false)
            usleep(5000)
        case .passthrough:
            break
        }
    }

    private func postReturnKey(proxy: CGEventTapProxy) {
        guard let src = CGEventSource(stateID: .privateState),
              let dn = CGEvent(keyboardEventSource: src, virtualKey: 36, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: 36, keyDown: false) else { return }
        dn.flags = []; up.flags = []
        dn.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventMarker)
        up.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventMarker)
        dn.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
    }

    private func injectViaBackspace(
        bs: Int,
        text: String,
        delays: (UInt32, UInt32, UInt32),
        charByChar: Bool,
        emptyCharPrefix: Bool
    ) {
        guard let src = CGEventSource(stateID: .privateState) else { return }
        var totalBS = bs

        if emptyCharPrefix {
            let emptyChar: [UniChar] = [0x202F]
            if let dn = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: true),
               let up = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: false) {
                dn.flags = []; up.flags = []
                dn.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventMarker)
                up.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventMarker)
                dn.keyboardSetUnicodeString(stringLength: 1, unicodeString: emptyChar)
                up.keyboardSetUnicodeString(stringLength: 1, unicodeString: emptyChar)
                dn.post(tap: .cgSessionEventTap)
                up.post(tap: .cgSessionEventTap)
            }
            usleep(delays.0 > 0 ? delays.0 : 1000)
            totalBS += 1
        }

        for _ in 0..<totalBS {
            if let dn = CGEvent(keyboardEventSource: src, virtualKey: 51, keyDown: true),
               let up = CGEvent(keyboardEventSource: src, virtualKey: 51, keyDown: false) {
                dn.flags = []; up.flags = []
                dn.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventMarker)
                up.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventMarker)
                dn.post(tap: .cgSessionEventTap)
                up.post(tap: .cgSessionEventTap)
            }
            usleep(delays.0)
        }
        if totalBS > 0 {
            usleep(delays.1)
        }

        postUnicodeChunks(text, source: src, delay: delays.2, chunkSize: charByChar ? 1 : 20, proxy: nil)
    }

    private func injectViaSelection(bs: Int, text: String, delays: (UInt32, UInt32, UInt32)) {
        guard let src = CGEventSource(stateID: .privateState) else { return }
        let selDelay = delays.0 > 0 ? delays.0 : 1000
        let waitDelay = delays.1 > 0 ? delays.1 : 3000
        let textDelay = delays.2 > 0 ? delays.2 : 2000

        if bs > 0 {
            let keyCode: CGKeyCode = text.isEmpty ? 51 : 123 // Backspace or Left Arrow
            let flags: CGEventFlags = text.isEmpty ? [] : .maskShift
            for _ in 0..<bs {
                if let dn = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true),
                   let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) {
                    dn.flags = flags; up.flags = flags
                    dn.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventMarker)
                    up.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventMarker)
                    dn.post(tap: .cgSessionEventTap)
                    up.post(tap: .cgSessionEventTap)
                }
                usleep(selDelay)
            }
            usleep(waitDelay)
        }
        postUnicodeChunks(text, source: src, delay: textDelay, chunkSize: 20, proxy: nil)
    }

    private func injectViaAutocomplete(bs: Int, text: String, proxy: CGEventTapProxy) {
        guard let src = CGEventSource(stateID: .privateState) else { return }
        if let fdn = CGEvent(keyboardEventSource: src, virtualKey: 117, keyDown: true),
           let fup = CGEvent(keyboardEventSource: src, virtualKey: 117, keyDown: false) {
            fdn.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventMarker)
            fup.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventMarker)
            fdn.tapPostEvent(proxy)
            fup.tapPostEvent(proxy)
        }
        usleep(3000)

        for _ in 0..<bs {
            if let dn = CGEvent(keyboardEventSource: src, virtualKey: 51, keyDown: true),
               let up = CGEvent(keyboardEventSource: src, virtualKey: 51, keyDown: false) {
                dn.flags = []; up.flags = []
                dn.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventMarker)
                up.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventMarker)
                dn.tapPostEvent(proxy)
                up.tapPostEvent(proxy)
            }
            usleep(1000)
        }
        if bs > 0 { usleep(5000) }
        postUnicodeChunks(text, source: src, delay: 0, chunkSize: 20, proxy: proxy)
    }

    private func postUnicodeChunks(
        _ text: String,
        source: CGEventSource,
        delay: UInt32,
        chunkSize: Int,
        proxy: CGEventTapProxy?
    ) {
        let utf16 = Array(text.utf16)
        var offset = 0
        while offset < utf16.count {
            let end = min(offset + chunkSize, utf16.count)
            let chunk = Array(utf16[offset..<end])
            if let dn = CGEvent(keyboardEventSource: srcOr(source), virtualKey: 0, keyDown: true),
               let up = CGEvent(keyboardEventSource: srcOr(source), virtualKey: 0, keyDown: false) {
                dn.flags = []; up.flags = []
                dn.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventMarker)
                up.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventMarker)
                dn.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                up.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                if let proxy {
                    dn.tapPostEvent(proxy)
                    up.tapPostEvent(proxy)
                } else {
                    dn.post(tap: .cgSessionEventTap)
                    up.post(tap: .cgSessionEventTap)
                }
            }
            if delay > 0 && end < utf16.count {
                usleep(delay)
            }
            offset = end
        }
    }

    private func srcOr(_ source: CGEventSource) -> CGEventSource { source }

    private func injectViaAXWithRetry(bs: Int, text: String) -> Bool {
        for attempt in 0..<3 {
            if attempt > 0 { usleep(5000) }
            if injectViaAX(bs: bs, text: text) { return true }
        }
        return false
    }

    private func injectViaAX(bs: Int, text: String) -> Bool {
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, 0.1)
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
              let ref = focusedRef else { return false }
        let axEl = ref as! AXUIElement

        var valueRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axEl, kAXValueAttribute as CFString, &valueRef) == .success else { return false }
        let fullText = (valueRef as? String) ?? ""

        var rangeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axEl, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
              let rv = rangeRef else { return false }
        var range = CFRange()
        guard AXValueGetValue(rv as! AXValue, .cfRange, &range), range.location >= 0 else { return false }

        let utf16View = fullText.utf16
        let cursorUTF16 = min(max(0, range.location), utf16View.count)
        let selectionEndUTF16 = min(cursorUTF16 + max(0, range.length), utf16View.count)

        let cursorIdx = utf16View.index(utf16View.startIndex, offsetBy: cursorUTF16)
        let suffixStartIdx = utf16View.index(utf16View.startIndex, offsetBy: selectionEndUTF16)

        let beforeCursor = String(fullText[..<cursorIdx])
        let charsToKeep = max(0, beforeCursor.count - bs)
        let prefixEndIdx = beforeCursor.index(beforeCursor.startIndex, offsetBy: charsToKeep)
        let prefix = String(beforeCursor[..<prefixEndIdx])
        let suffix = String(fullText[suffixStartIdx...])
        let newText = (prefix + text + suffix).precomposedStringWithCanonicalMapping

        guard AXUIElementSetAttributeValue(axEl, kAXValueAttribute as CFString, newText as CFTypeRef) == .success else {
            return false
        }
        var newCursor = CFRange(location: prefix.utf16.count + text.utf16.count, length: 0)
        if let newRange = AXValueCreate(.cfRange, &newCursor) {
            AXUIElementSetAttributeValue(axEl, kAXSelectedTextRangeAttribute as CFString, newRange)
        }
        return true
    }
}
