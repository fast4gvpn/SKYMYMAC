import AppKit
import ApplicationServices
import CoreGraphics

public enum SnapAction: Sendable {
    case leftHalf, rightHalf, topHalf, bottomHalf
    case topLeft, topRight, bottomLeft, bottomRight
    case maximize, center, restore
    case nextDisplay, previousDisplay
}

@MainActor
public final class WindowSnapManager: ObservableObject, SkyModule {
    public static let shared = WindowSnapManager()
    public let moduleID = "window_snap"

    @Published public var isSnapEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isSnapEnabled, forKey: "skymac_snap_enabled")
            KeyInterceptor.shared.isWindowSnapEnabled = isSnapEnabled
        }
    }

    private struct WindowKey: Hashable {
        let element: AXUIElement
        static func == (lhs: Self, rhs: Self) -> Bool { CFEqual(lhs.element, rhs.element) }
        func hash(into hasher: inout Hasher) { hasher.combine(CFHash(element)) }
    }

    private var frameHistory = WindowFrameHistory<WindowKey>()

    private init() {
        if UserDefaults.standard.object(forKey: "skymac_snap_enabled") != nil {
            self.isSnapEnabled = UserDefaults.standard.bool(forKey: "skymac_snap_enabled")
        } else {
            self.isSnapEnabled = true
        }
    }

    public func start() {
        KeyInterceptor.shared.isWindowSnapEnabled = isSnapEnabled
    }

    public func stop() {}

    public static func targetRect(for action: SnapAction, in visibleFrame: CGRect, currentFrame: CGRect) -> CGRect {
        let x = visibleFrame.minX
        let y = visibleFrame.minY
        let w = visibleFrame.width
        let h = visibleFrame.height
        let halfW = (w / 2).rounded()
        let halfH = (h / 2).rounded()

        switch action {
        case .leftHalf:
            return CGRect(x: x, y: y, width: halfW, height: h)
        case .rightHalf:
            return CGRect(x: x + halfW, y: y, width: w - halfW, height: h)
        case .topHalf:
            return CGRect(x: x, y: y, width: w, height: halfH)
        case .bottomHalf:
            return CGRect(x: x, y: y + halfH, width: w, height: h - halfH)
        case .topLeft:
            return CGRect(x: x, y: y, width: halfW, height: halfH)
        case .topRight:
            return CGRect(x: x + halfW, y: y, width: w - halfW, height: halfH)
        case .bottomLeft:
            return CGRect(x: x, y: y + halfH, width: halfW, height: h - halfH)
        case .bottomRight:
            return CGRect(x: x + halfW, y: y + halfH, width: w - halfW, height: h - halfH)
        case .maximize:
            return visibleFrame
        case .center:
            let cw = min(currentFrame.width, w)
            let ch = min(currentFrame.height, h)
            return CGRect(x: x + ((w - cw) / 2).rounded(), y: y + ((h - ch) / 2).rounded(), width: cw, height: ch)
        case .restore, .nextDisplay, .previousDisplay:
            return currentFrame
        }
    }

    public static func axVisibleFrame(for screen: NSScreen) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let vf = screen.visibleFrame
        let axY = primaryHeight - (vf.origin.y + vf.height)
        return CGRect(x: vf.origin.x, y: axY, width: vf.width, height: vf.height)
    }

    public func perform(_ action: SnapAction) {
        guard isSnapEnabled, let window = focusedWindow(), let currentFrame = readFrame(of: window) else { return }
        let key = WindowKey(element: window)

        if action == .restore {
            if let restored = frameHistory.popRestoreFrame(for: key) {
                applyFrame(restored, to: window)
            }
            return
        }

        let screens = NSScreen.screens.sorted { $0.frame.minX < $1.frame.minX }
        guard !screens.isEmpty else { return }

        let currentScreen = screens.first { screen in
            let sf = Self.axVisibleFrame(for: screen)
            return sf.contains(CGPoint(x: currentFrame.midX, y: currentFrame.midY))
        } ?? screens[0]

        if action == .nextDisplay || action == .previousDisplay {
            guard screens.count > 1, let idx = screens.firstIndex(of: currentScreen) else { return }
            let nextIdx = action == .nextDisplay
                ? (idx + 1) % screens.count
                : (idx - 1 + screens.count) % screens.count
            let sourceVF = Self.axVisibleFrame(for: currentScreen)
            let targetVF = Self.axVisibleFrame(for: screens[nextIdx])
            let scaled = WindowFrameHistory<WindowKey>.scaledFrame(currentFrame, from: sourceVF, to: targetVF)
            frameHistory.recordBeforeSnap(key: key, currentFrame: currentFrame)
            applyFrame(scaled, to: window)
            frameHistory.recordAfterSnap(key: key, appliedFrame: scaled)
            return
        }

        let vf = Self.axVisibleFrame(for: currentScreen)
        let target = Self.targetRect(for: action, in: vf, currentFrame: currentFrame)
        frameHistory.recordBeforeSnap(key: key, currentFrame: currentFrame)
        applyFrame(target, to: window)
        frameHistory.recordAfterSnap(key: key, appliedFrame: target)
    }

    private func focusedWindow() -> AXUIElement? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let appElem = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElem, 0.08)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let window = value else { return nil }
        return (window as! AXUIElement)
    }

    private func readFrame(of window: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success else { return nil }
        var pos = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(posRef as! AXValue, .cgPoint, &pos)
        AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
        return CGRect(origin: pos, size: size)
    }

    private func applyFrame(_ rect: CGRect, to window: AXUIElement) {
        var pos = rect.origin
        var size = rect.size
        if let posVal = AXValueCreate(.cgPoint, &pos) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posVal)
        }
        if let sizeVal = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeVal)
        }
    }
}
