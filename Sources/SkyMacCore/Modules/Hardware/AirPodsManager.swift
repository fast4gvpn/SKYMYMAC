import Foundation
import IOBluetooth
import CoreAudio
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
}

/// Auto-detects connected AirPods, displays Left/Right/Case battery, applies preferred ANC mode,
/// and locks Listening Mode to stop accidental switching to Transparency while wearing them.
@MainActor
public final class AirPodsManager: ObservableObject, SkyModule {
    public static let shared = AirPodsManager()
    public let moduleID = "airpods"

    private enum Keys {
        static let preferredMode = "skymymac_airpods_preferred_mode"
        static let lockMode = "skymymac_airpods_lock_mode"
    }

    @Published public private(set) var hasConnectedAirPods: Bool = false
    @Published public private(set) var deviceName: String = ""
    @Published public private(set) var currentMode: AirPodsListeningMode = .anc
    @Published public private(set) var leftBattery: Int?
    @Published public private(set) var rightBattery: Int?
    @Published public private(set) var caseBattery: Int?
    @Published public private(set) var statusNote: String?
    @Published public var audioChannelMode: AirPodsAudioChannelMode = .both {
        didSet {
            applySingleEarMute(audioChannelMode)
        }
    }

    @Published public var preferredMode: AirPodsListeningMode {
        didSet {
            UserDefaults.standard.set(Int(preferredMode.rawValue), forKey: Keys.preferredMode)
            if hasConnectedAirPods {
                applyListeningMode(preferredMode)
            }
        }
    }

    @Published public var lockModeEnabled: Bool {
        didSet {
            UserDefaults.standard.set(lockModeEnabled, forKey: Keys.lockMode)
            if lockModeEnabled && hasConnectedAirPods {
                applyListeningMode(preferredMode)
            }
            syncMonitorTimer()
        }
    }

    private var monitorTimer: Timer?
    private var connectNote: IOBluetoothUserNotification?
    private var isPopoverVisible = false
    private var wasConnected = false
    private var lastForcedApplyAt: Date = .distantPast

    private init() {
        let savedRaw = UInt8(UserDefaults.standard.integer(forKey: Keys.preferredMode))
        self.preferredMode = AirPodsListeningMode(rawValue: savedRaw) ?? .anc
        self.lockModeEnabled = UserDefaults.standard.bool(forKey: Keys.lockMode)
    }

    public func start() {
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

    @objc private func handleBluetoothConnect(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            MainActor.assumeIsolated {
                self?.refreshStatus()
                self?.syncMonitorTimer()
            }
        }
    }

    public func selectMode(_ mode: AirPodsListeningMode) {
        preferredMode = mode
        applyListeningMode(mode)
    }

    public func refreshStatus() {
        guard let device = findConnectedAirPods() else {
            if wasConnected && audioChannelMode != .both {
                audioChannelMode = .both
            }
            hasConnectedAirPods = false
            wasConnected = false
            deviceName = ""
            leftBattery = nil
            rightBattery = nil
            caseBattery = nil
            statusNote = nil
            syncMonitorTimer()
            return
        }

        let newlyConnected = !wasConnected
        wasConnected = true
        hasConnectedAirPods = true
        deviceName = device.name ?? "AirPods"

        leftBattery = readValidBattery(device, selectorName: "batteryPercentLeft")
        rightBattery = readValidBattery(device, selectorName: "batteryPercentRight")
        caseBattery = readValidBattery(device, selectorName: "batteryPercentCase")

        if let rawMode = readListeningMode(device),
           let parsed = AirPodsListeningMode(rawValue: rawMode) {
            currentMode = parsed

            // Auto-apply preferred mode upon fresh connection OR lock anti-jump enforcement
            if newlyConnected && parsed != preferredMode {
                applyListeningMode(preferredMode)
            } else if lockModeEnabled && parsed != preferredMode && Date().timeIntervalSince(lastForcedApplyAt) >= 1.2 {
                lastForcedApplyAt = Date()
                applyListeningMode(preferredMode)
                statusNote = tr(
                    "Đã giữ lại \(preferredMode.title) (chống tự nhảy).",
                    "Reverted to \(preferredMode.title) (mode locked)."
                )
            }
        }
    }

    private func syncMonitorTimer() {
        // Poll actively only when AirPods are connected AND (lock is enabled OR popover is open).
        let needsPoll = (hasConnectedAirPods && (lockModeEnabled || isPopoverVisible)) || (isPopoverVisible && !hasConnectedAirPods)
        guard needsPoll else {
            monitorTimer?.invalidate()
            monitorTimer = nil
            return
        }
        guard monitorTimer == nil else { return }
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshStatus()
            }
        }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        monitorTimer = t
    }

    private func applyListeningMode(_ mode: AirPodsListeningMode) {
        guard let device = findConnectedAirPods() else { return }
        let selSet = NSSelectorFromString("setListeningMode:")
        guard device.responds(to: selSet) else {
            statusNote = tr("Thiết bị chưa hỗ trợ đổi chống ồn qua phần mềm.", "Device does not expose listening mode control.")
            return
        }
        typealias SetModeFn = @convention(c) (AnyObject, Selector, UInt8) -> Void
        let fn = unsafeBitCast(device.method(for: selSet), to: SetModeFn.self)
        fn(device, selSet, mode.rawValue)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let dev = self.findConnectedAirPods() else { return }
                if let nowRaw = self.readListeningMode(dev), let nowMode = AirPodsListeningMode(rawValue: nowRaw) {
                    self.currentMode = nowMode
                    if nowMode == mode {
                        if self.statusNote == nil {
                            self.statusNote = tr("Đang ở chế độ \(mode.title).", "Active mode: \(mode.title).")
                        }
                    } else {
                        self.statusNote = tr(
                            "macOS giới hạn ghi trực tiếp lên \(dev.name ?? "AirPods"); hãy kiểm tra Control Center.",
                            "macOS blocked direct write; check Control Center."
                        )
                    }
                }
            }
        }
    }

    private func findConnectedAirPods() -> IOBluetoothDevice? {
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        return paired.first { dev in
            guard dev.isConnected() else { return false }
            let name = (dev.name ?? "").lowercased()
            let supportsANC = readBoolSelector(dev, name: "isANCSupported") ?? false
            return supportsANC || name.contains("airpods")
        }
    }

    private func readListeningMode(_ dev: IOBluetoothDevice) -> UInt8? {
        let sel = NSSelectorFromString("listeningMode")
        guard dev.responds(to: sel) else { return nil }
        typealias Fn = @convention(c) (AnyObject, Selector) -> UInt8
        return unsafeBitCast(dev.method(for: sel), to: Fn.self)(dev, sel)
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

    // MARK: - Single-Ear Audio Mute (keeps ANC/Transparency active on both buds)

    public func setAudioChannelMode(_ mode: AirPodsAudioChannelMode) {
        audioChannelMode = mode
    }

    private func applySingleEarMute(_ mode: AirPodsAudioChannelMode) {
        let outID = currentDefaultOutputDeviceID()
        guard outID != 0 else { return }

        let masterVol = readChannelVolume(deviceID: outID, channel: 0)
            ?? max(readChannelVolume(deviceID: outID, channel: 1) ?? 0.5, readChannelVolume(deviceID: outID, channel: 2) ?? 0.5)
        let restoredVol = max(0.25, masterVol)

        switch mode {
        case .both:
            writeChannelVolume(deviceID: outID, channel: 1, volume: restoredVol)
            writeChannelVolume(deviceID: outID, channel: 2, volume: restoredVol)
            statusNote = tr("Đang phát âm thanh cả 2 tai (giữ nguyên chế độ chống ồn).", "Audio restored to both earbuds.")
        case .muteLeft:
            writeChannelVolume(deviceID: outID, channel: 1, volume: 0.0)
            writeChannelVolume(deviceID: outID, channel: 2, volume: restoredVol)
            statusNote = tr("Đã ngắt âm tai Trái (vẫn giữ chống ồn/xuyên âm cả 2 bên).", "Left ear muted (ANC/mode kept active).")
        case .muteRight:
            writeChannelVolume(deviceID: outID, channel: 1, volume: restoredVol)
            writeChannelVolume(deviceID: outID, channel: 2, volume: 0.0)
            statusNote = tr("Đã ngắt âm tai Phải (vẫn giữ chống ồn/xuyên âm cả 2 bên).", "Right ear muted (ANC/mode kept active).")
        }
    }

    private func currentDefaultOutputDeviceID() -> AudioDeviceID {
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
        var v = max(0, min(1, volume))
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
