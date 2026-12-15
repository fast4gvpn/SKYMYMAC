import AppKit
import CoreGraphics
import Combine

/// Pure scroll-inversion math helper (unit-testable without CGEvent tap).
public enum MouseScrollTransform {
    public static func shouldInvert(isContinuousTrackpad: Bool, reverseMouseEnabled: Bool) -> Bool {
        reverseMouseEnabled && !isContinuousTrackpad
    }

    public static func apply(to event: CGEvent, reverseVertical: Bool, reverseHorizontal: Bool, multiplier: Double) {
        let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        guard !isContinuous else { return } // Never touch MacBook Trackpad!

        let scale = max(0.5, min(8.0, multiplier))
        if reverseVertical || abs(scale - 1.0) > 0.01 {
            let sign = reverseVertical ? -1.0 : 1.0
            let d1 = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
            let p1 = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
            let f1 = event.getIntegerValueField(.scrollWheelEventFixedPtDeltaAxis1)
            event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64((Double(d1) * sign * scale).rounded()))
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64((Double(p1) * sign * scale).rounded()))
            event.setIntegerValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Int64((Double(f1) * sign * scale).rounded()))
        }

        if reverseHorizontal {
            let d2 = event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
            let p2 = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
            let f2 = event.getIntegerValueField(.scrollWheelEventFixedPtDeltaAxis2)
            event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: -d2)
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: -p2)
            event.setIntegerValueField(.scrollWheelEventFixedPtDeltaAxis2, value: -f2)
        }
    }
}

/// Mac Mouse Fix replacement: reverses external discrete mouse wheel independently of Trackpad,
/// optional scroll speed multiplier, and Mouse Button 4/5 Back/Forward navigation.
@MainActor
public final class MouseFixManager: ObservableObject, SkyModule {
    public static let shared = MouseFixManager()
    public let moduleID = "mouse_fix"

    private enum Keys {
        static let reverseScroll = "skymymac_mouse_reverse_scroll"
        static let reverseHorizontal = "skymymac_mouse_reverse_horiz"
        static let scrollMultiplier = "skymymac_mouse_scroll_multiplier"
        static let sideButtons = "skymymac_mouse_side_buttons"
        static let missionControlChord = "skymymac_mouse_mission_control_chord"
    }

    @Published public var isReverseScrollEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isReverseScrollEnabled, forKey: Keys.reverseScroll)
            syncInterceptorFlags()
        }
    }

    @Published public var isReverseHorizontalEnabled: Bool {
        didSet { UserDefaults.standard.set(isReverseHorizontalEnabled, forKey: Keys.reverseHorizontal) }
    }

    @Published public var scrollMultiplier: Double {
        didSet {
            let clamped = min(8.0, max(0.5, scrollMultiplier))
            if scrollMultiplier != clamped { scrollMultiplier = clamped; return }
            UserDefaults.standard.set(clamped, forKey: Keys.scrollMultiplier)
            syncInterceptorFlags()
        }
    }

    @Published public var isSideButtonsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isSideButtonsEnabled, forKey: Keys.sideButtons)
            syncInterceptorFlags()
        }
    }

    /// Press Left + Right mouse buttons simultaneously (<= 300ms) -> Open Mission Control (like 3-finger swipe up).
    @Published public var isMissionControlChordEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isMissionControlChordEnabled, forKey: Keys.missionControlChord)
            syncInterceptorFlags()
        }
    }

    private init() {
        self.isReverseScrollEnabled = UserDefaults.standard.bool(forKey: Keys.reverseScroll)
        self.isReverseHorizontalEnabled = UserDefaults.standard.bool(forKey: Keys.reverseHorizontal)
        let savedMult = UserDefaults.standard.double(forKey: Keys.scrollMultiplier)
        self.scrollMultiplier = savedMult >= 0.5 ? min(8.0, savedMult) : 1.0
        self.isSideButtonsEnabled = UserDefaults.standard.bool(forKey: Keys.sideButtons)
        if UserDefaults.standard.object(forKey: Keys.missionControlChord) != nil {
            self.isMissionControlChordEnabled = UserDefaults.standard.bool(forKey: Keys.missionControlChord)
        } else {
            self.isMissionControlChordEnabled = true
        }
    }

    public func start() {
        syncInterceptorFlags()
    }

    private func syncInterceptorFlags() {
        let needScrollTap = isReverseScrollEnabled || abs(scrollMultiplier - 1.0) > 0.01
        KeyInterceptor.shared.updateMouseFixFlags(
            reverseScroll: needScrollTap,
            sideButtons: isSideButtonsEnabled,
            missionControlChord: isMissionControlChordEnabled
        )
    }

    public func stop() {}

    public func handleScrollEvent(_ event: CGEvent) {
        let needScrollTap = isReverseScrollEnabled || abs(scrollMultiplier - 1.0) > 0.01
        guard needScrollTap else { return }
        MouseScrollTransform.apply(
            to: event,
            reverseVertical: isReverseScrollEnabled,
            reverseHorizontal: isReverseScrollEnabled && isReverseHorizontalEnabled,
            multiplier: scrollMultiplier
        )
    }

    public func handleOtherMouseDown(_ event: CGEvent) -> Bool {
        guard isSideButtonsEnabled else { return false }
        let buttonNumber = event.getIntegerValueField(.mouseEventButtonNumber)
        // Button 3 = Mouse Back, Button 4 = Mouse Forward -> Cmd+[ / Cmd+]
        let keyCode: CGKeyCode
        if buttonNumber == 3 {
            keyCode = 33 // '['
        } else if buttonNumber == 4 {
            keyCode = 30 // ']'
        } else {
            return false
        }
        DispatchQueue.main.async {
            let src = CGEventSource(stateID: .privateState)
            if let dn = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true),
               let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) {
                dn.flags = .maskCommand
                up.flags = .maskCommand
                dn.setIntegerValueField(.eventSourceUserData, value: VietnameseInputManager.syntheticEventMarker)
                up.setIntegerValueField(.eventSourceUserData, value: VietnameseInputManager.syntheticEventMarker)
                dn.post(tap: .cgSessionEventTap)
                up.post(tap: .cgSessionEventTap)
            }
        }
        return true
    }
}
