import AppKit
import ApplicationServices

@MainActor
public final class FinderCutPasteManager: ObservableObject, SkyModule {
    public static let shared = FinderCutPasteManager()
    public let moduleID = "finder_cut_paste"

    @Published public var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "skymac_finder_cut_paste")
            KeyInterceptor.shared.isFinderCutPasteEnabled = isEnabled
        }
    }

    @Published public private(set) var hasCutItems: Bool = false
    private var cutChangeCount: Int?

    private init() {
        if UserDefaults.standard.object(forKey: "skymac_finder_cut_paste") != nil {
            self.isEnabled = UserDefaults.standard.bool(forKey: "skymac_finder_cut_paste")
        } else {
            self.isEnabled = true
        }
    }

    public func start() {
        KeyInterceptor.shared.isFinderCutPasteEnabled = isEnabled
    }

    public func stop() {
        hasCutItems = false
        cutChangeCount = nil
    }

    public func handleKey(keyCode: UInt16) -> Bool {
        guard isEnabled,
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" else {
            return false
        }

        // Ignore when editing text (renaming a file or typing in search bar)
        if isEditingTextFieldInFinder() {
            return false
        }

        switch keyCode {
        case 7: // Cmd+X -> trigger Cmd+C then mark cut state
            synthesizeKey(keyCode: 8, flags: .maskCommand)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
                self?.cutChangeCount = NSPasteboard.general.changeCount
                self?.hasCutItems = true
            }
            return true
        case 8: // Cmd+C -> cancel cut state
            hasCutItems = false
            cutChangeCount = nil
            return false
        case 9: // Cmd+V -> if cut state matches current pasteboard, send Opt+Cmd+V (Move Item Here)
            if hasCutItems, cutChangeCount == NSPasteboard.general.changeCount {
                hasCutItems = false
                cutChangeCount = nil
                synthesizeKey(keyCode: 9, flags: [.maskCommand, .maskAlternate])
                return true
            }
            return false
        default:
            return false
        }
    }

    private func isEditingTextFieldInFinder() -> Bool {
        let systemWide = AXUIElementCreateSystemWide()
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let elem = focused else { return false }
        var roleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(elem as! AXUIElement, kAXRoleAttribute as CFString, &roleRef)
        let role = roleRef as? String ?? ""
        return role == (kAXTextFieldRole as String) || role == (kAXTextAreaRole as String)
    }

    private func synthesizeKey(keyCode: CGKeyCode, flags: CGEventFlags) {
        let src = CGEventSource(stateID: .hidSystemState)
        let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true)
        let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false)
        down?.flags = flags
        up?.flags = flags
        down?.post(tap: .cgSessionEventTap)
        up?.post(tap: .cgSessionEventTap)
    }
}
