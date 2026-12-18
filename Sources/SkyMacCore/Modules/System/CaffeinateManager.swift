import Foundation
import IOKit.pwr_mgt
import AppKit
import Combine

public enum CaffeinateDuration: Int, CaseIterable, Identifiable, Sendable {
    case indefinite = 0
    case min15 = 900
    case min30 = 1800
    case hour1 = 3600
    case hour2 = 7200

    public var id: Int { rawValue }

    @MainActor
    public var title: String {
        switch self {
        case .indefinite: return tr("Vô hạn", "Infinite")
        case .min15: return "15m"
        case .min30: return "30m"
        case .hour1: return "1h"
        case .hour2: return "2h"
        }
    }
}

@MainActor
public final class CaffeinateManager: ObservableObject, SkyModule {
    public static let shared = CaffeinateManager()
    public let moduleID = "caffeinate"

    @Published public private(set) var isActive: Bool = false
    @Published public var selectedDuration: CaffeinateDuration = .indefinite
    @Published public private(set) var remainingSeconds: Int = 0
    @Published public private(set) var remainingFormatted: String = ""
    @Published public var smartAutoWakeEnabled: Bool {
        didSet {
            UserDefaults.standard.set(smartAutoWakeEnabled, forKey: "skymymac_smart_caffeinate")
            syncSmartMonitor()
        }
    }
    @Published public private(set) var isSmartHoldActive: Bool = false
    @Published public private(set) var smartReason: String = ""

    private var assertionID: IOPMAssertionID = 0
    private var smartAssertionID: IOPMAssertionID = 0
    private var countdownTimer: Timer?
    private var endDate: Date?
    private var smartTimer: Timer?
    private var idleCoolDownCount: Int = 0

    private init() {
        self.smartAutoWakeEnabled = UserDefaults.standard.bool(forKey: "skymymac_smart_caffeinate")
    }

    public func start() {
        syncSmartMonitor()
    }
    public func stop() {
        disable()
        smartTimer?.invalidate()
        smartTimer = nil
        releaseSmartAssertion()
    }

    public func didWake(sleepDuration: TimeInterval) {
        guard isActive, selectedDuration != .indefinite, let end = endDate else { return }
        let rem = Int(ceil(end.timeIntervalSinceNow))
        if rem <= 0 {
            disable()
        } else {
            remainingSeconds = rem
            updateRemainingFormatted()
        }
    }

    public func toggle() {
        if isActive {
            disable()
        } else {
            enable(duration: selectedDuration)
        }
    }

    public func enable(duration: CaffeinateDuration = .indefinite) {
        selectedDuration = duration
        if assertionID == 0 {
            let type = kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString
            let reason = "SkyMac Keep-Awake" as CFString
            let result = IOPMAssertionCreateWithName(
                type,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                reason,
                &assertionID
            )
            if result != kIOReturnSuccess {
                SkyLogger.log("CaffeinateManager: Failed to create assertion (\(result))")
            }
        }

        isActive = true
        remainingSeconds = duration.rawValue
        endDate = (duration == .indefinite) ? nil : Date().addingTimeInterval(TimeInterval(duration.rawValue))
        updateRemainingFormatted()

        countdownTimer?.invalidate()
        countdownTimer = nil
        if duration != .indefinite {
            let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.tick()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            countdownTimer = timer
        }
    }

    public func disable() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        endDate = nil
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
        isActive = false
        remainingSeconds = 0
        remainingFormatted = ""
    }

    public func setDuration(_ duration: CaffeinateDuration) {
        selectedDuration = duration
        if isActive {
            enable(duration: duration)
        }
    }

    private func tick() {
        guard isActive, selectedDuration != .indefinite, let end = endDate else { return }
        let rem = Int(ceil(end.timeIntervalSinceNow))
        if rem > 0 {
            if remainingSeconds != rem {
                remainingSeconds = rem
                updateRemainingFormatted()
            }
        } else {
            disable()
        }
    }

    private func updateRemainingFormatted() {
        if selectedDuration == .indefinite {
            remainingFormatted = "∞"
            return
        }
        let h = remainingSeconds / 3600
        let m = (remainingSeconds % 3600) / 60
        let s = remainingSeconds % 60
        remainingFormatted = h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%02d:%02d", m, s)
    }

    private func syncSmartMonitor() {
        smartTimer?.invalidate()
        smartTimer = nil
        guard smartAutoWakeEnabled else {
            releaseSmartAssertion()
            return
        }
        evaluateSmartLoad()
        let timer = Timer(timeInterval: 10.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluateSmartLoad()
            }
        }
        timer.tolerance = 2.0
        RunLoop.main.add(timer, forMode: .common)
        smartTimer = timer
    }

    private func evaluateSmartLoad() {
        guard smartAutoWakeEnabled else { return }
        SystemMonitorManager.shared.refreshNow()
        let cpu = SystemMonitorManager.shared.cpuUsagePercent
        let gpu = SystemMonitorManager.shared.gpuUsagePercent
        let dl = NetworkMonitorManager.shared.downloadBytesPerSec
        let ul = NetworkMonitorManager.shared.uploadBytesPerSec

        var detectedReason: String?
        if cpu >= 55.0 {
            detectedReason = tr("CPU đang tải cao (\(Int(cpu))%)", "High CPU workload (\(Int(cpu))%)")
        } else if gpu >= 35.0 {
            detectedReason = tr("GPU đang render (\(Int(gpu))%)", "Heavy GPU workload (\(Int(gpu))%)")
        } else if dl >= 2_000_000 || ul >= 2_000_000 {
            detectedReason = tr("Đang tải/đồng bộ dữ liệu tốc độ cao", "High-speed network transfer")
        }

        if let reason = detectedReason {
            idleCoolDownCount = 0
            smartReason = reason
            if smartAssertionID == 0 {
                let type = kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString
                let res = IOPMAssertionCreateWithName(
                    type,
                    IOPMAssertionLevel(kIOPMAssertionLevelOn),
                    "SkyMyMac Smart Keep-Awake" as CFString,
                    &smartAssertionID
                )
                if res == kIOReturnSuccess {
                    isSmartHoldActive = true
                }
            } else {
                isSmartHoldActive = true
            }
        } else if isSmartHoldActive {
            idleCoolDownCount += 1
            if idleCoolDownCount >= 3 {
                releaseSmartAssertion()
            }
        }
    }

    private func releaseSmartAssertion() {
        if smartAssertionID != 0 {
            IOPMAssertionRelease(smartAssertionID)
            smartAssertionID = 0
        }
        isSmartHoldActive = false
        smartReason = ""
        idleCoolDownCount = 0
    }
}
