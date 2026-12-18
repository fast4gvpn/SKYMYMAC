import Foundation
import IOKit
import IOBluetooth
import Combine

public struct BluetoothBatteryDevice: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case mouse
        case keyboard
        case trackpad
        case headphones
        case gamepad
        case accessory

        public var icon: String {
            switch self {
            case .mouse: return "computermouse.fill"
            case .keyboard: return "keyboard.fill"
            case .trackpad: return "rectangle.and.hand.point.up.left.filled"
            case .headphones: return "airpodspro"
            case .gamepad: return "gamecontroller.fill"
            case .accessory: return "battery.75"
            }
        }
    }

    public let id: String
    public let name: String
    public let batteryPercent: Int
    public let kind: Kind
    public let subtitle: String?

    public init(id: String, name: String, batteryPercent: Int, kind: Kind, subtitle: String? = nil) {
        self.id = id
        self.name = name
        self.batteryPercent = max(0, min(100, batteryPercent))
        self.kind = kind
        self.subtitle = subtitle
    }

    public var isLowBattery: Bool { batteryPercent <= 15 }
}

/// Reads real-time battery percentages for Bluetooth mice, keyboards, trackpads, gamepads (via IOKit HID registry)
/// and AirPods (via AirPodsManager), and alerts Dynamic Island when any accessory drops below the low-battery threshold.
@MainActor
public final class BluetoothBatteryManager: ObservableObject, SkyModule {
    public static let shared = BluetoothBatteryManager()
    public let moduleID = "bluetooth_battery"

    @Published public private(set) var devices: [BluetoothBatteryDevice] = []
    @Published public var lowBatteryAlertEnabled: Bool {
        didSet {
            UserDefaults.standard.set(lowBatteryAlertEnabled, forKey: "skymymac_bt_low_alert")
        }
    }
    @Published public var lowBatteryThreshold: Int {
        didSet {
            UserDefaults.standard.set(lowBatteryThreshold, forKey: "skymymac_bt_low_threshold")
        }
    }

    private var timer: Timer?
    private var alertedDeviceIDs: Set<String> = []

    private init() {
        if UserDefaults.standard.object(forKey: "skymymac_bt_low_alert") != nil {
            self.lowBatteryAlertEnabled = UserDefaults.standard.bool(forKey: "skymymac_bt_low_alert")
        } else {
            self.lowBatteryAlertEnabled = true
        }
        let saved = UserDefaults.standard.integer(forKey: "skymymac_bt_low_threshold")
        self.lowBatteryThreshold = saved > 0 ? max(5, min(30, saved)) : 15
    }

    public func start() {
        refresh()
        timer?.invalidate()
        let t = Timer(timeInterval: 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    public func refresh() {
        let airpods = AirPodsManager.shared
        let apSnapshot: BluetoothBatteryDevice? = {
            guard airpods.hasConnectedAirPods else { return nil }
            let vals = [airpods.leftBattery, airpods.rightBattery].compactMap { $0 }
            guard let minVal = vals.min() else { return nil }
            let sub = [
                airpods.leftBattery.map { "L \($0)%" },
                airpods.rightBattery.map { "R \($0)%" },
                airpods.caseBattery.map { "Hộp \($0)%" }
            ].compactMap { $0 }.joined(separator: " • ")
            let name = airpods.deviceName.isEmpty ? "AirPods" : airpods.deviceName
            return BluetoothBatteryDevice(
                id: "airpods_\(name)",
                name: name,
                batteryPercent: minVal,
                kind: .headphones,
                subtitle: sub.isEmpty ? nil : sub
            )
        }()

        DispatchQueue.global(qos: .utility).async {
            var found = Self.queryIOKitBatteryDevices()
            if let ap = apSnapshot, !found.contains(where: { $0.name.lowercased() == ap.name.lowercased() }) {
                found.insert(ap, at: 0)
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.devices != found {
                    self.devices = found
                }
                self.checkLowBatteryAlerts(found)
            }
        }
    }

    private func checkLowBatteryAlerts(_ list: [BluetoothBatteryDevice]) {
        guard lowBatteryAlertEnabled else { return }
        let threshold = lowBatteryThreshold
        for dev in list {
            if dev.batteryPercent <= threshold {
                if !alertedDeviceIDs.contains(dev.id) {
                    alertedDeviceIDs.insert(dev.id)
                    DynamicIslandManager.shared.showBanner(IslandBannerEvent(
                        icon: dev.kind.icon,
                        title: tr("\(dev.name) pin yếu (\(dev.batteryPercent)%)", "\(dev.name) low battery (\(dev.batteryPercent)%)"),
                        subtitle: tr("Hãy cắm sạc phụ kiện để tránh mất kết nối", "Plug in soon to avoid disconnect"),
                        tintName: "orange"
                    ), duration: 6.0)
                }
            } else if dev.batteryPercent >= threshold + 8 {
                // Re-arm alert once charged back above threshold + hysteresis
                alertedDeviceIDs.remove(dev.id)
            }
        }
    }

    public nonisolated static func classifyDeviceKind(name: String) -> BluetoothBatteryDevice.Kind {
        let lower = name.lowercased()
        if lower.contains("trackpad") { return .trackpad }
        if lower.contains("keyboard") || lower.contains("keychron") || lower.contains("nuphy")
            || lower.contains("mx keys") || lower.contains("k380") || lower.contains("k780")
            || lower.contains("hhkb") || lower.contains("magic key") {
            return .keyboard
        }
        if lower.contains("airpods") || lower.contains("beats") || lower.contains("headphone")
            || lower.contains("sony wh") || lower.contains("sony wf") || lower.contains("earbud")
            || lower.contains("bose") || lower.contains("sennheiser") {
            return .headphones
        }
        if lower.contains("xbox") || lower.contains("dualsense") || lower.contains("dualshock") || lower.contains("controller") {
            return .gamepad
        }
        if lower.contains("mouse") || lower.contains("mx master") || lower.contains("mx anywhere")
            || lower.contains("mx vertical") || lower.contains("mx ergo") || lower.contains("lift")
            || lower.contains("pebble") || lower.contains("g pro") || lower.contains("g305")
            || lower.contains("g502") || lower.contains("m720") || lower.contains("m650") {
            return .mouse
        }
        return .accessory
    }

    /// Scans IOKit registry for all HID / AppleDeviceManagementHIDEventService entries reporting `BatteryPercent`.
    public nonisolated static func queryIOKitBatteryDevices() -> [BluetoothBatteryDevice] {
        var result: [BluetoothBatteryDevice] = []
        var seenNames = Set<String>()

        let serviceClasses = ["AppleDeviceManagementHIDEventService", "IOHIDDevice"]
        for serviceClass in serviceClasses {
            guard let matching = IOServiceMatching(serviceClass) else { continue }
            var iter: io_iterator_t = 0
            let kr = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iter)
            guard kr == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(iter) }

            var entry = IOIteratorNext(iter)
            while entry != 0 {
                defer {
                    IOObjectRelease(entry)
                    entry = IOIteratorNext(iter)
                }

                var propsRef: Unmanaged<CFMutableDictionary>?
                guard IORegistryEntryCreateCFProperties(entry, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                      let dict = propsRef?.takeRetainedValue() as? [String: Any] else { continue }

                guard let pctNum = dict["BatteryPercent"] as? NSNumber else { continue }
                let pct = pctNum.intValue
                guard pct >= 0 && pct <= 100 else { continue }

                let rawName = (dict["Product"] as? String)
                    ?? (dict["DeviceName"] as? String)
                    ?? (dict["BluetoothName"] as? String)
                    ?? ""
                let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }
                // Skip built-in MacBook internal keyboard/trackpad if mistakenly reporting
                let lower = name.lowercased()
                if lower.contains("apple internal") { continue }

                let key = lower
                if seenNames.contains(key) { continue }
                seenNames.insert(key)

                let addr = (dict["DeviceAddress"] as? String) ?? key
                result.append(BluetoothBatteryDevice(
                    id: addr,
                    name: name,
                    batteryPercent: pct,
                    kind: classifyDeviceKind(name: name)
                ))
            }
        }
        return result.sorted { $0.batteryPercent < $1.batteryPercent }
    }
}
