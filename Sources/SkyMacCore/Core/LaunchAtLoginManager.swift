import Foundation
import AppKit
import ServiceManagement
import Combine

@MainActor
public final class LaunchAtLoginManager: ObservableObject {
    public static let shared = LaunchAtLoginManager()

    @Published public private(set) var isEnabled: Bool = false
    @Published public private(set) var requiresApproval: Bool = false
    @Published public var statusMessage: String?

    private var activeObserver: NSObjectProtocol?

    public init() {
        refresh()
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
    }

    public func refresh() {
        let st = SMAppService.mainApp.status
        isEnabled = (st == .enabled)
        requiresApproval = (st == .requiresApproval)
        if requiresApproval {
            statusMessage = tr("Cần bật cho phép SkyMyMac trong Cài đặt → Mục đăng nhập.", "Approval required in System Settings → Login Items.")
        }
    }

    public func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    public func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            statusMessage = nil
        } catch {
            statusMessage = error.localizedDescription
            SkyLogger.log("LaunchAtLogin error: \(error.localizedDescription)")
        }
        refresh()
    }
}
