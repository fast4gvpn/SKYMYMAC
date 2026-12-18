import Foundation
import AppKit
import IOBluetooth
import CoreBluetooth
import CoreAudio
import AudioToolbox
import ApplicationServices
import Combine

public enum AirPodsAudioChannelMode: String, CaseIterable, Identifiable, Sendable {
    case both = "both"
    case muteLeft = "mute_left"
    case muteRight = "mute_right"

    public var id: String { rawValue }

    @MainActor
    public var title: String {
        switch self {
        case .both: return tr("Nghe 2 tai", "Both Ears")
        case .muteLeft: return tr("Tắt âm Trái", "Mute Left")
        case .muteRight: return tr("Tắt âm Phải", "Mute Right")
        }
    }
}

public enum AirPodsListeningMode: UInt8, CaseIterable, Identifiable, Sendable {
    case off = 1
    case anc = 2
    case transparency = 3
    case adaptive = 4

    public var id: UInt8 { rawValue }

    @MainActor
    public var title: String {
        switch self {
        case .off: return tr("Tắt", "Off")
        case .anc: return tr("Chống ồn", "ANC")
        case .transparency: return tr("Xuyên âm", "Aware")
        case .adaptive: return tr("Thích ứng", "Adapt")
        }
    }

    /// Parses localized macOS Control Center / System Settings listening mode titles (VI & EN).
    public nonisolated static func parse(label: String) -> AirPodsListeningMode? {
        let lower = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch lower {
        case "tắt", "off":
            return .off
        case "khử tiếng ồn", "chống ồn", "noise cancellation":
            return .anc
        case "xuyên âm", "transparency":
            return .transparency
        case "thích ứng", "adaptive":
            return .adaptive
        default:
            return nil
        }
    }
}

/// Auto-detects connected AirPods & Bluetooth headphones via BOTH `CoreAudio` (zero-permission, instant)
/// and `IOBluetooth` + `CoreBluetooth` (for genuine Apple L/R/Case battery), switches Listening Mode reliably
/// via macOS Control Center Accessibility (working on both genuine & Hổ Vằn / JieLi AirPods), and provides
/// hardware Stereo Balance + Per-Channel Single-Ear Mute.
@MainActor
public final class AirPodsManager: NSObject, ObservableObject, SkyModule, @preconcurrency CBCentralManagerDelegate {
    public static let shared = AirPodsManager()
    public let moduleID = "airpods"

    private enum Keys {
        static let preferredMode = "skymymac_airpods_preferred_mode"
        static let lockMode = "skymymac_airpods_lock_mode"
        static let cachedMode = "skymymac_airpods_last_confirmed_mode"
    }

    @Published public private(set) var hasConnectedAirPods: Bool = false
    @Published public private(set) var deviceName: String = ""
    @Published public private(set) var connectedAudioDeviceID: AudioDeviceID = 0
    @Published public private(set) var isBluetoothAuthorized: Bool = true
    @Published public private(set) var currentMode: AirPodsListeningMode?
    @Published public private(set) var supportedModes: [AirPodsListeningMode] = [.off, .anc, .transparency, .adaptive]
    @Published public private(set) var leftBattery: Int?
    @Published public private(set) var rightBattery: Int?
    @Published public private(set) var caseBattery: Int?
    @Published public private(set) var statusNote: String?
    @Published public private(set) var isSwitchingMode: Bool = false

    @Published public var audioChannelMode: AirPodsAudioChannelMode = .both {
        didSet {
            applySingleEarMute(audioChannelMode)
        }
    }

    @Published public var preferredMode: AirPodsListeningMode {
        didSet {
            UserDefaults.standard.set(Int(preferredMode.rawValue), forKey: Keys.preferredMode)
        }
    }

    @Published public var lockModeEnabled: Bool {
        didSet {
            UserDefaults.standard.set(lockModeEnabled, forKey: Keys.lockMode)
            syncMonitorTimer()
        }
    }

    /// Hook provided by AppMain so Control Center AX switching never dismisses SkyMyMac's popover.
    public var onTemporaryExternalFocusChange: ((Bool) -> Void)?

    private var monitorTimer: Timer?
    private var connectNote: IOBluetoothUserNotification?
    private var centralManager: CBCentralManager?
    private var audioListenersRegistered = false
    private var isPopoverVisible = false
    private var wasConnected = false
    private var hasSentLocalListeningWrite = false
    private var lastForcedApplyAt: Date = .distantPast

    private override init() {
        let savedRaw = UInt8(UserDefaults.standard.integer(forKey: Keys.preferredMode))
        self.preferredMode = AirPodsListeningMode(rawValue: savedRaw) ?? .anc
        let cachedRaw = UInt8(UserDefaults.standard.integer(forKey: Keys.cachedMode))
        self.currentMode = AirPodsListeningMode(rawValue: cachedRaw)
        self.lockModeEnabled = UserDefaults.standard.bool(forKey: Keys.lockMode)
        super.init()
    }

    public func start() {
        registerCoreAudioListeners()
        requestBluetoothAuthorizationIfNeeded()
        connectNote = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(handleBluetoothConnect(_:device:)))
        refreshStatus()
        syncMonitorTimer()
    }

    public func stop() {
        if audioChannelMode != .both {
            applySingleEarMute(.both)
        }
        monitorTimer?.invalidate()
        monitorTimer = nil
        connectNote?.unregister()
        connectNote = nil
    }

    public func setPopoverVisible(_ visible: Bool) {
        isPopoverVisible = visible
        if visible {
            refreshStatus()
        }
        syncMonitorTimer()
    }

    public func requestBluetoothAuthorizationIfNeeded() {
        let auth = CBCentralManager.authorization
        isBluetoothAuthorized = (auth != .denied && auth != .restricted)
        if centralManager == nil && auth != .denied && auth != .restricted {
            centralManager = CBCentralManager(
                delegate: self,
                queue: .main,
                options: [CBCentralManagerOptionShowPowerAlertKey: false]
            )
        }
    }

    public func openBluetoothPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth") {
            NSWorkspace.shared.open(url)
        }
    }

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let auth = CBCentralManager.authorization
        isBluetoothAuthorized = (auth == .allowedAlways)
        refreshStatus()
    }

    private func registerCoreAudioListeners() {
        guard !audioListenersRegistered else { return }
        audioListenersRegistered = true
        let sysObj = AudioObjectID(kAudioObjectSystemObject)
        for sel in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            var addr = AudioObjectPropertyAddress(
                mSelector: sel,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectAddPropertyListenerBlock(sysObj, &addr, DispatchQueue.main) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.refreshStatus()
                }
            }
        }
    }

    @objc private func handleBluetoothConnect(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        hasSentLocalListeningWrite = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            MainActor.assumeIsolated {
                self?.refreshStatus()
                self?.syncMonitorTimer()
            }
        }
    }

    /// Switches Listening Mode reliably via macOS Control Center (and updates badge + button to verified state).
    public func selectMode(_ mode: AirPodsListeningMode) {
        guard !isSwitchingMode else { return }
        preferredMode = mode
        applyListeningMode(mode)
    }

    /// Manually syncs current Listening Mode & supported modes from macOS Control Center.
    public func syncListeningModeFromSystem() {
        guard hasConnectedAirPods, !isSwitchingMode else { return }
        applyListeningMode(nil)
    }

    public func refreshStatus() {
        let auth = CBCentralManager.authorization
        isBluetoothAuthorized = (auth != .denied && auth != .restricted)

        let coreAudioHit = Self.findBluetoothOutputAudioDevice()
        let btDevice = findConnectedAirPods(matchingHintName: coreAudioHit?.name)

        guard btDevice != nil || coreAudioHit != nil else {
            if wasConnected && audioChannelMode != .both {
                audioChannelMode = .both
            }
            hasConnectedAirPods = false
            wasConnected = false
            hasSentLocalListeningWrite = false
            connectedAudioDeviceID = 0
            deviceName = ""
            leftBattery = nil
            rightBattery = nil
            caseBattery = nil
            statusNote = nil
            supportedModes = [.off, .anc, .transparency, .adaptive]
            syncMonitorTimer()
            return
        }

        let newlyConnected = !wasConnected
        wasConnected = true
        hasConnectedAirPods = true
        connectedAudioDeviceID = coreAudioHit?.id ?? currentDefaultOutputDeviceID()
        deviceName = coreAudioHit?.name ?? btDevice?.name ?? "AirPods"

        if let device = btDevice {
            leftBattery = readValidBattery(device, selectorName: "batteryPercentLeft")
                ?? readValidBattery(device, selectorName: "batteryPercentSingle")
            rightBattery = readValidBattery(device, selectorName: "batteryPercentRight")
            caseBattery = readValidBattery(device, selectorName: "batteryPercentCase")

            // Only trust IOBluetoothDevice.listeningMode when we have NOT contaminated its local cache with setListeningMode:
            if !hasSentLocalListeningWrite,
               let rawMode = readListeningMode(device),
               let parsed = AirPodsListeningMode(rawValue: rawMode) {
                setConfirmedMode(parsed, updatePreferred: !lockModeEnabled)

                if lockModeEnabled && parsed != preferredMode && Date().timeIntervalSince(lastForcedApplyAt) >= 2.0 {
                    lastForcedApplyAt = Date()
                    applyListeningMode(preferredMode)
                }
            }
        } else {
            leftBattery = nil
            rightBattery = nil
            caseBattery = nil
        }

        if newlyConnected {
            // Leave supportedModes intact until user interacts or queries
        }
    }

    private func setConfirmedMode(_ mode: AirPodsListeningMode, updatePreferred: Bool = true) {
        currentMode = mode
        if updatePreferred {
            preferredMode = mode
        }
        UserDefaults.standard.set(Int(mode.rawValue), forKey: Keys.cachedMode)
    }

    private func syncMonitorTimer() {
        let needsPoll = (hasConnectedAirPods && (lockModeEnabled || isPopoverVisible)) || (isPopoverVisible && !hasConnectedAirPods)
        guard needsPoll else {
            monitorTimer?.invalidate()
            monitorTimer = nil
            return
        }
        guard monitorTimer == nil else { return }
        let t = Timer(timeInterval: 2.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshStatus()
            }
        }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        monitorTimer = t
    }

    /// Switches (when `target != nil`) or reads (`target == nil`) AirPods Listening Mode directly via Control Center Sound menu.
    private func applyListeningMode(_ target: AirPodsListeningMode?) {
        guard hasConnectedAirPods else { return }
        guard AXIsProcessTrusted() else {
            statusNote = tr(
                "Cần cấp quyền Trợ năng (Accessibility) để đổi chế độ Chống ồn từ SkyMyMac.",
                "Grant Accessibility permission to switch Listening Mode."
            )
            return
        }

        let targetName = deviceName
        isSwitchingMode = true
        onTemporaryExternalFocusChange?(true)

        DispatchQueue.global(qos: .userInitiated).async {
            let result = Self.performControlCenterSoundAction(deviceName: targetName, targetMode: target)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.onTemporaryExternalFocusChange?(false)
                self.isSwitchingMode = false

                if !result.availableModes.isEmpty {
                    self.supportedModes = result.availableModes
                }

                if let active = result.activeMode {
                    self.setConfirmedMode(active)
                }

                if let target {
                    if let fail = result.failure {
                        self.statusNote = fail.localizedText(deviceName: targetName)
                    } else if !result.availableModes.isEmpty && !result.availableModes.contains(target) {
                        self.statusNote = tr(
                            "Tai nghe này chỉ hỗ trợ: \(result.availableModes.map(\.title).joined(separator: " / ")).",
                            "This headset only supports: \(result.availableModes.map(\.title).joined(separator: " / "))."
                        )
                    } else {
                        self.setConfirmedMode(result.activeMode ?? target)
                        let finalTitle = (result.activeMode ?? target).title
                        self.statusNote = tr("Đã chuyển sang chế độ \(finalTitle).", "Switched to \(finalTitle).")
                        HUDToastManager.shared.show(
                            icon: "airpodspro",
                            title: tr("Tai nghe: \(finalTitle)", "AirPods: \(finalTitle)"),
                            tint: Tone.good
                        )
                    }
                } else if let active = result.activeMode {
                    self.statusNote = tr("Đang ở chế độ \(active.title).", "Active mode: \(active.title).")
                } else if let fail = result.failure {
                    self.statusNote = fail.localizedText(deviceName: targetName)
                }
            }
        }
    }

    // MARK: - Control Center Sound AX Bridge

    private enum ControlCenterFailure: Sendable {
        case controlCenterNotFound
        case menuBarUnavailable
        case soundIconMissing
        case modeListNotFound

        @MainActor
        func localizedText(deviceName: String) -> String {
            switch self {
            case .controlCenterNotFound:
                return tr("Không tìm thấy Control Center macOS.", "macOS Control Center not found.")
            case .menuBarUnavailable:
                return tr("Không đọc được thanh menu hệ thống.", "Could not access system menu bar.")
            case .soundIconMissing:
                return tr("Hãy bật icon Âm thanh hoặc Control Center trên Menu Bar macOS.", "Enable Sound or Control Center in macOS Menu Bar.")
            case .modeListNotFound:
                return tr(
                    "Hãy chọn đầu ra là \(deviceName) hoặc bật icon Âm thanh trên thanh Menu Bar.",
                    "Select \(deviceName) as output in Sound settings."
                )
            }
        }
    }

    private struct ControlCenterResult: Sendable {
        let activeMode: AirPodsListeningMode?
        let availableModes: [AirPodsListeningMode]
        let failure: ControlCenterFailure?
    }

    private nonisolated static func performControlCenterSoundAction(
        deviceName: String,
        targetMode: AirPodsListeningMode?
    ) -> ControlCenterResult {
        guard let ccPID = NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.apple.controlcenter")
            .first?.processIdentifier else {
            return ControlCenterResult(activeMode: nil, availableModes: [], failure: .controlCenterNotFound)
        }

        let appEl = AXUIElementCreateApplication(ccPID)
        var extrasRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, "AXExtrasMenuBar" as CFString, &extrasRef) == .success,
              let extrasBar = extrasRef else {
            return ControlCenterResult(activeMode: nil, availableModes: [], failure: .menuBarUnavailable)
        }

        var itemsRef: CFTypeRef?
        AXUIElementCopyAttributeValue(extrasBar as! AXUIElement, kAXChildrenAttribute as CFString, &itemsRef)
        let menuItems = (itemsRef as? [AXUIElement]) ?? []

        let soundBtn = menuItems.first { axString($0, kAXIdentifierAttribute) == "com.apple.menuextra.sound" }
        let ccBtn = menuItems.first { axString($0, kAXIdentifierAttribute) == "com.apple.menuextra.controlcenter" }

        guard let triggerBtn = soundBtn ?? ccBtn else {
            return ControlCenterResult(activeMode: nil, availableModes: [], failure: .soundIconMissing)
        }

        var openedSoundDirectly = (soundBtn != nil)
        AXUIElementPerformAction(triggerBtn, kAXPressAction as CFString)
        usleep(180_000)

        // If user hid the standalone Sound icon, click "Âm thanh" / "Sound" inside Control Center panel
        if !openedSoundDirectly {
            let windows = axWindows(of: appEl)
            if let ccSoundBtn = findElement(in: windows, matching: { el in
                let id = axString(el, kAXIdentifierAttribute) ?? ""
                let title = (axString(el, kAXTitleAttribute) ?? "").lowercased()
                let desc = (axString(el, kAXDescriptionAttribute) ?? "").lowercased()
                return id.contains("sound") || title == "âm thanh" || title == "sound" || desc == "âm thanh" || desc == "sound"
            }) {
                AXUIElementPerformAction(ccSoundBtn, kAXPressAction as CFString)
                openedSoundDirectly = true
                usleep(180_000)
            }
        }

        defer {
            // Toggle Control Center popover closed cleanly
            AXUIElementPerformAction(triggerBtn, kAXPressAction as CFString)
        }

        var windows = axWindows(of: appEl)
        let targetDevPrefix = "sound-device-\(deviceName)"

        // Ensure disclosure triangle for our AirPods is expanded if collapsed (`val == 0`)
        if let disc = findElement(in: windows, matching: { el in
            axString(el, kAXRoleAttribute) == "AXDisclosureTriangle" &&
            (axString(el, kAXIdentifierAttribute) ?? "").caseInsensitiveCompare(targetDevPrefix) == .orderedSame
        }), axIntValue(disc) == 0 {
            AXUIElementPerformAction(disc, kAXPressAction as CFString)
            usleep(160_000)
            windows = axWindows(of: appEl)
        }

        var modeElements: [(mode: AirPodsListeningMode, element: AXUIElement, isChecked: Bool)] = []
        collectModeCheckboxes(in: windows, deviceName: deviceName, into: &modeElements)

        // Retry scan once if UI took a frame longer to render
        if modeElements.isEmpty {
            usleep(150_000)
            windows = axWindows(of: appEl)
            collectModeCheckboxes(in: windows, deviceName: deviceName, into: &modeElements)
        }

        guard !modeElements.isEmpty else {
            return ControlCenterResult(activeMode: nil, availableModes: [], failure: .modeListNotFound)
        }

        let avail = modeElements.map(\.mode)
        var currentChecked = modeElements.first(where: \.isChecked)?.mode

        if let targetMode, let entry = modeElements.first(where: { $0.mode == targetMode }) {
            if !entry.isChecked {
                AXUIElementPerformAction(entry.element, kAXPressAction as CFString)
                usleep(160_000)
                // Re-read checkbox state to confirm real switch!
                var refreshed: [(mode: AirPodsListeningMode, element: AXUIElement, isChecked: Bool)] = []
                collectModeCheckboxes(in: axWindows(of: appEl), deviceName: deviceName, into: &refreshed)
                currentChecked = refreshed.first(where: \.isChecked)?.mode ?? targetMode
            } else {
                currentChecked = targetMode
            }
        }

        return ControlCenterResult(activeMode: currentChecked, availableModes: avail, failure: nil)
    }

    private nonisolated static func axWindows(of appEl: AXUIElement) -> [AXUIElement] {
        var ref: CFTypeRef?
        AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &ref)
        return (ref as? [AXUIElement]) ?? []
    }

    private nonisolated static func axString(_ el: AXUIElement, _ attr: String) -> String? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &ref) == .success else { return nil }
        return ref as? String
    }

    private nonisolated static func axIntValue(_ el: AXUIElement) -> Int? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXValueAttribute as CFString, &ref) == .success else { return nil }
        if let n = ref as? NSNumber { return n.intValue }
        if let b = ref as? Bool { return b ? 1 : 0 }
        return nil
    }

    private nonisolated static func findElement(in roots: [AXUIElement], depth: Int = 0, matching: (AXUIElement) -> Bool) -> AXUIElement? {
        guard depth <= 8 else { return nil }
        for el in roots {
            if matching(el) { return el }
            var sub: CFTypeRef?
            AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &sub)
            if let children = sub as? [AXUIElement],
               let found = findElement(in: children, depth: depth + 1, matching: matching) {
                return found
            }
        }
        return nil
    }

    private nonisolated static func collectModeCheckboxes(
        in roots: [AXUIElement],
        deviceName: String,
        depth: Int = 0,
        into out: inout [(mode: AirPodsListeningMode, element: AXUIElement, isChecked: Bool)]
    ) {
        guard depth <= 8 else { return }
        let expectedID = "sound-device-\(deviceName)"
        for el in roots {
            if axString(el, kAXRoleAttribute) == "AXCheckBox" {
                let id = axString(el, kAXIdentifierAttribute) ?? ""
                let label = axString(el, kAXDescriptionAttribute) ?? axString(el, kAXTitleAttribute) ?? ""
                if (id.caseInsensitiveCompare(expectedID) == .orderedSame || id.lowercased().hasPrefix("sound-device-")),
                   let mode = AirPodsListeningMode.parse(label: label) {
                    if !out.contains(where: { $0.mode == mode }) {
                        let checked = (axIntValue(el) ?? 0) != 0
                        out.append((mode, el, checked))
                    }
                }
            }
            var sub: CFTypeRef?
            AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &sub)
            if let children = sub as? [AXUIElement], !children.isEmpty {
                collectModeCheckboxes(in: children, deviceName: deviceName, depth: depth + 1, into: &out)
            }
        }
    }

    // MARK: - Dual Discovery: CoreAudio Bluetooth Output + IOBluetooth

    /// Zero-permission CoreAudio discovery of connected AirPods / Beats / Bluetooth output headsets.
    public nonisolated static func findBluetoothOutputAudioDevice() -> (id: AudioDeviceID, name: String)? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr,
              size > 0 else { return nil }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else {
            return nil
        }

        let defaultOut = defaultOutputAudioDeviceID()
        var candidates: [(id: AudioDeviceID, name: String, score: Int)] = []

        for id in ids {
            guard hasOutputStreams(deviceID: id) else { continue }
            let transport = transportType(deviceID: id)
            let isBT = (transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE)
            guard let name = audioDeviceName(deviceID: id), !name.isEmpty else { continue }
            let lower = name.lowercased()
            let isAirPodsOrBeats = lower.contains("airpods") || lower.contains("beats")
            guard isBT || isAirPodsOrBeats else { continue }

            var score = 0
            if id == defaultOut { score += 100 }
            if isAirPodsOrBeats { score += 50 }
            if isBT { score += 20 }
            candidates.append((id, name, score))
        }

        return candidates.sorted { $0.score > $1.score }.first.map { ($0.id, $0.name) }
    }

    private nonisolated static func defaultOutputAudioDeviceID() -> AudioDeviceID {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var devID: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devID)
        return devID
    }

    private nonisolated static func hasOutputStreams(deviceID: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &addr, 0, nil, &size) == noErr else { return false }
        return size > 0
    }

    private nonisolated static func transportType(deviceID: AudioDeviceID) -> UInt32 {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var val: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &val) == noErr else { return 0 }
        return val
    }

    private nonisolated static func audioDeviceName(deviceID: AudioDeviceID) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var nameRef: CFString?
        var size = UInt32(MemoryLayout<CFString?>.size)
        let status = withUnsafeMutablePointer(to: &nameRef) { ptr in
            AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, ptr)
        }
        guard status == noErr, let name = nameRef as String? else { return nil }
        return name
    }

    private func findConnectedAirPods(matchingHintName: String?) -> IOBluetoothDevice? {
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        let hint = (matchingHintName ?? "").lowercased()
        return paired.first { dev in
            guard dev.isConnected() else { return false }
            let name = (dev.name ?? "").lowercased()
            if !hint.isEmpty && name == hint { return true }
            let supportsANC = readBoolSelector(dev, name: "isANCSupported") ?? false
            return supportsANC || name.contains("airpods") || name.contains("beats")
        }
    }

    private func readListeningMode(_ dev: IOBluetoothDevice) -> UInt8? {
        let sel = NSSelectorFromString("listeningMode")
        guard dev.responds(to: sel) else { return nil }
        typealias Fn = @convention(c) (AnyObject, Selector) -> UInt8
        let raw = unsafeBitCast(dev.method(for: sel), to: Fn.self)(dev, sel)
        return raw > 0 ? raw : nil
    }

    private func readValidBattery(_ dev: IOBluetoothDevice, selectorName: String) -> Int? {
        let sel = NSSelectorFromString(selectorName)
        guard dev.responds(to: sel) else { return nil }
        typealias Fn = @convention(c) (AnyObject, Selector) -> UInt8
        let val = Int(unsafeBitCast(dev.method(for: sel), to: Fn.self)(dev, sel))
        return (1...100).contains(val) ? val : nil
    }

    private func readBoolSelector(_ dev: IOBluetoothDevice, name: String) -> Bool? {
        let sel = NSSelectorFromString(name)
        guard dev.responds(to: sel) else { return nil }
        typealias Fn = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(dev.method(for: sel), to: Fn.self)(dev, sel)
    }

    // MARK: - Single-Ear Audio Mute (Hardware Stereo Balance + Per-Channel Scalar, keeps ANC active on both buds)

    public func setAudioChannelMode(_ mode: AirPodsAudioChannelMode) {
        audioChannelMode = mode
    }

    private func applySingleEarMute(_ mode: AirPodsAudioChannelMode) {
        // Never modify MacBook built-in speakers when AirPods are disconnected
        guard hasConnectedAirPods, connectedAudioDeviceID != 0 else { return }
        let outID = connectedAudioDeviceID

        let ch0 = readChannelVolume(deviceID: outID, channel: 0) ?? 0
        let ch1 = readChannelVolume(deviceID: outID, channel: 1) ?? 0
        let ch2 = readChannelVolume(deviceID: outID, channel: 2) ?? 0
        let currentMaxVol = max(ch0, max(ch1, ch2))
        let restoredVol: Float = currentMaxVol > 0.01 ? currentMaxVol : 0.5

        switch mode {
        case .both:
            Self.writeStereoBalance(deviceID: outID, balance: 0.5)
            writeChannelVolume(deviceID: outID, channel: 1, volume: restoredVol)
            writeChannelVolume(deviceID: outID, channel: 2, volume: restoredVol)
            statusNote = tr("Đang phát âm thanh cả 2 tai (giữ nguyên chế độ chống ồn).", "Audio restored to both earbuds.")
            HUDToastManager.shared.show(icon: "airpodspro", title: tr("AirPods: Nghe cả 2 tai", "AirPods: Both Ears"), tint: Tone.good)
        case .muteLeft:
            Self.writeStereoBalance(deviceID: outID, balance: 1.0)
            writeChannelVolume(deviceID: outID, channel: 1, volume: 0.0)
            writeChannelVolume(deviceID: outID, channel: 2, volume: restoredVol)
            statusNote = tr("Đã ngắt âm tai Trái (vẫn giữ chống ồn/xuyên âm cả 2 bên).", "Left ear muted (ANC kept active).")
            HUDToastManager.shared.show(icon: "airpodpro.right", title: tr("Đã tắt âm tai Trái (chỉ phát Phải)", "Left Ear Muted"), tint: Tone.warn)
        case .muteRight:
            Self.writeStereoBalance(deviceID: outID, balance: 0.0)
            writeChannelVolume(deviceID: outID, channel: 1, volume: restoredVol)
            writeChannelVolume(deviceID: outID, channel: 2, volume: 0.0)
            statusNote = tr("Đã ngắt âm tai Phải (vẫn giữ chống ồn/xuyên âm cả 2 bên).", "Right ear muted (ANC kept active).")
            HUDToastManager.shared.show(icon: "airpodpro.left", title: tr("Đã tắt âm tai Phải (chỉ phát Trái)", "Right Ear Muted"), tint: Tone.warn)
        }
    }

    private nonisolated static func writeStereoBalance(deviceID: AudioDeviceID, balance: Float) {
        var bal = Float32(max(0.0, min(1.0, balance)))
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainBalance,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let size = UInt32(MemoryLayout<Float32>.size)
        if AudioObjectHasProperty(deviceID, &addr) {
            AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &bal)
        }
    }

    private func currentDefaultOutputDeviceID() -> AudioDeviceID {
        Self.defaultOutputAudioDeviceID()
    }

    private func readChannelVolume(deviceID: AudioDeviceID, channel: UInt32) -> Float? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: channel
        )
        guard AudioObjectHasProperty(deviceID, &addr) else { return nil }
        var vol: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &vol) == noErr else { return nil }
        return vol
    }

    private func writeChannelVolume(deviceID: AudioDeviceID, channel: UInt32, volume: Float) {
        var v = Float32(max(0, min(1, volume)))
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: channel
        )
        let size = UInt32(MemoryLayout<Float32>.size)
        if AudioObjectHasProperty(deviceID, &addr) {
            AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &v)
        }
    }
}
