import Foundation
import IOKit
import IOKit.ps
import AppKit
import Combine

@MainActor
public final class NativePowerUIClient {
    public static let shared = NativePowerUIClient()

    private var clientInstance: NSObject?
    public private(set) var isSupported: Bool = false

    private init() {
        guard let bundle = Bundle(path: "/System/Library/PrivateFrameworks/PowerUI.framework"), bundle.load() else { return }
        guard let cls = NSClassFromString("PowerUISmartChargeClient") as? NSObject.Type else { return }
        let selInit = NSSelectorFromString("initWithClientName:")
        let selAlloc = NSSelectorFromString("alloc")
        guard cls.instancesRespond(to: selInit), cls.responds(to: selAlloc) else { return }

        typealias AllocFn = @convention(c) (AnyClass, Selector) -> UnsafeMutableRawPointer?
        let allocFn = unsafeBitCast(cls.method(for: selAlloc), to: AllocFn.self)
        guard let rawAlloc = allocFn(cls, selAlloc) else { return }

        typealias InitFn = @convention(c) (UnsafeMutableRawPointer, Selector, NSString) -> Unmanaged<AnyObject>?
        let initFn = unsafeBitCast(cls.instanceMethod(for: selInit), to: InitFn.self)
        let client = initFn(rawAlloc, selInit, "SkyMyMac" as NSString)?.takeRetainedValue() as? NSObject
        self.clientInstance = client

        let selSupported = NSSelectorFromString("isMCLSupported")
        if let client, client.responds(to: selSupported) {
            typealias BoolFn = @convention(c) (AnyObject, Selector) -> Bool
            self.isSupported = unsafeBitCast(client.method(for: selSupported), to: BoolFn.self)(client, selSupported)
        }
    }

    public func setLimit(_ limit: Int) -> Bool {
        guard isSupported, let client = clientInstance, limit >= 80 else { return false }
        let selSet = NSSelectorFromString("setMCLLimit:error:")
        guard client.responds(to: selSet) else { return false }
        typealias SetFn = @convention(c) (AnyObject, Selector, UInt8, UnsafeMutableRawPointer?) -> Bool
        let target = UInt8(min(max(limit, 80), 100))
        return unsafeBitCast(client.method(for: selSet), to: SetFn.self)(client, selSet, target, nil)
    }

    public func disable() -> Bool {
        guard isSupported, let client = clientInstance else { return false }
        let selDisable = NSSelectorFromString("disableMCL:")
        guard client.responds(to: selDisable) else { return false }
        typealias DisableFn = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer?) -> Bool
        return unsafeBitCast(client.method(for: selDisable), to: DisableFn.self)(client, selDisable, nil)
    }
}

public enum ChargeAction: Equatable, Sendable {
    case allowCharging
    case blockCharging(limit: Int)
    case startDischarge(limit: Int)
    case stopDischargeAndBlock(limit: Int)
    case noAction
}

public enum ChargeDecision {
    public static func evaluate(
        level: Int,
        limit: Int,
        isLimitEnabled: Bool,
        isTopUp: Bool,
        allowDischarge: Bool = false,
        isDischarging: Bool = false,
        isPluggedIn: Bool,
        isCharging: Bool = false,
        currentlyBlocked: Bool,
        hysteresis: Int = 3,
        dischargeMargin: Int = 0,
        force: Bool = false
    ) -> ChargeAction {
        guard isLimitEnabled && !isTopUp else {
            return (force || currentlyBlocked || isDischarging) ? .allowCharging : .noAction
        }

        // CRITICAL: While actively discharging (CHIE=08 / CH0I=01), macOS reports isPluggedIn == false
        // because the adapter input is intentionally gated off. Hold .noAction until level <= limit
        // or the user disables discharge/limit; otherwise toggling CHIE <-> charge-on creates a loop.
        if isDischarging {
            if allowDischarge && level > limit {
                return .noAction
            }
            return level >= limit ? .stopDischargeAndBlock(limit: limit) : .allowCharging
        }

        guard isPluggedIn else {
            return .noAction
        }

        // AlDente Auto-Discharge to Limit: when level exceeds limit + margin and auto-discharge is armed
        if allowDischarge && level > limit + max(0, dischargeMargin) {
            return .startDischarge(limit: limit)
        }

        if level >= limit {
            if force || !currentlyBlocked || isCharging {
                return .blockCharging(limit: limit)
            }
            return .noAction
        }
        if level <= max(20, limit - hysteresis), currentlyBlocked {
            return .allowCharging
        }
        return .noAction
    }
}

@MainActor
public final class BatteryManager: ObservableObject, SkyModule {
    public static let shared = BatteryManager()
    public let moduleID = "battery"

    private enum Keys {
        static let limitEnabled = "skymac_charge_limit_enabled"
        static let chargeLimit = "skymac_charge_limit_percent"
        static let allowDischarge = "skymymac_auto_discharge_armed"
        static let autoPowerProfile = "skymymac_auto_power_profile"
    }

    @Published public private(set) var hasBattery: Bool = true
    @Published public private(set) var currentLevel: Int = 100
    @Published public private(set) var healthPercent: Int = 100
    @Published public private(set) var cycleCount: Int = 0
    @Published public private(set) var temperatureC: Double = 0
    @Published public private(set) var adapterInputWatts: Double = 0
    @Published public private(set) var adapterRatedWatts: Int = 0
    @Published public private(set) var systemPowerWatts: Double = 0
    @Published public private(set) var batteryPowerWatts: Double = 0
    @Published public private(set) var isPluggedIn: Bool = false
    @Published public private(set) var isCharging: Bool = false
    @Published public private(set) var isChargeBlocked: Bool = false
    @Published public private(set) var isDischargingToLimit: Bool = false
    @Published public private(set) var isTopUpActive: Bool = false
    @Published public private(set) var isHelperInstalled: Bool = false
    @Published public private(set) var helperVersion: Int = 0
    @Published public var lastError: String?

    public var needsHelperUpdate: Bool {
        isHelperInstalled && helperVersion < PrivilegedHelper.requiredVersion
    }

    @Published public var isChargeLimitEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isChargeLimitEnabled, forKey: Keys.limitEnabled)
            if !isChargeLimitEnabled {
                isTopUpActive = false
            }
            syncWatchTimer()
            enforceChargePolicy(force: true)
        }
    }

    @Published public var allowDischargeToLimit: Bool {
        didSet {
            UserDefaults.standard.set(allowDischargeToLimit, forKey: Keys.allowDischarge)
            enforceChargePolicy(force: true)
        }
    }

    @Published public var chargeLimit: Int {
        didSet {
            let clamped = min(100, max(60, chargeLimit))
            if chargeLimit != clamped { chargeLimit = clamped; return }
            UserDefaults.standard.set(clamped, forKey: Keys.chargeLimit)
            scheduleDebouncedEnforce()
        }
    }

    @Published public var autoPowerProfileEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoPowerProfileEnabled, forKey: Keys.autoPowerProfile)
            if autoPowerProfileEnabled {
                lastAppliedPowerSource = nil
                applyAutoPowerProfileIfNeeded()
            }
        }
    }

    private var pollTimer: Timer?
    private var debounceWork: DispatchWorkItem?
    private var powerSourceRunLoop: CFRunLoopSource?
    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private let smcQueue = DispatchQueue(label: "com.skymymac.battery.smc", qos: .userInitiated)
    private var isPopoverVisible = false
    private var isApplyingCommand = false
    private var lastCommandAppliedAt: Date = .distantPast
    private var lastAppliedPowerSource: Bool?
    private var savedACBrightness: Double?
    private var savedACMode: DisplayModeOption?

    private init() {
        self.isChargeLimitEnabled = UserDefaults.standard.bool(forKey: Keys.limitEnabled)
        self.allowDischargeToLimit = UserDefaults.standard.object(forKey: Keys.allowDischarge) as? Bool ?? false
        self.autoPowerProfileEnabled = UserDefaults.standard.bool(forKey: Keys.autoPowerProfile)
        let savedLimit = UserDefaults.standard.integer(forKey: Keys.chargeLimit)
        self.chargeLimit = (60...100).contains(savedLimit) ? savedLimit : 80
        self.helperVersion = PrivilegedHelper.installedVersion()
        refreshTelemetry()
    }

    public func start() {
        refreshTelemetry()
        registerPowerNotification()
        registerSleepWakeNotifications()
        syncWatchTimer()
        if isChargeLimitEnabled {
            enforceChargePolicy(force: true)
        }
    }

    public func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        if let src = powerSourceRunLoop {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .defaultMode)
            powerSourceRunLoop = nil
        }
        let nc = NSWorkspace.shared.notificationCenter
        if let s = sleepObserver { nc.removeObserver(s); sleepObserver = nil }
        if let w = wakeObserver { nc.removeObserver(w); wakeObserver = nil }
        if NativePowerUIClient.shared.isSupported {
            _ = NativePowerUIClient.shared.disable()
        }
        if PrivilegedHelper.isInstalled {
            if isDischargingToLimit {
                _ = PrivilegedHelper.runPowerCommand(["discharge-off"])
            }
            if isChargeBlocked {
                _ = PrivilegedHelper.runPowerCommand(["charge-on", "100"])
            }
        }
    }

    public func setPopoverVisible(_ visible: Bool) {
        isPopoverVisible = visible
        if visible {
            refreshTelemetry()
        }
        syncWatchTimer()
    }

    private func syncWatchTimer() {
        pollTimer?.invalidate()
        pollTimer = nil
        let needsFast = isPopoverVisible || isDischargingToLimit
        let needsBackground = isChargeLimitEnabled && !isTopUpActive
        guard needsFast || needsBackground else { return }

        let interval: TimeInterval = needsFast ? 3.0 : 12.0
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshTelemetry()
            }
        }
        t.tolerance = needsFast ? 0.5 : 2.0
        RunLoop.main.add(t, forMode: .common)
        pollTimer = t
    }

    public func toggleTopUp() {
        isTopUpActive.toggle()
        syncWatchTimer()
        enforceChargePolicy(force: true)
    }

    public func installHelper() {
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = PrivilegedHelper.install()
            Task { @MainActor [weak self] in
                if ok {
                    self?.isHelperInstalled = true
                    self?.helperVersion = PrivilegedHelper.installedVersion()
                    self?.lastError = nil
                    PermissionsManager.shared.refreshStatus()
                    self?.enforceChargePolicy(force: true)
                } else {
                    self?.lastError = tr("Không thể cài đặt SMC Helper (đã huỷ hoặc thiếu quyền admin).", "Failed to install SMC Helper (cancelled or missing admin rights).")
                }
            }
        }
    }

    public func refreshTelemetry() {
        isHelperInstalled = PrivilegedHelper.isInstalled

        let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] ?? []
        var foundBattery = false

        for ps in sources {
            guard let desc = IOPSGetPowerSourceDescription(snapshot, ps)?.takeUnretainedValue() as? [String: Any],
                  (desc[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            foundBattery = true
            let cur = desc[kIOPSCurrentCapacityKey] as? Int ?? 100
            let maxCap = max(1, desc[kIOPSMaxCapacityKey] as? Int ?? 100)
            currentLevel = min(100, max(0, Int((Double(cur) / Double(maxCap) * 100.0).rounded())))
            isPluggedIn = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            isCharging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
        }

        hasBattery = foundBattery
        if foundBattery {
            isChargeBlocked = SMCClient.shared.isChargingBypassedInSMC()
            isDischargingToLimit = SMCClient.shared.isAdapterDisabledInSMC()
            readSmartBatteryProperties()
            applyAutoPowerProfileIfNeeded()
            enforceChargePolicy(force: false)
        }
    }

    private func applyAutoPowerProfileIfNeeded() {
        guard autoPowerProfileEnabled, !isDischargingToLimit else { return }
        if lastAppliedPowerSource == isPluggedIn { return }
        let prev = lastAppliedPowerSource
        lastAppliedPowerSource = isPluggedIn
        // Only trigger automatic switch on genuine AC <-> Battery transitions (or initial battery state)
        guard prev != nil || !isPluggedIn else { return }

        guard let builtIn = DisplayManager.shared.monitors.first(where: \.isBuiltIn), builtIn.isConnected else { return }
        if isPluggedIn {
            if let acBright = savedACBrightness {
                DisplayManager.shared.setBrightness(acBright, for: builtIn.id)
                savedACBrightness = nil
            }
            if let acMode = savedACMode {
                DisplayModeManager.shared.select(acMode, for: builtIn.id)
                savedACMode = nil
            }
        } else {
            savedACBrightness = builtIn.brightness
            if builtIn.brightness > 0.55 {
                DisplayManager.shared.setBrightness(0.55, for: builtIn.id)
            }
            if let catalog = DisplayModeManager.shared.catalogs[builtIn.id] {
                let currentMode = catalog.current
                if currentMode.milliHertz > 65_000,
                   let lowHz = catalog.rates(for: currentMode.resolution).first(where: { $0.milliHertz > 0 && $0.milliHertz <= 61_000 }) {
                    savedACMode = currentMode
                    DisplayModeManager.shared.select(lowHz, for: builtIn.id)
                }
            }
        }
    }

    private func readSmartBatteryProperties() {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard svc != 0 else { return }
        defer { IOObjectRelease(svc) }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(svc, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = props?.takeRetainedValue() as? [String: Any] else { return }

        if let cycles = dict["CycleCount"] as? Int { cycleCount = cycles }
        if let rawTemp = dict["Temperature"] as? Int { temperatureC = Double(rawTemp) / 100.0 }
        if let appleRawMax = dict["AppleRawMaxCapacity"] as? Double,
           let design = dict["DesignCapacity"] as? Double, design > 0 {
            healthPercent = min(100, max(1, Int((appleRawMax / design * 100.0).rounded())))
        }

        if let adapter = dict["AdapterDetails"] as? [String: Any],
           let watts = adapter["Watts"] as? Int {
            adapterRatedWatts = watts
        } else if !isPluggedIn && !isDischargingToLimit {
            adapterRatedWatts = 0
        }

        // Instant battery power (positive = charging in, negative = discharging out)
        let voltageMV = (dict["Voltage"] as? Int) ?? 0
        let rawAmps = (dict["InstantAmperage"] as? Int) ?? (dict["Amperage"] as? Int) ?? 0
        var batWatts = (Double(rawAmps) * Double(voltageMV)) / 1_000_000.0
        if isPluggedIn && !isDischargingToLimit && (!isCharging || isChargeBlocked) && abs(batWatts) < 0.6 {
            // True AC Bypass (0 mA battery current): never synthesize PPBR ADC idle noise!
            batWatts = 0.0
        } else if abs(batWatts) < 0.05, let ppbr = SMCClient.shared.readFloat(key: "PPBR"), ppbr >= 0, ppbr < 120 {
            if isDischargingToLimit || !isPluggedIn {
                batWatts = -ppbr
            } else if isCharging && !isChargeBlocked {
                batWatts = ppbr
            }
        }
        batteryPowerWatts = (abs(batWatts) < 160.0) ? batWatts : 0

        if let pstr = SMCClient.shared.readFloat(key: "PSTR"), pstr >= 0, pstr < 250 {
            systemPowerWatts = pstr
        } else if !isPluggedIn {
            systemPowerWatts = max(0, -batteryPowerWatts)
        }

        if isPluggedIn && !isDischargingToLimit {
            if let pdtr = SMCClient.shared.readFloat(key: "PDTR"), pdtr >= 0, pdtr < 250 {
                adapterInputWatts = pdtr
            } else {
                adapterInputWatts = max(0, systemPowerWatts + max(0, batteryPowerWatts))
            }
        } else {
            adapterInputWatts = 0
        }
    }

    private func scheduleDebouncedEnforce() {
        debounceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                self?.enforceChargePolicy(force: true)
            }
        }
        debounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    public func enforceChargePolicy(force: Bool) {
        guard hasBattery else { return }
        if isApplyingCommand && !force { return }
        if !force && Date().timeIntervalSince(lastCommandAppliedAt) < 2.5 { return }

        if isChargeLimitEnabled && !isTopUpActive && chargeLimit >= 80 && NativePowerUIClient.shared.isSupported {
            _ = NativePowerUIClient.shared.setLimit(chargeLimit)
        } else if (!isChargeLimitEnabled || isTopUpActive) && NativePowerUIClient.shared.isSupported {
            _ = NativePowerUIClient.shared.disable()
        }

        guard PrivilegedHelper.isInstalled else {
            if isChargeLimitEnabled && force {
                lastError = tr("Cần cài đặt SMC Helper để khóa sạc.", "Install SMC Helper to enable charge limiter.")
            }
            return
        }

        let action = ChargeDecision.evaluate(
            level: currentLevel,
            limit: chargeLimit,
            isLimitEnabled: isChargeLimitEnabled,
            isTopUp: isTopUpActive,
            allowDischarge: allowDischargeToLimit,
            isDischarging: isDischargingToLimit,
            isPluggedIn: isPluggedIn,
            isCharging: isCharging,
            currentlyBlocked: isChargeBlocked,
            dischargeMargin: 1,
            force: force
        )

        switch action {
        case .noAction:
            return
        case .allowCharging:
            let limitArg = (isChargeLimitEnabled && !isTopUpActive) ? chargeLimit : 100
            isApplyingCommand = true
            smcQueue.async {
                _ = PrivilegedHelper.runPowerCommand(["discharge-off"])
                let res = PrivilegedHelper.runPowerCommand(["charge-on", "\(limitArg)"])
                Task { @MainActor [weak self] in
                    self?.isApplyingCommand = false
                    self?.lastCommandAppliedAt = Date()
                    if res.exitCode == 0 {
                        self?.isChargeBlocked = false
                        self?.isDischargingToLimit = false
                        self?.lastError = nil
                    } else {
                        self?.lastError = res.output
                    }
                }
            }
        case .blockCharging(let limit):
            isApplyingCommand = true
            smcQueue.async {
                _ = PrivilegedHelper.runPowerCommand(["discharge-off"])
                let res = PrivilegedHelper.runPowerCommand(["charge-off", "\(limit)"])
                Task { @MainActor [weak self] in
                    self?.isApplyingCommand = false
                    self?.lastCommandAppliedAt = Date()
                    if res.exitCode == 0 {
                        self?.isChargeBlocked = true
                        self?.isDischargingToLimit = false
                        self?.lastError = nil
                    } else {
                        self?.lastError = res.output
                    }
                }
            }
        case .startDischarge(let limit):
            isApplyingCommand = true
            smcQueue.async {
                _ = PrivilegedHelper.runPowerCommand(["charge-off", "\(limit)"])
                let res = PrivilegedHelper.runPowerCommand(["discharge-on"])
                Task { @MainActor [weak self] in
                    self?.isApplyingCommand = false
                    self?.lastCommandAppliedAt = Date()
                    if res.exitCode == 0 {
                        self?.isDischargingToLimit = true
                        self?.isChargeBlocked = true
                        self?.lastError = nil
                        self?.syncWatchTimer()
                    } else {
                        let ver = PrivilegedHelper.installedVersion()
                        if ver < PrivilegedHelper.requiredVersion {
                            self?.lastError = tr(
                                "Helper bản cũ (v\(ver)). Hãy bấm Cài lại Helper để cập nhật v\(PrivilegedHelper.requiredVersion).",
                                "Outdated SMC Helper (v\(ver)). Re-install to update to v\(PrivilegedHelper.requiredVersion)."
                            )
                        } else {
                            self?.allowDischargeToLimit = false
                            self?.lastError = tr(
                                "Không thể xả pin trên firmware này (\(res.output)).",
                                "Discharge unsupported on this firmware (\(res.output))."
                            )
                        }
                    }
                }
            }
        case .stopDischargeAndBlock(let limit):
            isApplyingCommand = true
            smcQueue.async {
                _ = PrivilegedHelper.runPowerCommand(["discharge-off"])
                let res = PrivilegedHelper.runPowerCommand(["charge-off", "\(limit)"])
                Task { @MainActor [weak self] in
                    self?.isApplyingCommand = false
                    self?.lastCommandAppliedAt = Date()
                    self?.isDischargingToLimit = false
                    if res.exitCode == 0 {
                        self?.isChargeBlocked = true
                        self?.lastError = nil
                    }
                    self?.syncWatchTimer()
                }
            }
        }
    }

    private func registerSleepWakeNotifications() {
        let nc = NSWorkspace.shared.notificationCenter
        if sleepObserver == nil {
            sleepObserver = nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.hasBattery, PrivilegedHelper.isInstalled else { return }
                    // Disable adapter cut before sleep so USB-C peripherals aren't unpowered,
                    // and assert CHTE charge-off before entering sleep.
                    if self.isDischargingToLimit {
                        _ = PrivilegedHelper.runPowerCommand(["discharge-off"])
                        self.isDischargingToLimit = false
                    }
                    if self.isChargeLimitEnabled && !self.isTopUpActive && self.currentLevel >= self.chargeLimit {
                        _ = PrivilegedHelper.runPowerCommand(["charge-off", "\(self.chargeLimit)"])
                        self.isChargeBlocked = true
                    }
                }
            }
        }
        if wakeObserver == nil {
            wakeObserver = nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    // Re-check battery right after wake (0.8s & 3.5s) to auto-discharge if sleep charged to 100%
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                        self?.refreshTelemetry()
                        self?.enforceChargePolicy(force: true)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in
                        self?.refreshTelemetry()
                        self?.enforceChargePolicy(force: true)
                    }
                }
            }
        }
    }

    private func registerPowerNotification() {
        guard powerSourceRunLoop == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let mgr = Unmanaged<BatteryManager>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    mgr.refreshTelemetry()
                }
            }
        }, context)?.takeRetainedValue()
        if let src {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
            powerSourceRunLoop = src
        }
    }
}
