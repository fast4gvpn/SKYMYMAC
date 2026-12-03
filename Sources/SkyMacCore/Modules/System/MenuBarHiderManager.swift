import AppKit
import Combine

/// Hidden Bar-style Menu Bar Hider using 2 status items:
/// - `toggleItem` (created first, stays visible on the right with ‹ / ›)
/// - `spacerItem` (created second, sits to the left of `toggleItem`; expands to 10,000pt when collapsed to push older icons off-screen)
@MainActor
public final class MenuBarHiderManager: ObservableObject, SkyModule {
    public static let shared = MenuBarHiderManager()
    public let moduleID = "menubar_hider"

    @Published public var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "skymymac_menubar_hider_enabled")
            syncItems()
        }
    }

    @Published public private(set) var isCollapsed: Bool = false

    private var toggleItem: NSStatusItem?
    private var spacerItem: NSStatusItem?

    private init() {
        self.isEnabled = UserDefaults.standard.bool(forKey: "skymymac_menubar_hider_enabled")
    }

    public func start() {
        syncItems()
    }

    public func stop() {
        if let spacerItem {
            NSStatusBar.system.removeStatusItem(spacerItem)
            self.spacerItem = nil
        }
        if let toggleItem {
            NSStatusBar.system.removeStatusItem(toggleItem)
            self.toggleItem = nil
        }
        isCollapsed = false
    }

    public func toggleCollapse() {
        if !isEnabled { isEnabled = true }
        isCollapsed.toggle()
        updateUI()
    }

    private func syncItems() {
        if isEnabled {
            if toggleItem == nil {
                let toggle = NSStatusBar.system.statusItem(withLength: 22)
                if let btn = toggle.button {
                    btn.title = "‹"
                    btn.font = NSFont.systemFont(ofSize: 14, weight: .bold)
                    btn.toolTip = tr("Thu gọn / Mở rộng Menu Bar (⌥⌘B)", "Collapse / Expand Menu Bar (⌥⌘B)")
                    btn.action = #selector(handleClick)
                    btn.target = self
                }
                toggleItem = toggle
            }
            if spacerItem == nil {
                let spacer = NSStatusBar.system.statusItem(withLength: 0)
                spacer.button?.title = ""
                spacerItem = spacer
            }
            updateUI()
        } else {
            stop()
        }
    }

    private func updateUI() {
        spacerItem?.length = isCollapsed ? 10000 : 0
        toggleItem?.button?.title = isCollapsed ? "›" : "‹"
    }

    @objc private func handleClick() {
        toggleCollapse()
    }
}
