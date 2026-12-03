import Foundation
import AppKit
import Combine

/// Controls MacBook keyboard backlight brightness using Apple's CoreBrightness KeyboardBrightnessClient.
@MainActor
public final class KeyboardBacklightManager: ObservableObject, SkyModule {
    public static let shared = KeyboardBacklightManager()
    public let moduleID = "keyboard_backlight"

    @Published public private(set) var isSupported: Bool = false
    @Published public private(set) var brightness: Double = 0.5
    @Published public private(set) var isAutoBrightnessEnabled: Bool = true

    private var client: NSObject?
    private let keyboardID: UInt64 = 1

    private init() {
        loadClient()
        refresh()
    }

    public func start() {}
    public func stop() {}

    public func setPopoverVisible(_ visible: Bool) {
        if visible {
            refresh()
        }
    }

    private func loadClient() {
        guard let bundle = Bundle(path: "/System/Library/PrivateFrameworks/CoreBrightness.framework"),
              bundle.load(),
              let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else {
            isSupported = false
            return
        }
        client = cls.init()
        isSupported = client != nil
    }

    public func refresh() {
        guard let client else { return }
        let selGet = NSSelectorFromString("brightnessForKeyboard:")
        if client.responds(to: selGet) {
            typealias GetFn = @convention(c) (AnyObject, Selector, UInt64) -> Float
            let val = Double(unsafeBitCast(client.method(for: selGet), to: GetFn.self)(client, selGet, keyboardID))
            if val >= 0 && val <= 1.0 {
                brightness = val
            }
        }
        let selAuto = NSSelectorFromString("isAutoBrightnessEnabledForKeyboard:")
        if client.responds(to: selAuto) {
            typealias AutoFn = @convention(c) (AnyObject, Selector, UInt64) -> Bool
            isAutoBrightnessEnabled = unsafeBitCast(client.method(for: selAuto), to: AutoFn.self)(client, selAuto, keyboardID)
        }
    }

    public func setBrightness(_ value: Double) {
        let clamped = min(1.0, max(0.0, value))
        brightness = clamped
        guard let client else { return }
        let selSet = NSSelectorFromString("setBrightness:forKeyboard:")
        if client.responds(to: selSet) {
            typealias SetFn = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool
            let ok = unsafeBitCast(client.method(for: selSet), to: SetFn.self)(client, selSet, Float(clamped), keyboardID)
            if ok {
                isSupported = true
            }
        }
    }

    public func stepBrightness(delta: Double) {
        setBrightness(brightness + delta)
    }

    public func setAutoBrightness(_ enabled: Bool) {
        isAutoBrightnessEnabled = enabled
        guard let client else { return }
        let selEnable = NSSelectorFromString("enableAutoBrightness:forKeyboard:")
        if client.responds(to: selEnable) {
            typealias EnableFn = @convention(c) (AnyObject, Selector, Bool, UInt64) -> Bool
            _ = unsafeBitCast(client.method(for: selEnable), to: EnableFn.self)(client, selEnable, enabled, keyboardID)
        }
    }
}
