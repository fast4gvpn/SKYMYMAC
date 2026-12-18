import Foundation
import AppKit
import CoreGraphics
import SwiftUI
import Combine

/// 20-20-20 Eye Care Break Reminder with floating translucent break HUD.
@MainActor
public final class EyeCareManager: ObservableObject, SkyModule {
    public static let shared = EyeCareManager()
    public let moduleID = "eye_care"

    private enum Keys {
        static let enabled = "skymymac_eyecare_enabled"
        static let intervalMinutes = "skymymac_eyecare_interval_min"
    }

    @Published public var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.enabled)
            if isEnabled {
                resetWorkTimer()
            } else {
                stopAll()
            }
        }
    }

    @Published public var intervalMinutes: Int {
        didSet {
            let clamped = max(5, min(90, intervalMinutes))
            if intervalMinutes != clamped { intervalMinutes = clamped; return }
            UserDefaults.standard.set(clamped, forKey: Keys.intervalMinutes)
            if isEnabled && !isOnBreak {
                remainingSeconds = clamped * 60
            }
        }
    }

    @Published public private(set) var remainingSeconds: Int = 20 * 60
    @Published public private(set) var isOnBreak: Bool = false
    @Published public private(set) var breakRemainingSeconds: Int = 20
    @Published public private(set) var isPausedDueToIdle: Bool = false

    public var remainingFormatted: String {
        let m = remainingSeconds / 60
        let s = remainingSeconds % 60
        return String(format: "%02d:%02d", m, s)
    }

    private let breakDurationSeconds = 20
    private let idlePauseThresholdSeconds: TimeInterval = 30
    private let idleAutoResetThresholdSeconds: TimeInterval = 120
    private var timer: Timer?
    private var hudPanel: NSPanel?

    private init() {
        let savedInterval = UserDefaults.standard.integer(forKey: Keys.intervalMinutes)
        self.intervalMinutes = (5...90).contains(savedInterval) ? savedInterval : 20
        self.isEnabled = UserDefaults.standard.bool(forKey: Keys.enabled)
        self.remainingSeconds = self.intervalMinutes * 60
    }

    public func start() {
        if isEnabled {
            resetWorkTimer()
        }
    }

    public func stop() {
        stopAll()
    }

    public func willSleep() {
        timer?.invalidate()
        timer = nil
        dismissHUD()
        if isOnBreak { isOnBreak = false }
    }

    public func didWake(sleepDuration: TimeInterval) {
        guard isEnabled else { return }
        if sleepDuration >= idleAutoResetThresholdSeconds {
            resetWorkTimer()
        } else {
            ensureTimerRunning()
        }
    }

    public func triggerBreakNow() {
        startBreak()
    }

    public func snooze(minutes: Int = 5) {
        dismissHUD()
        isOnBreak = false
        remainingSeconds = minutes * 60
        ensureTimerRunning()
    }

    public func skipBreak() {
        dismissHUD()
        isOnBreak = false
        remainingSeconds = intervalMinutes * 60
        if isEnabled {
            ensureTimerRunning()
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    private func resetWorkTimer() {
        dismissHUD()
        isOnBreak = false
        isPausedDueToIdle = false
        remainingSeconds = intervalMinutes * 60
        ensureTimerRunning()
    }

    private func stopAll() {
        timer?.invalidate()
        timer = nil
        isOnBreak = false
        isPausedDueToIdle = false
        dismissHUD()
    }

    private func ensureTimerRunning() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        if isOnBreak {
            if breakRemainingSeconds > 1 {
                breakRemainingSeconds -= 1
            } else {
                skipBreak()
            }
            return
        }

        guard isEnabled else {
            stopAll()
            return
        }

        // Only count down while user is actively interacting (mouse/keyboard idle < 30s).
        // If user stepped away for >= 2 minutes, treat that as a natural break and reset the timer.
        let idleSecs = Self.systemIdleSeconds()
        if idleSecs >= idleAutoResetThresholdSeconds {
            if !isPausedDueToIdle { isPausedDueToIdle = true }
            let full = intervalMinutes * 60
            if remainingSeconds != full { remainingSeconds = full }
            return
        }
        if idleSecs >= idlePauseThresholdSeconds {
            if !isPausedDueToIdle { isPausedDueToIdle = true }
            return
        }
        if isPausedDueToIdle { isPausedDueToIdle = false }

        if remainingSeconds > 1 {
            remainingSeconds -= 1
        } else {
            startBreak()
        }
    }

    private nonisolated static func systemIdleSeconds() -> TimeInterval {
        let anyEvent = CGEventType(rawValue: ~0)!
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyEvent)
    }

    private func startBreak() {
        isOnBreak = true
        breakRemainingSeconds = breakDurationSeconds
        ensureTimerRunning()
        showBreakHUD()
    }

    private func showBreakHUD() {
        if let panel = hudPanel {
            panel.orderFrontRegardless()
            return
        }

        let width: CGFloat = 330
        let height: CGFloat = 136
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(
            x: screenFrame.midX - width / 2,
            y: screenFrame.maxY - height - 36
        )

        let panel = NSPanel(
            contentRect: NSRect(origin: origin, size: NSSize(width: width, height: height)),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentViewController = NSHostingController(rootView: EyeCareBreakHUDView(manager: self))
        panel.orderFrontRegardless()
        hudPanel = panel
    }

    private func dismissHUD() {
        hudPanel?.orderOut(nil)
        hudPanel = nil
    }
}

private struct EyeCareBreakHUDView: View {
    @ObservedObject var manager: EyeCareManager

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "eye.fill")
                    .font(.system(size: 22))
                    .foregroundColor(.cyan)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Đến lúc nghỉ mắt (20-20-20)", "Time for an Eye Break"))
                        .font(.system(size: 13, weight: .bold))
                    Text(tr("Nhìn ra xa ~6m để thư giãn điều tiết mắt", "Look 20 ft (6m) away to relax eye strain"))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Text("\(manager.breakRemainingSeconds)s")
                    .font(.system(size: 18, weight: .bold, design: .monospaced))
                    .foregroundColor(.cyan)
            }

            ProgressView(value: Double(max(0, 20 - manager.breakRemainingSeconds)), total: 20.0)
                .tint(.cyan)

            HStack(spacing: 8) {
                Spacer()
                Button(tr("Hoãn 5 phút", "Snooze 5m")) {
                    manager.snooze(minutes: 5)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(tr("Bỏ qua", "Skip")) {
                    manager.skipBreak()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 330, height: 136)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                )
        )
    }
}
