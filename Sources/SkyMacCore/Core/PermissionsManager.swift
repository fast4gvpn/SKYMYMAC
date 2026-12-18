import Foundation
import AppKit
import CoreGraphics
import ApplicationServices
import Combine

public struct PermissionItem: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let isGranted: Bool
    public let isRequired: Bool
    public let reason: String
    public let settingsURL: String
}

@MainActor
public final class PermissionsManager: ObservableObject, SkyModule {
    public static let shared = PermissionsManager()
    public let moduleID = "permissions"

    @Published public private(set) var hasAccessibility: Bool = false
    @Published public private(set) var hasScreenCapture: Bool = false
    @Published public private(set) var hasSMCHelper: Bool = false
    @Published public var isExpanded: Bool = false
    @Published public var isProbing: Bool = false

    private var pollTimer: Timer?
    private var activeObserver: NSObjectProtocol?

    public var missingCount: Int {
        (hasAccessibility ? 0 : 1) + (hasScreenCapture ? 0 : 1) + (hasSMCHelper ? 0 : 1)
    }

    public var allGranted: Bool { missingCount == 0 }

    public var items: [PermissionItem] {
        [
            PermissionItem(
                id: "accessibility",
                title: tr("Trợ năng (Accessibility)", "Accessibility"),
                isGranted: hasAccessibility,
                isRequired: true,
                reason: tr(
                    "Cần cho phím tắt toàn cục, bộ gõ Tiếng Việt, chia cửa sổ, Clipboard, Alt+Tab.",
                    "Required for global shortcuts, Vietnamese input, window snap, Clipboard, Alt+Tab."
                ),
                settingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
            ),
            PermissionItem(
                id: "screen_capture",
                title: tr("Ghi màn hình (Screen Recording)", "Screen Recording"),
                isGranted: hasScreenCapture,
                isRequired: false,
                reason: tr(
                    "Cần để chụp ảnh màn hình nhanh và xem trước cửa sổ.",
                    "Needed for quick screenshots and live window previews."
                ),
                settingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
            ),
            PermissionItem(
                id: "smc_helper",
                title: tr("Helper Phần cứng (SMC)", "Hardware SMC Helper"),
                isGranted: hasSMCHelper,
                isRequired: false,
                reason: tr(
                    "Cần để khóa sạc pin (AlDente) và điều khiển tốc độ quạt tản nhiệt.",
                    "Required for battery charge limiter (AlDente) and fan speed control."
                ),
                settingsURL: ""
            )
        ]
    }

    private init() {
        refreshStatus()
        if !hasAccessibility {
            isExpanded = true
        }
    }

    public func start() {
        refreshStatus()
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshStatus()
            }
        }
    }

    public func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        if let observer = activeObserver {
            NotificationCenter.default.removeObserver(observer)
            activeObserver = nil
        }
    }

    public func setPopoverVisible(_ visible: Bool) {
        if visible {
            refreshStatus()
            guard pollTimer == nil else { return }
            let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshStatus()
                }
            }
            timer.tolerance = 0.4
            RunLoop.main.add(timer, forMode: .common)
            pollTimer = timer
        } else {
            pollTimer?.invalidate()
            pollTimer = nil
        }
    }

    public func refreshStatus() {
        let ax = AXIsProcessTrusted()
        if hasAccessibility != ax { hasAccessibility = ax }
        let screen = CGPreflightScreenCaptureAccess()
        if hasScreenCapture != screen { hasScreenCapture = screen }
        let smc = PrivilegedHelper.isInstalled
        if hasSMCHelper != smc { hasSMCHelper = smc }

        // Auto-start KeyInterceptor as soon as Accessibility becomes granted
        if ax && !KeyInterceptor.shared.isRunning {
            KeyInterceptor.shared.start()
        }
    }

    public func probeNow() {
        isProbing = true
        refreshStatus()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.isProbing = false
        }
    }

    public func requestAccessibilityPrompt() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        refreshStatus()
    }

    public func requestScreenCapturePrompt() {
        _ = CGRequestScreenCaptureAccess()
        refreshStatus()
    }

    public func grantAllMissingPermissions() {
        // Prompt sequentially so macOS system modals and admin password sheets never pile up on top of each other
        if !hasAccessibility {
            requestAccessibilityPrompt()
            openSettings(urlString: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
            return
        }
        if !hasScreenCapture {
            requestScreenCapturePrompt()
            openSettings(urlString: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
            return
        }
        if !hasSMCHelper {
            BatteryManager.shared.installHelper()
        }
    }

    public func openSettings(urlString: String) {
        guard !urlString.isEmpty, let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    public static func relaunchApp() {
        // Stop CGEventTap immediately before terminating so WindowServer input never stalls
        KeyInterceptor.shared.stop()
        let path = Bundle.main.bundleURL.path
        let pid = ProcessInfo.processInfo.processIdentifier
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = [
            "-c",
            "for _ in $(seq 1 40); do kill -0 \"$1\" 2>/dev/null || break; sleep 0.25; done; /usr/bin/open -n \"$2\"",
            "sh",
            String(pid),
            path
        ]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try? proc.run()
        NSApp.terminate(nil)
    }
}
