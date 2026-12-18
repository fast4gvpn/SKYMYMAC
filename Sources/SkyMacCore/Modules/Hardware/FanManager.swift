import Foundation
import AppKit
import Combine

@MainActor
public final class FanManager: ObservableObject, SkyModule {
    public static let shared = FanManager()
    public let moduleID = "fan"

    public enum Mode: String, Equatable, Sendable {
        case system
        case medium
        case high
        case manual
    }

    private static let safetyTempOn = 90.0
    private static let safetyTempOff = 80.0

    @Published public private(set) var fanCount: Int = 0
    @Published public private(set) var minRPM: Double = 0
    @Published public private(set) var maxRPM: Double = 0
    @Published public private(set) var currentRPM: Double = 0
    @Published public private(set) var targetRPM: Double = 0
    @Published public private(set) var cpuTempC: Double?
    @Published public private(set) var mode: Mode = .system
    @Published public private(set) var safetyTripped: Bool = false
    @Published public var sliderPercent: Double = 50
    @Published public var errorMessage: String?

    public var isAvailable: Bool { fanCount > 0 && maxRPM > 0 }

    private var pollTimer: Timer?
    private var debounceWork: DispatchWorkItem?
    private var sleepObserver: NSObjectProtocol?
    private let fanQueue = DispatchQueue(label: "com.skymymac.fan.smc", qos: .userInitiated)
    private var isPopoverVisible = false

    private init() {
        refreshStatic()
        refreshTelemetry()
    }

    public func start() {
        refreshStatic()
        refreshTelemetry()
        let nc = NSWorkspace.shared.notificationCenter
        if sleepObserver == nil {
            sleepObserver = nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.setSystemMode()
                }
            }
        }
    }

    public func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        if let obs = sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            sleepObserver = nil
        }
        if isAvailable && mode != .system {
            _ = PrivilegedHelper.runPowerCommand(["fan-auto", "all"])
        }
    }

    public func setPopoverVisible(_ visible: Bool) {
        isPopoverVisible = visible
        syncPolling()
    }

    public func setSystemMode() {
        debounceWork?.cancel()
        mode = .system
        errorMessage = nil
        guard isAvailable, PrivilegedHelper.isInstalled else { return }
        fanQueue.async {
            _ = PrivilegedHelper.runPowerCommand(["fan-auto", "all"])
            Task { @MainActor [weak self] in
                self?.refreshTelemetry()
            }
        }
    }

    public func setMediumMode() {
        applyPercent(50, mode: .medium)
    }

    public func setHighMode() {
        applyPercent(80, mode: .high)
    }

    public func setManualPercent(_ pct: Double) {
        sliderPercent = min(100, max(Double(minPercent), pct))
        debounceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.applyPercent(self.sliderPercent, mode: .manual)
            }
        }
        debounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    public var minPercent: Int {
        guard maxRPM > 0 else { return 0 }
        return Int((minRPM / maxRPM * 100).rounded())
    }

    private func applyPercent(_ pct: Double, mode newMode: Mode) {
        guard isAvailable else { return }
        guard PrivilegedHelper.isInstalled else {
            errorMessage = tr("Cần cài đặt SMC Helper để chỉnh quạt.", "Install SMC Helper to control fans.")
            return
        }
        guard !safetyTripped else {
            errorMessage = tr("Nhiệt độ ≥ 90°C — quạt đang ở chế độ tự động an toàn.", "Temp ≥ 90°C — thermal safety lock active.")
            return
        }
        guard cpuTempC != nil else {
            errorMessage = tr("Không đọc được cảm biến nhiệt độ — giữ chế độ quạt hệ thống để bảo vệ phần cứng.", "Thermal sensor unavailable — keeping system fan control for safety.")
            return
        }

        let clampedRPM = Int(min(maxRPM, max(minRPM, (maxRPM * pct / 100.0).rounded())))
        self.mode = newMode
        self.targetRPM = Double(clampedRPM)
        self.sliderPercent = pct
        self.errorMessage = nil
        syncPolling()

        let count = fanCount
        fanQueue.async {
            var lastErr: String?
            for i in 0..<count {
                let res = PrivilegedHelper.runPowerCommand(["fan-set", "\(i)", "\(clampedRPM)"])
                if res.exitCode != 0 {
                    lastErr = res.output
                }
            }
            Task { @MainActor [weak self] in
                if let lastErr {
                    self?.errorMessage = lastErr
                }
                self?.refreshTelemetry()
            }
        }
    }

    public func refreshStatic() {
        let count = SMCClient.shared.readFanCount()
        fanCount = count
        guard count > 0 else {
            minRPM = 0
            maxRPM = 0
            return
        }
        minRPM = SMCClient.shared.readFloat(key: "F0Mn") ?? 1200
        maxRPM = SMCClient.shared.readFloat(key: "F0Mx") ?? 6000
    }

    public func refreshTelemetry() {
        cpuTempC = SMCClient.shared.readMaxTemperature() ?? SMCClient.shared.readAverageCPUTemperature()
        if let temp = cpuTempC {
            if temp >= Self.safetyTempOn && mode != .system {
                safetyTripped = true
                setSystemMode()
            } else if safetyTripped && temp < Self.safetyTempOff {
                safetyTripped = false
            }
        }
        guard isAvailable else { return }
        currentRPM = SMCClient.shared.readFloat(key: "F0Ac") ?? 0
        targetRPM = SMCClient.shared.readFloat(key: "F0Tg") ?? 0
        if mode == .system && maxRPM > 0 {
            sliderPercent = min(100, max(0, (currentRPM / maxRPM * 100).rounded()))
        }
    }

    private func syncPolling() {
        let needsPoll = isPopoverVisible || (isAvailable && (mode != .system || safetyTripped))
        if needsPoll {
            guard pollTimer == nil else { return }
            let t = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshTelemetry()
                }
            }
            t.tolerance = 0.5
            RunLoop.main.add(t, forMode: .common)
            pollTimer = t
        } else {
            pollTimer?.invalidate()
            pollTimer = nil
        }
    }
}
