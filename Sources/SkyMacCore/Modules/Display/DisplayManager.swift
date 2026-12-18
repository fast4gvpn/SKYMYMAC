import Foundation
import CoreGraphics
import AppKit
import Combine

public struct DisplayInfo: Identifiable, Equatable, Sendable {
    public let id: CGDirectDisplayID
    public var name: String
    public let isBuiltIn: Bool
    public var brightness: Double // 0.0 ... 1.0
    public var isConnected: Bool // true = active in WindowServer, false = turned off
    public var isDimmed: Bool
    public var resolution: String
    public var rotation: Int // 0, 90, 180, 270

    public init(
        id: CGDirectDisplayID,
        name: String,
        isBuiltIn: Bool,
        brightness: Double,
        isConnected: Bool = true,
        isDimmed: Bool = false,
        resolution: String,
        rotation: Int = 0
    ) {
        self.id = id
        self.name = name
        self.isBuiltIn = isBuiltIn
        self.brightness = brightness
        self.isConnected = isConnected
        self.isDimmed = isDimmed
        self.resolution = resolution
        self.rotation = rotation
    }
}

private typealias DSGetBrightnessFunc = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
private typealias DSSetBrightnessFunc = @convention(c) (CGDirectDisplayID, Float) -> Int32

@MainActor
public final class DisplayManager: ObservableObject, SkyModule {
    public static let shared = DisplayManager()
    public let moduleID = "display"

    private struct GammaSnapshot {
        let red: [CGGammaValue]
        let green: [CGGammaValue]
        let blue: [CGGammaValue]
        let count: UInt32
    }

    @Published public var monitors: [DisplayInfo] = []
    @Published public var selectedMainTab: Int = 0
    @Published public var selectedSystemSection: Int = 0
    @Published public var selectedProductivitySection: Int = 0
    @Published public var statusAlert: String?
    @Published public var isCursorBasedBrightness: Bool {
        didSet {
            UserDefaults.standard.set(isCursorBasedBrightness, forKey: "skymymac_cursor_brightness")
            KeyInterceptor.shared.isCursorBrightnessEnabled = isCursorBasedBrightness
        }
    }

    private var dsGetBrightness: DSGetBrightnessFunc?
    private var dsSetBrightness: DSSetBrightnessFunc?
    private var gammaSnapshots: [CGDirectDisplayID: GammaSnapshot] = [:]
    private var brightnessCache: [CGDirectDisplayID: Double] = [:]
    private var cachedNames: [CGDirectDisplayID: String] = [:]
    private var cachedResolutions: [CGDirectDisplayID: String] = [:]
    private var dimmedDisplays: Set<CGDirectDisplayID> = []
    private var syncTimer: Timer?

    private init() {
        if let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW) {
            if let symGet = dlsym(handle, "DisplayServicesGetBrightness") {
                dsGetBrightness = unsafeBitCast(symGet, to: DSGetBrightnessFunc.self)
            }
            if let symSet = dlsym(handle, "DisplayServicesSetBrightness") {
                dsSetBrightness = unsafeBitCast(symSet, to: DSSetBrightnessFunc.self)
            }
        }
        if UserDefaults.standard.object(forKey: "skymymac_cursor_brightness") != nil {
            self.isCursorBasedBrightness = UserDefaults.standard.bool(forKey: "skymymac_cursor_brightness")
        } else {
            self.isCursorBasedBrightness = true
        }
        refreshDisplays()
    }

    private static let softDimActiveKey = "skymymac_soft_dim_active"

    public func start() {
        KeyInterceptor.shared.isCursorBrightnessEnabled = isCursorBasedBrightness
        // Crash recovery: if previous session crashed while soft-dim gamma was active, restore OS ColorSync gamma
        if UserDefaults.standard.bool(forKey: Self.softDimActiveKey) {
            CGDisplayRestoreColorSyncSettings()
            UserDefaults.standard.set(false, forKey: Self.softDimActiveKey)
        }
        refreshDisplays()
    }

    public func stop() {
        syncTimer?.invalidate()
        syncTimer = nil
        restoreHardwareGammaIfNeeded()
        UserDefaults.standard.set(false, forKey: Self.softDimActiveKey)
    }

    public func setPopoverVisible(_ visible: Bool) {
        if visible {
            refreshDisplays()
            guard syncTimer == nil else { return }
            // Keep built-in brightness synced in real time with macOS Control Center / keyboard F1-F2 while popover is open
            let timer = Timer(timeInterval: 0.8, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.syncBuiltInBrightnessFromOS()
                }
            }
            timer.tolerance = 0.2
            RunLoop.main.add(timer, forMode: .common)
            syncTimer = timer
        } else {
            syncTimer?.invalidate()
            syncTimer = nil
        }
    }

    public func syncBuiltInBrightnessFromOS() {
        for idx in monitors.indices where monitors[idx].isBuiltIn && monitors[idx].isConnected {
            let live = readBrightness(for: monitors[idx].id, isBuiltIn: true)
            if abs(monitors[idx].brightness - live) > 0.01 {
                monitors[idx].brightness = live
                brightnessCache[monitors[idx].id] = live
            }
        }
    }

    public func refreshDisplays() {
        var displayIDs = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        _ = SkySLSGetDisplayList(16, &displayIDs, &count)

        var list: [DisplayInfo] = []
        var activeIDs: [CGDirectDisplayID] = []

        for i in 0..<Int(count) {
            let id = displayIDs[i]
            let builtIn = CGDisplayIsBuiltin(id) != 0
            let isActive = CGDisplayIsActive(id) != 0
            let bounds = CGDisplayBounds(id)
            let hasValidSize = bounds.width > 10 && bounds.height > 10
            let isKnown = cachedNames[id] != nil || monitors.contains(where: { $0.id == id })

            if !builtIn && !hasValidSize && !isKnown {
                continue
            }

            let screen = NSScreen.screens.first {
                ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == id
            }
            let name = screen?.localizedName
                ?? cachedNames[id]
                ?? (builtIn ? "Built-in Retina Display" : tr("Màn hình ngoài", "External Display"))

            let mode = isActive ? CGDisplayCopyDisplayMode(id) : nil
            let resText = mode.map { "\($0.width)×\($0.height)" }
                ?? cachedResolutions[id]
                ?? tr("Đã tắt màn hình", "Display Off")

            if hasValidSize {
                cachedNames[id] = name
                if let mode { cachedResolutions[id] = "\(mode.width)×\(mode.height)" }
            }

            if brightnessCache[id] == nil {
                if let saved = UserDefaults.standard.object(forKey: "skymymac_brightness_\(id)") as? Double {
                    brightnessCache[id] = saved
                }
            }

            let brightness = isActive
                ? readBrightness(for: id, isBuiltIn: builtIn)
                : (brightnessCache[id] ?? 0.8)

            if isActive {
                activeIDs.append(id)
            }

            let rot = isActive ? Int(CGDisplayRotation(id).rounded()) : 0
            list.append(DisplayInfo(
                id: id,
                name: name,
                isBuiltIn: builtIn,
                brightness: brightness,
                isConnected: isActive,
                isDimmed: dimmedDisplays.contains(id),
                resolution: resText,
                rotation: rot
            ))
        }

        list.sort { a, b in
            if a.isBuiltIn != b.isBuiltIn { return a.isBuiltIn }
            return a.id < b.id
        }

        monitors = list
        DisplayModeManager.shared.refresh(displays: activeIDs)
    }

    public func canDisconnect(_ monitor: DisplayInfo) -> Bool {
        let virtualID = VirtualDisplayManager.shared.virtualDisplayID
        if monitor.id == virtualID { return true }
        let activePhysical = monitors.filter { $0.isConnected && $0.id != virtualID }
        return activePhysical.count > 1
    }

    public func toggleDisplayPower(for monitor: DisplayInfo) {
        guard let idx = monitors.firstIndex(where: { $0.id == monitor.id }) else { return }
        let currentlyActive = monitors[idx].isConnected

        if currentlyActive && !canDisconnect(monitor) {
            statusAlert = tr("macOS cần ít nhất 1 màn hình đang bật để hoạt động.", "macOS requires at least 1 active display.")
            return
        }

        let targetID = monitor.id
        let shouldEnable = !currentlyActive
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let cfg = config else {
            statusAlert = tr("Không thể khởi tạo cấu hình màn hình.", "Failed to begin display configuration.")
            return
        }

        let confResult = SkySLSConfigureDisplayEnabled(cfg, targetID, shouldEnable)
        guard confResult == .success else {
            _ = CGCancelDisplayConfiguration(cfg)
            statusAlert = tr("Lỗi chuyển trạng thái màn hình (\(confResult.rawValue)).", "Failed to toggle display (\(confResult.rawValue)).")
            return
        }

        let commitResult = CGCompleteDisplayConfiguration(cfg, .permanently)
        guard commitResult == .success else {
            CGRestorePermanentDisplayConfiguration()
            statusAlert = tr("Không thể áp dụng cấu hình màn hình (\(commitResult.rawValue)).", "Failed to commit display configuration (\(commitResult.rawValue)).")
            refreshDisplays()
            return
        }

        statusAlert = nil
        monitors[idx].isConnected = shouldEnable
        if shouldEnable {
            let saved = brightnessCache[targetID] ?? 0.8
            setBrightness(saved, for: targetID)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.refreshDisplays()
        }
    }

    public func restorePrimaryDisplay() {
        for monitor in monitors where !monitor.isConnected {
            toggleDisplayPower(for: monitor)
        }
        dimmedDisplays.removeAll()
        gammaSnapshots.removeAll()
        CGDisplayRestoreColorSyncSettings()
        UserDefaults.standard.set(false, forKey: Self.softDimActiveKey)
        for idx in monitors.indices {
            monitors[idx].isDimmed = false
        }
        VirtualDisplayManager.shared.restoreRealDisplayIfNeeded()
        if let builtIn = monitors.first(where: { $0.isBuiltIn }), builtIn.brightness < 0.25 {
            setBrightness(0.75, for: builtIn.id)
        }
    }

    public func setRotation(_ degrees: Int, for displayID: CGDirectDisplayID) {
        let valid = [0, 90, 180, 270].contains(degrees) ? degrees : 0
        let err = SkySLSSetDisplayRotation(displayID, Int32(valid))
        if err == .success {
            statusAlert = nil
            if let idx = monitors.firstIndex(where: { $0.id == displayID }) {
                monitors[idx].rotation = valid
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.refreshDisplays()
            }
        } else {
            statusAlert = tr("Màn hình này không hỗ trợ xoay \(valid)° qua API (mã \(err.rawValue)).", "This display does not support \(valid)° rotation (err \(err.rawValue)).")
        }
    }

    public func setBrightness(_ value: Double, for displayID: CGDirectDisplayID) {
        let isBuiltIn = CGDisplayIsBuiltin(displayID) != 0
        let minAllowed = isBuiltIn ? 0.0 : 0.15
        let clamped = max(minAllowed, min(1.0, value))
        brightnessCache[displayID] = clamped
        UserDefaults.standard.set(clamped, forKey: "skymymac_brightness_\(displayID)")
        dimmedDisplays.remove(displayID)

        if let idx = monitors.firstIndex(where: { $0.id == displayID }) {
            monitors[idx].brightness = clamped
            monitors[idx].isDimmed = false
            guard monitors[idx].isConnected else { return }
        }

        if isBuiltIn, let setter = dsSetBrightness {
            _ = setter(displayID, Float(clamped))
        } else {
            applyColorSyncGamma(scale: Float(clamped), for: displayID)
        }
    }

    public func toggleSoftDim(for displayID: CGDirectDisplayID) {
        if dimmedDisplays.contains(displayID) {
            dimmedDisplays.remove(displayID)
            if dimmedDisplays.isEmpty {
                UserDefaults.standard.set(false, forKey: Self.softDimActiveKey)
            }
            let target = brightnessCache[displayID] ?? 0.8
            setBrightness(target, for: displayID)
        } else {
            dimmedDisplays.insert(displayID)
            UserDefaults.standard.set(true, forKey: Self.softDimActiveKey)
            if let idx = monitors.firstIndex(where: { $0.id == displayID }) {
                monitors[idx].isDimmed = true
            }
            applyColorSyncGamma(scale: 0.15, for: displayID)
        }
    }

    public func adjustCursorDisplayBrightness(increase: Bool) -> Bool {
        let mouseLocation = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first { $0.frame.contains(mouseLocation) } ?? NSScreen.main
        guard let screen = targetScreen,
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else {
            return false
        }
        // Let macOS handle built-in display natively and sync slider afterward
        if CGDisplayIsBuiltin(id) != 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                self?.syncBuiltInBrightnessFromOS()
            }
            return false
        }
        let current = monitors.first(where: { $0.id == id })?.brightness ?? 0.8
        let step = increase ? 0.0625 : -0.0625
        setBrightness(current + step, for: id)
        return true
    }

    public func restoreHardwareGammaIfNeeded() {
        guard !gammaSnapshots.isEmpty else { return }
        for (id, snap) in gammaSnapshots {
            _ = snap.red.withUnsafeBufferPointer { r in
                snap.green.withUnsafeBufferPointer { g in
                    snap.blue.withUnsafeBufferPointer { b in
                        CGSetDisplayTransferByTable(id, snap.count, r.baseAddress, g.baseAddress, b.baseAddress)
                    }
                }
            }
        }
        gammaSnapshots.removeAll()
    }

    private func readBrightness(for id: CGDirectDisplayID, isBuiltIn: Bool) -> Double {
        if isBuiltIn, let getter = dsGetBrightness {
            var val: Float = 0.8
            if getter(id, &val) == 0 {
                return Double(max(0.0, min(1.0, val)))
            }
        }
        return brightnessCache[id] ?? 1.0
    }

    private func applyColorSyncGamma(scale: Float, for id: CGDirectDisplayID) {
        if gammaSnapshots[id] == nil {
            let capacity: UInt32 = 256
            var r = [CGGammaValue](repeating: 0, count: Int(capacity))
            var g = [CGGammaValue](repeating: 0, count: Int(capacity))
            var b = [CGGammaValue](repeating: 0, count: Int(capacity))
            var sampleCount: UInt32 = 0
            if CGGetDisplayTransferByTable(id, capacity, &r, &g, &b, &sampleCount) == .success, sampleCount > 0 {
                gammaSnapshots[id] = GammaSnapshot(
                    red: Array(r.prefix(Int(sampleCount))),
                    green: Array(g.prefix(Int(sampleCount))),
                    blue: Array(b.prefix(Int(sampleCount))),
                    count: sampleCount
                )
            }
        }
        guard let snap = gammaSnapshots[id] else { return }
        let rScaled = snap.red.map { $0 * scale }
        let gScaled = snap.green.map { $0 * scale }
        let bScaled = snap.blue.map { $0 * scale }
        _ = rScaled.withUnsafeBufferPointer { r in
            gScaled.withUnsafeBufferPointer { g in
                bScaled.withUnsafeBufferPointer { b in
                    CGSetDisplayTransferByTable(id, snap.count, r.baseAddress, g.baseAddress, b.baseAddress)
                }
            }
        }
    }
}
