import Foundation
import AppKit
import Combine

public enum PowerTimerAction: String, CaseIterable, Identifiable, Sendable {
    case sleepMac = "sleep"
    case shutDown = "shutdown"
    case sleepDisplay = "display"

    public var id: String { rawValue }

    @MainActor
    public var title: String {
        switch self {
        case .sleepMac: return tr("Ngủ máy", "Sleep Mac")
        case .shutDown: return tr("Tắt máy", "Shut Down")
        case .sleepDisplay: return tr("Tắt màn hình", "Sleep Screen")
        }
    }

    public var icon: String {
        switch self {
        case .sleepMac: return "moon.zzz.fill"
        case .shutDown: return "power"
        case .sleepDisplay: return "display"
        }
    }
}

/// Countdown timer to automatically Sleep Mac, Sleep Display, or Shut Down (e.g. after rendering/downloading).
@MainActor
public final class PowerTimerManager: ObservableObject, SkyModule {
    public static let shared = PowerTimerManager()
    public let moduleID = "power_timer"

    @Published public var selectedAction: PowerTimerAction = .sleepMac
    @Published public var selectedMinutes: Int = 15
    @Published public private(set) var isActive: Bool = false
    @Published public private(set) var remainingSeconds: Int = 0
    @Published public private(set) var statusMessage: String?

    private var timer: Timer?
    private var endDate: Date?

    private init() {}
    public func start() {}
    public func stop() {
        cancel()
    }

    public func didWake(sleepDuration: TimeInterval) {
        guard isActive, let end = endDate else { return }
        let remaining = Int(ceil(end.timeIntervalSinceNow))
        if remaining <= 0 {
            // Do not immediately put the Mac back to sleep right after the user wakes it up
            cancel()
            statusMessage = tr("Đã huỷ hẹn giờ cũ khi máy ngủ.", "Cancelled expired timer after sleep.")
        } else {
            remainingSeconds = remaining
        }
    }

    public var remainingFormatted: String {
        let hrs = remainingSeconds / 3600
        let mins = (remainingSeconds % 3600) / 60
        let secs = remainingSeconds % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }

    public func startTimer(minutes: Int? = nil, action: PowerTimerAction? = nil) {
        if let action { selectedAction = action }
        if let minutes { selectedMinutes = max(1, min(720, minutes)) }
        timer?.invalidate()
        remainingSeconds = selectedMinutes * 60
        endDate = Date().addingTimeInterval(TimeInterval(remainingSeconds))
        isActive = true
        statusMessage = nil

        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isActive, let end = self.endDate else { return }
                let rem = Int(ceil(end.timeIntervalSinceNow))
                if rem > 0 {
                    if self.remainingSeconds != rem { self.remainingSeconds = rem }
                } else {
                    self.executeActionAndStop()
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    public func cancel() {
        timer?.invalidate()
        timer = nil
        endDate = nil
        isActive = false
        remainingSeconds = 0
    }

    private func executeActionAndStop() {
        let actionToRun = selectedAction
        cancel()
        // Release any active Caffeinate hold so sleep/shutdown executes cleanly
        if CaffeinateManager.shared.isActive {
            CaffeinateManager.shared.disable()
        }
        switch actionToRun {
        case .sleepDisplay:
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            proc.arguments = ["displaysleepnow"]
            try? proc.run()
        case .sleepMac:
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            proc.arguments = ["sleepnow"]
            try? proc.run()
        case .shutDown:
            if let script = NSAppleScript(source: "tell application \"Finder\" to shut down") {
                var err: NSDictionary?
                script.executeAndReturnError(&err)
                if err != nil {
                    statusMessage = tr("Cần cấp quyền Automation Finder để tự tắt máy.", "Grant Finder Automation permission to shut down.")
                }
            }
        }
    }
}
