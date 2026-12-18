import AppKit
import CoreGraphics
import ScreenCaptureKit
import SwiftUI

public struct SwitcherWindowItem: Identifiable {
    public let id: CGWindowID
    public let pid: pid_t
    public let appName: String
    public let title: String
    public let icon: NSImage?
    public var thumbnail: NSImage?
}

@MainActor
public final class WindowSwitcherManager: ObservableObject, SkyModule {
    public static let shared = WindowSwitcherManager()
    public let moduleID = "window_switcher"

    @Published public var windows: [SwitcherWindowItem] = []
    @Published public var selectedIndex: Int = 0
    @Published public var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "skymac_window_switcher_enabled")
            KeyInterceptor.shared.isWindowSwitcherEnabled = isEnabled
        }
    }

    private var hudPanel: NSPanel?
    private var thumbnailGeneration: Int = 0

    private init() {
        if UserDefaults.standard.object(forKey: "skymac_window_switcher_enabled") != nil {
            self.isEnabled = UserDefaults.standard.bool(forKey: "skymac_window_switcher_enabled")
        } else {
            self.isEnabled = true
        }
    }

    public func start() {
        KeyInterceptor.shared.isWindowSwitcherEnabled = isEnabled
    }

    public func stop() {
        hideHUD()
    }

    public func handleShortcut(reversed: Bool) {
        guard isEnabled else { return }
        if !KeyInterceptor.shared.isWindowSwitcherVisible {
            refreshWindows()
            guard !windows.isEmpty else { return }
            selectedIndex = windows.count > 1 ? (reversed ? windows.count - 1 : 1) : 0
            showHUD()
        } else {
            if reversed {
                selectedIndex = (selectedIndex - 1 + windows.count) % max(1, windows.count)
            } else {
                selectedIndex = (selectedIndex + 1) % max(1, windows.count)
            }
        }
    }

    public func handleKey(_ keyCode: UInt16, flags: CGEventFlags, isFlagsChanged: Bool) -> Bool {
        if isFlagsChanged {
            let mods = flags.intersection([.maskCommand, .maskAlternate, .maskControl])
            if mods.isEmpty {
                activateSelected()
                return true
            }
            return false
        }
        switch keyCode {
        case 53: // Esc
            hideHUD()
            return true
        case 124, 125: // Right / Down
            selectedIndex = (selectedIndex + 1) % max(1, windows.count)
            return true
        case 123, 126: // Left / Up
            selectedIndex = (selectedIndex - 1 + windows.count) % max(1, windows.count)
            return true
        case 36: // Enter
            activateSelected()
            return true
        default:
            return false
        }
    }

    public func refreshWindows() {
        let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var list: [SwitcherWindowItem] = []
        for dict in infoList {
            guard let layer = dict[kCGWindowLayer as String] as? Int, layer == 0,
                  let wid = dict[kCGWindowNumber as String] as? CGWindowID,
                  let pid = dict[kCGWindowOwnerPID as String] as? pid_t,
                  let owner = dict[kCGWindowOwnerName as String] as? String else { continue }
            let title = (dict[kCGWindowName as String] as? String) ?? ""
            let bounds = dict[kCGWindowBounds as String] as? [String: Any]
            let w = (bounds?["Width"] as? CGFloat) ?? 0
            let h = (bounds?["Height"] as? CGFloat) ?? 0
            guard w >= 80 && h >= 80 else { continue }
            let app = NSRunningApplication(processIdentifier: pid)
            list.append(SwitcherWindowItem(id: wid, pid: pid, appName: owner, title: title.isEmpty ? owner : title, icon: app?.icon, thumbnail: nil))
        }
        windows = list
        beginThumbnailCapture()
    }

    private func beginThumbnailCapture() {
        thumbnailGeneration &+= 1
        let gen = thumbnailGeneration
        let ids = Set(windows.map(\.id))
        guard !ids.isEmpty, CGPreflightScreenCaptureAccess() else { return }

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) else {
                return
            }
            let matchingWindows = content.windows.filter { ids.contains($0.windowID) }
            for scWin in matchingWindows {
                let wid = scWin.windowID
                let filter = SCContentFilter(desktopIndependentWindow: scWin)
                let cfg = SCStreamConfiguration()
                cfg.width = 400
                cfg.height = 240
                cfg.showsCursor = false
                guard let cgImg = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg) else {
                    continue
                }
                await MainActor.run { [weak self] in
                    guard let self, self.thumbnailGeneration == gen else { return }
                    if let idx = self.windows.firstIndex(where: { $0.id == wid }) {
                        self.windows[idx].thumbnail = NSImage(cgImage: cgImg, size: NSSize(width: 200, height: 120))
                    }
                }
            }
        }
    }

    private func showHUD() {
        if hudPanel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 180),
                styleMask: [.nonactivatingPanel, .borderless],
                backing: .buffered,
                defer: false
            )
            panel.level = .floating
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.contentViewController = NSHostingController(rootView: WindowSwitcherHUDView(manager: self))
            hudPanel = panel
        }
        if let screen = NSScreen.main {
            let x = screen.visibleFrame.midX - 260
            let y = screen.visibleFrame.midY - 90
            hudPanel?.setFrameOrigin(NSPoint(x: x, y: y))
        }
        hudPanel?.orderFrontRegardless()
        KeyInterceptor.shared.isWindowSwitcherVisible = true
    }

    public func hideHUD() {
        hudPanel?.orderOut(nil)
        KeyInterceptor.shared.isWindowSwitcherVisible = false
    }

    public func activateSelected() {
        guard selectedIndex >= 0, selectedIndex < windows.count else {
            hideHUD()
            return
        }
        let target = windows[selectedIndex]
        hideHUD()
        NSRunningApplication(processIdentifier: target.pid)?.activate()
        raiseSpecificWindow(pid: target.pid, targetTitle: target.title)
    }

    private func raiseSpecificWindow(pid: pid_t, targetTitle: String) {
        guard AXIsProcessTrusted() else { return }
        let appEl = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appEl, 0.1)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let axWindows = windowsRef as? [AXUIElement], !axWindows.isEmpty else { return }

        let matched = axWindows.first { win in
            var titleRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(win, kAXTitleAttribute as CFString, &titleRef) == .success,
                  let title = titleRef as? String else { return false }
            return title == targetTitle
        } ?? axWindows.first

        if let win = matched {
            AXUIElementSetAttributeValue(win, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(win, kAXRaiseAction as CFString)
        }
    }
}

private struct WindowSwitcherHUDView: View {
    @ObservedObject var manager: WindowSwitcherManager

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Array(manager.windows.enumerated()), id: \.element.id) { idx, win in
                    VStack(spacing: 6) {
                        if let thumb = win.thumbnail {
                            Image(nsImage: thumb)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 110, height: 68)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        } else if let icon = win.icon {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 44, height: 44)
                        } else {
                            Image(systemName: "macwindow")
                                .font(.system(size: 32))
                        }
                        Text(win.appName)
                            .font(.system(size: FS.label, weight: .semibold))
                            .lineLimit(1)
                        Text(win.title)
                            .font(.system(size: FS.caption))
                            .foregroundColor(Tone.muted)
                            .lineLimit(1)
                    }
                    .frame(width: 110, height: 110)
                    .padding(6)
                    .background(
                        RoundedRectangle(cornerRadius: Rad.md, style: .continuous)
                            .fill(idx == manager.selectedIndex ? Tone.accent.opacity(0.22) : Color.primary.opacity(0.05))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Rad.md, style: .continuous)
                            .stroke(idx == manager.selectedIndex ? Tone.accent : Color.clear, lineWidth: 2)
                    )
                    .onTapGesture {
                        manager.selectedIndex = idx
                        manager.activateSelected()
                    }
                }
            }
            .padding(14)
        }
        .frame(width: 520, height: 150)
        .background(.ultraThickMaterial)
        .clipShape(RoundedRectangle(cornerRadius: Rad.lg, style: .continuous))
    }
}
