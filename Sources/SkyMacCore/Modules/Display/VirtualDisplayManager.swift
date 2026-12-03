import Foundation
import CoreGraphics
import AppKit
import Combine

public struct VirtualDisplayPreset: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let width: Int
    public let height: Int
    public let refreshHz: Double

    public static let allPresets: [VirtualDisplayPreset] = [
        VirtualDisplayPreset(id: "1080p", title: "1080p Full HD (1920 × 1080)", width: 1920, height: 1080, refreshHz: 60),
        VirtualDisplayPreset(id: "2k", title: "2K QHD (2560 × 1440)", width: 2560, height: 1440, refreshHz: 60),
        VirtualDisplayPreset(id: "4k", title: "4K UHD (3840 × 2160)", width: 3840, height: 2160, refreshHz: 60),
        VirtualDisplayPreset(id: "mb16", title: "MacBook 16:10 (1800 × 1169)", width: 1800, height: 1169, refreshHz: 60),
        VirtualDisplayPreset(id: "ipad", title: "iPad Retina 4:3 (2048 × 1536)", width: 2048, height: 1536, refreshHz: 60),
        VirtualDisplayPreset(id: "1080p120", title: "1080p 120Hz Siêu mượt", width: 1920, height: 1080, refreshHz: 120),
        VirtualDisplayPreset(id: "uw2560", title: "2560 × 1080 UW", width: 2560, height: 1080, refreshHz: 60),
        VirtualDisplayPreset(id: "uw3440", title: "3440 × 1440 UW", width: 3440, height: 1440, refreshHz: 60)
    ]
}

/// Native macOS CGVirtualDisplay (Dummy Display) manager for remote desktop / GPU acceleration / headless use.
@MainActor
public final class VirtualDisplayManager: ObservableObject, SkyModule {
    public static let shared = VirtualDisplayManager()
    public let moduleID = "virtual_display"

    private enum Keys {
        static let presetID = "skymymac_vdisp_preset"
        static let hiDPI = "skymymac_vdisp_hidpi"
    }

    @Published public private(set) var isActive: Bool = false
    @Published public private(set) var virtualDisplayID: CGDirectDisplayID?
    @Published public private(set) var isRealDisplayDarkened: Bool = false
    @Published public private(set) var statusError: String?

    @Published public var selectedPreset: VirtualDisplayPreset {
        didSet {
            UserDefaults.standard.set(selectedPreset.id, forKey: Keys.presetID)
            if isActive {
                reapplySettings()
            }
        }
    }

    @Published public var isHiDPI: Bool {
        didSet {
            UserDefaults.standard.set(isHiDPI, forKey: Keys.hiDPI)
            if isActive {
                reapplySettings()
            }
        }
    }

    private var virtualDisplayObj: AnyObject?
    private var savedBuiltInBrightness: Double?

    private init() {
        let savedID = UserDefaults.standard.string(forKey: Keys.presetID) ?? "1080p"
        self.selectedPreset = VirtualDisplayPreset.allPresets.first(where: { $0.id == savedID }) ?? VirtualDisplayPreset.allPresets[0]
        if UserDefaults.standard.object(forKey: Keys.hiDPI) != nil {
            self.isHiDPI = UserDefaults.standard.bool(forKey: Keys.hiDPI)
        } else {
            self.isHiDPI = true
        }
    }

    public func start() {}

    public func stop() {
        restoreRealDisplayIfNeeded()
        destroyVirtualDisplay()
    }

    public func setEnabled(_ enabled: Bool) {
        if enabled {
            createOrUpdateVirtualDisplay()
        } else {
            restoreRealDisplayIfNeeded()
            destroyVirtualDisplay()
        }
    }

    public func toggleDarkenRealDisplay() {
        guard let builtIn = DisplayManager.shared.monitors.first(where: \.isBuiltIn), builtIn.isConnected else { return }
        if isRealDisplayDarkened {
            restoreRealDisplayIfNeeded()
        } else {
            savedBuiltInBrightness = builtIn.brightness
            DisplayManager.shared.setBrightness(0.0, for: builtIn.id)
            isRealDisplayDarkened = true
        }
    }

    private func restoreRealDisplayIfNeeded() {
        guard isRealDisplayDarkened else { return }
        if let builtIn = DisplayManager.shared.monitors.first(where: \.isBuiltIn), builtIn.isConnected {
            DisplayManager.shared.setBrightness(savedBuiltInBrightness ?? 0.65, for: builtIn.id)
        }
        savedBuiltInBrightness = nil
        isRealDisplayDarkened = false
    }

    private func createOrUpdateVirtualDisplay() {
        statusError = nil
        guard let descCls = NSClassFromString("CGVirtualDisplayDescriptor") as? NSObject.Type,
              let dispCls = NSClassFromString("CGVirtualDisplay") as? NSObject.Type else {
            statusError = tr("macOS hiện tại không hỗ trợ CGVirtualDisplay.", "CGVirtualDisplay is unavailable on this macOS.")
            return
        }

        let desc = descCls.init()
        desc.setValue("SkyMyMac Virtual", forKey: "name")
        desc.setValue(NSNumber(value: 3840), forKey: "maxPixelsWide")
        desc.setValue(NSNumber(value: 2160), forKey: "maxPixelsHigh")
        desc.setValue(NSValue(size: NSSize(width: 600, height: 340)), forKey: "sizeInMillimeters")
        desc.setValue(NSNumber(value: 0x534B), forKey: "vendorID")
        desc.setValue(NSNumber(value: 0x1337), forKey: "productID")
        desc.setValue(NSNumber(value: 0x0001), forKey: "serialNum")
        desc.setValue(DispatchQueue.main, forKey: "queue")

        let selAlloc = NSSelectorFromString("alloc")
        let selInitDesc = NSSelectorFromString("initWithDescriptor:")
        guard dispCls.responds(to: selAlloc), dispCls.instancesRespond(to: selInitDesc) else {
            statusError = tr("Không thể khởi tạo CGVirtualDisplay.", "Failed to initialize CGVirtualDisplay.")
            return
        }

        typealias AllocFn = @convention(c) (AnyClass, Selector) -> AnyObject
        let allocFn = unsafeBitCast(dispCls.method(for: selAlloc), to: AllocFn.self)
        let uninit = allocFn(dispCls, selAlloc)

        typealias InitFn = @convention(c) (AnyObject, Selector, AnyObject) -> AnyObject?
        let initFn = unsafeBitCast(dispCls.instanceMethod(for: selInitDesc), to: InitFn.self)
        guard let display = initFn(uninit, selInitDesc, desc) else {
            statusError = tr("Không thể tạo màn hình ảo.", "Could not create virtual display.")
            return
        }

        self.virtualDisplayObj = display
        if let did = (display as? NSObject)?.value(forKey: "displayID") as? UInt32 {
            self.virtualDisplayID = did
        }
        self.isActive = true
        reapplySettings()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            DisplayManager.shared.refreshDisplays()
        }
    }

    private func reapplySettings() {
        guard let display = virtualDisplayObj as? NSObject,
              let modeCls = NSClassFromString("CGVirtualDisplayMode") as? NSObject.Type,
              let settingsCls = NSClassFromString("CGVirtualDisplaySettings") as? NSObject.Type else { return }

        let selAlloc = NSSelectorFromString("alloc")
        let selInitMode = NSSelectorFromString("initWithWidth:height:refreshRate:")
        guard modeCls.responds(to: selAlloc), modeCls.instancesRespond(to: selInitMode) else { return }

        typealias AllocFn = @convention(c) (AnyClass, Selector) -> AnyObject
        let allocFn = unsafeBitCast(modeCls.method(for: selAlloc), to: AllocFn.self)
        typealias InitModeFn = @convention(c) (AnyObject, Selector, UInt, UInt, Double) -> AnyObject?
        let initModeFn = unsafeBitCast(modeCls.instanceMethod(for: selInitMode), to: InitModeFn.self)

        var modes: [AnyObject] = []
        if let primary = initModeFn(allocFn(modeCls, selAlloc), selInitMode, UInt(selectedPreset.width), UInt(selectedPreset.height), selectedPreset.refreshHz) {
            modes.append(primary)
        }
        // When HiDPI is enabled, register 2x backing mode as well
        if isHiDPI, selectedPreset.width <= 1920, selectedPreset.height <= 1200 {
            if let hi = initModeFn(allocFn(modeCls, selAlloc), selInitMode, UInt(selectedPreset.width * 2), UInt(selectedPreset.height * 2), selectedPreset.refreshHz) {
                modes.insert(hi, at: 0)
            }
        }

        let settings = settingsCls.init()
        settings.setValue(NSNumber(value: isHiDPI ? 1 : 0), forKey: "hiDPI")
        settings.setValue(modes as NSArray, forKey: "modes")

        let selApply = NSSelectorFromString("applySettings:")
        if display.responds(to: selApply) {
            typealias ApplyFn = @convention(c) (AnyObject, Selector, AnyObject) -> Bool
            let applyFn = unsafeBitCast(display.method(for: selApply), to: ApplyFn.self)
            _ = applyFn(display, selApply, settings)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            DisplayManager.shared.refreshDisplays()
        }
    }

    private func destroyVirtualDisplay() {
        virtualDisplayObj = nil
        virtualDisplayID = nil
        isActive = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            DisplayManager.shared.refreshDisplays()
        }
    }
}
