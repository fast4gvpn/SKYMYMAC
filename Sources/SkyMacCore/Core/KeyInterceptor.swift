import AppKit
import CoreGraphics

/// Lightweight global CGEventTap dispatcher.
/// Uses `Unmanaged.passUnretained(event)` to guarantee zero event retain leaks.
@MainActor
public final class KeyInterceptor: SkyModule {
    public static let shared = KeyInterceptor()
    public let moduleID = "key_interceptor"

    public var isRunning: Bool { eventTap != nil }

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var mouseMonitor: Any?

    // Runtime feature flags updated by managers
    public var isWindowSnapEnabled = true
    public var isClipboardEnabled = true
    public var isCursorBrightnessEnabled = true
    public var isFinderCutPasteEnabled = true
    public private(set) var isMouseChordEnabled = false
    public var isWindowSwitcherEnabled = true
    public var isVietnameseInputEnabled = false {
        didSet {
            if isVietnameseInputEnabled != oldValue && isRunning {
                syncMouseMonitor()
            }
        }
    }
    public private(set) var isReverseScrollEnabled = false
    public private(set) var isMouseSideButtonsEnabled = false
    public var isMouseBoostRightClickEnabled = false {
        didSet {
            if isMouseBoostRightClickEnabled != oldValue && isRunning {
                stop()
                start()
            }
        }
    }
    public var isCleanModeLocked = false {
        didSet {
            if isCleanModeLocked != oldValue && isRunning {
                stop()
                start()
            }
        }
    }
    private var isStopping = false

    public var isClipboardHUDVisible = false
    public var isClipboardSearchEmpty = true
    public var isWindowSwitcherVisible = false

    private var leftMouseDown = false
    private var rightMouseDown = false
    private var leftMouseDownTime: CFAbsoluteTime = 0
    private var rightMouseDownTime: CFAbsoluteTime = 0
    private var firstChordPoint: CGPoint = .zero
    private var lastChordTriggerTime: CFAbsoluteTime = 0

    public var onShortcut: ((ShortcutMatch) -> Bool)?
    public var onBrightnessKey: ((_ increase: Bool) -> Bool)?
    public var onClipboardHUDKey: ((_ keyCode: UInt16, _ flags: CGEventFlags) -> Bool)?
    public var onWindowSwitcherKey: ((_ keyCode: UInt16, _ flags: CGEventFlags, _ isFlagsChanged: Bool) -> Bool)?
    public var onFinderCutCopyPaste: ((_ keyCode: UInt16) -> Bool)?
    public var onVietnameseKey: ((_ proxy: CGEventTapProxy, _ event: CGEvent, _ keyCode: UInt16, _ flags: CGEventFlags) -> Bool)?
    public var onMouseDown: (() -> Void)?
    public var onRightMouseDown: ((_ event: CGEvent) -> Bool)?
    public var onFlagsChanged: ((_ flags: CGEventFlags) -> Void)?
    public var onCleanModeUnlock: (() -> Void)?
    public var onScrollWheel: ((_ event: CGEvent) -> Bool)?
    public var onOtherMouseDown: ((_ event: CGEvent) -> Bool)?
    public var onMissionControlChord: (() -> Void)?

    private init() {}

    public func updateMouseFixFlags(reverseScroll: Bool, sideButtons: Bool, missionControlChord: Bool = false) {
        let changed = (isReverseScrollEnabled != reverseScroll)
            || (isMouseSideButtonsEnabled != sideButtons)
            || (isMouseChordEnabled != missionControlChord)
        isReverseScrollEnabled = reverseScroll
        isMouseSideButtonsEnabled = sideButtons
        isMouseChordEnabled = missionControlChord
        if changed && isRunning {
            stop()
            start()
        }
    }

    public func start() {
        guard eventTap == nil else { return }
        guard AXIsProcessTrusted() else {
            SkyLogger.log("KeyInterceptor: Accessibility not trusted yet.")
            return
        }
        isStopping = false

        var mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << 14) // NX_SYSDEFINED for media keys (F1/F2)

        if isMouseChordEnabled {
            mask |= (1 << CGEventType.leftMouseDown.rawValue) |
                    (1 << CGEventType.leftMouseUp.rawValue) |
                    (1 << CGEventType.rightMouseDown.rawValue) |
                    (1 << CGEventType.rightMouseUp.rawValue)
        }
        if isMouseBoostRightClickEnabled {
            mask |= (1 << CGEventType.rightMouseDown.rawValue) |
                    (1 << CGEventType.otherMouseDown.rawValue)
        }
        if isCleanModeLocked {
            mask |= (1 << CGEventType.keyUp.rawValue) |
                    (1 << CGEventType.leftMouseDown.rawValue) |
                    (1 << CGEventType.leftMouseUp.rawValue) |
                    (1 << CGEventType.rightMouseDown.rawValue) |
                    (1 << CGEventType.rightMouseUp.rawValue) |
                    (1 << CGEventType.otherMouseDown.rawValue) |
                    (1 << CGEventType.otherMouseUp.rawValue) |
                    (1 << CGEventType.scrollWheel.rawValue)
        }
        if isReverseScrollEnabled {
            mask |= (1 << CGEventType.scrollWheel.rawValue)
        }
        if isMouseSideButtonsEnabled {
            mask |= (1 << CGEventType.otherMouseDown.rawValue)
        }

        let callback: CGEventTapCallBack = { proxy, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let interceptor = Unmanaged<KeyInterceptor>.fromOpaque(refcon).takeUnretainedValue()
            return interceptor.handleEvent(proxy: proxy, type: type, event: event)
        }

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        // Follow GoNhanh: prefer .cghidEventTap so synthetic .cgSessionEventTap injections flow cleanly downstream,
        // falling back to .cgSessionEventTap if HID tap is unavailable.
        let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: selfPtr
        ) ?? CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: selfPtr
        )
        guard let tap else {
            SkyLogger.log("KeyInterceptor: Failed to create CGEventTap.")
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        runLoopSource = source

        syncMouseMonitor()
        SkyLogger.log("KeyInterceptor: Started CGEventTap.")
    }

    private func syncMouseMonitor() {
        if isVietnameseInputEnabled && isRunning {
            if mouseMonitor == nil {
                mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.onMouseDown?()
                    }
                }
            }
        } else if let monitor = mouseMonitor {
            NSEvent.removeMonitor(monitor)
            mouseMonitor = nil
        }
    }

    public func ensureTapEnabled() {
        guard !isStopping else { return }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
        } else if AXIsProcessTrusted() {
            start()
        }
    }

    public func stop() {
        isStopping = true
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
            self.mouseMonitor = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            if let source = runLoopSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            }
            CFMachPortInvalidate(tap)
        }
        runLoopSource = nil
        eventTap = nil
        leftMouseDown = false
        rightMouseDown = false
    }

    private func handleEvent(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if isStopping {
            return Unmanaged.passUnretained(event)
        }
        let marker = event.getIntegerValueField(.eventSourceUserData)
        if marker == VietnameseInputManager.syntheticEventMarker || marker == MouseFixManager.syntheticScrollMarker {
            return Unmanaged.passUnretained(event)
        }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap, !isStopping {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            onMouseDown?() // Reset Vietnamese syllable buffer so any missed key never desyncs tones
            return Unmanaged.passUnretained(event)
        }

        // Keyboard & Trackpad Clean Mode Lock: swallow all input except ⌘+⌥+U unlock chord
        if isCleanModeLocked {
            if type == .keyDown {
                let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
                let mods = event.flags.intersection(ShortcutBinding.modifierMask)
                if code == 32 && mods == [.maskCommand, .maskAlternate] { // ⌘ + ⌥ + U
                    DispatchQueue.main.async { [weak self] in
                        self?.onCleanModeUnlock?()
                    }
                }
            }
            return nil
        }

        if type == .scrollWheel && isReverseScrollEnabled {
            if onScrollWheel?(event) == true {
                return nil
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .otherMouseDown && (isMouseSideButtonsEnabled || isMouseBoostRightClickEnabled) {
            if onOtherMouseDown?(event) == true {
                return nil
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .rightMouseDown && isMouseBoostRightClickEnabled {
            if onRightMouseDown?(event) == true {
                return nil
            }
        }

        // Reset Vietnamese syllable buffer on mouse clicks so cursor jumps never corrupt the next word
        if type == .leftMouseDown || type == .rightMouseDown {
            onMouseDown?()
        }

        // Mouse Left+Right simultaneous chord (<= 300ms) -> Mission Control (like 3-finger swipe up)
        if isMouseChordEnabled {
            let now = CFAbsoluteTimeGetCurrent()
            let loc = event.location
            switch type {
            case .leftMouseDown:
                leftMouseDown = true
                leftMouseDownTime = now
                if !rightMouseDown {
                    firstChordPoint = loc
                } else if abs(now - rightMouseDownTime) <= 0.30,
                          hypot(loc.x - firstChordPoint.x, loc.y - firstChordPoint.y) <= 16,
                          now - lastChordTriggerTime > 0.55 {
                    lastChordTriggerTime = now
                    leftMouseDown = false
                    rightMouseDown = false
                    Self.postSyntheticMouseUp(type: .rightMouseUp, button: .right, at: loc)
                    DispatchQueue.main.async { [weak self] in
                        self?.onMissionControlChord?()
                    }
                    return nil
                }
            case .leftMouseUp:
                leftMouseDown = false
            case .rightMouseDown:
                rightMouseDown = true
                rightMouseDownTime = now
                if !leftMouseDown {
                    firstChordPoint = loc
                } else if abs(now - leftMouseDownTime) <= 0.30,
                          hypot(loc.x - firstChordPoint.x, loc.y - firstChordPoint.y) <= 16,
                          now - lastChordTriggerTime > 0.55 {
                    lastChordTriggerTime = now
                    leftMouseDown = false
                    rightMouseDown = false
                    Self.postSyntheticMouseUp(type: .leftMouseUp, button: .left, at: loc)
                    DispatchQueue.main.async { [weak self] in
                        self?.onMissionControlChord?()
                    }
                    return nil
                }
            case .rightMouseUp:
                rightMouseDown = false
            default:
                break
            }
        }

        // Media keys (F1 / F2 brightness)
        if type.rawValue == 14, isCursorBrightnessEnabled {
            if let nsEvent = NSEvent(cgEvent: event), nsEvent.subtype.rawValue == 8 {
                let data1 = nsEvent.data1
                let keyCode = (data1 & 0xFFFF0000) >> 16
                let keyFlags = data1 & 0x0000FFFF
                let keyState = (keyFlags & 0xFF00) >> 8
                if keyState == 0x0A { // key down
                    if keyCode == 3 { // NX_KEYTYPE_BRIGHTNESS_DOWN
                        if onBrightnessKey?(false) == true { return nil }
                    } else if keyCode == 2 { // NX_KEYTYPE_BRIGHTNESS_UP
                        if onBrightnessKey?(true) == true { return nil }
                    }
                }
            }
            return Unmanaged.passUnretained(event)
        }

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags

        if type == .flagsChanged {
            onFlagsChanged?(flags)
            if isWindowSwitcherVisible {
                if onWindowSwitcherKey?(keyCode, flags, true) == true {
                    return nil
                }
            }
        }

        guard type == .keyDown else {
            return Unmanaged.passUnretained(event)
        }

        if isClipboardHUDVisible {
            if onClipboardHUDKey?(keyCode, flags) == true {
                return nil
            }
        }

        if isWindowSwitcherVisible {
            if onWindowSwitcherKey?(keyCode, flags, false) == true {
                return nil
            }
        }

        // Finder Cut/Copy/Paste (Cmd+X / Cmd+C / Cmd+V)
        if isFinderCutPasteEnabled {
            let mods = flags.intersection(ShortcutBinding.modifierMask)
            if mods == .maskCommand, [7, 8, 9].contains(keyCode) { // X=7, C=8, V=9
                if onFinderCutCopyPaste?(keyCode) == true {
                    return nil
                }
            }
        }

        // Global customizable shortcuts (dispatch asynchronously so EventTap returns immediately with 0ms lag)
        if let match = ShortcutManager.shared.configuration.match(keyCode, flags: flags) {
            if let handler = onShortcut, handler(match) {
                return nil
            }
        }

        // Vietnamese Input Engine (Gõ Nhanh)
        if isVietnameseInputEnabled {
            if onVietnameseKey?(proxy, event, keyCode, flags) == true {
                return nil
            }
        }

        return Unmanaged.passUnretained(event)
    }

    private nonisolated static func postSyntheticMouseUp(type: CGEventType, button: CGMouseButton, at point: CGPoint) {
        let src = CGEventSource(stateID: .hidSystemState)
        guard let up = CGEvent(mouseEventSource: src, mouseType: type, mouseCursorPosition: point, mouseButton: button) else {
            return
        }
        up.setIntegerValueField(.eventSourceUserData, value: VietnameseInputManager.syntheticEventMarker)
        up.post(tap: .cgSessionEventTap)
    }
}
