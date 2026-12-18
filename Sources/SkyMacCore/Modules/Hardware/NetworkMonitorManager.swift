import Foundation
import AppKit
import CoreWLAN
import Darwin
import Combine

/// Real-time Network Download/Upload speed & Local IP monitor using sysctl (zero shell spawns).
@MainActor
public final class NetworkMonitorManager: ObservableObject, SkyModule {
    public static let shared = NetworkMonitorManager()
    public let moduleID = "network_monitor"

    @Published public var showInMenuBar: Bool {
        didSet {
            UserDefaults.standard.set(showInMenuBar, forKey: "skymymac_menubar_network")
            syncTimer()
        }
    }

    @Published public private(set) var downloadBytesPerSec: Double = 0
    @Published public private(set) var uploadBytesPerSec: Double = 0
    @Published public private(set) var localIPAddress: String = "—"
    @Published public private(set) var isTestingSpeed: Bool = false
    @Published public private(set) var lastDownloadMbps: Double?
    @Published public private(set) var lastUploadMbps: Double?
    @Published public private(set) var lastPingMs: Double?
    @Published public private(set) var speedTestError: String?
    @Published public private(set) var wifiSSID: String?
    @Published public private(set) var revealedWifiPassword: String?
    @Published public private(set) var wifiPasswordError: String?
    @Published public private(set) var isLoadingWifiPassword: Bool = false

    public var onStatsUpdate: (() -> Void)?

    private var timer: Timer?
    private var isPopoverVisible = false
    private var prevSample: (rx: UInt64, tx: UInt64, date: Date)?

    private init() {
        self.showInMenuBar = UserDefaults.standard.bool(forKey: "skymymac_menubar_network")
        self.localIPAddress = Self.readLocalIPv4() ?? "—"
    }

    public func start() {
        syncTimer()
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        prevSample = nil
    }

    public func didWake(sleepDuration: TimeInterval) {
        prevSample = nil
        localIPAddress = Self.readLocalIPv4() ?? "—"
        if isPopoverVisible { refreshWifiSSID() }
    }

    public func setPopoverVisible(_ visible: Bool) {
        isPopoverVisible = visible
        if visible {
            localIPAddress = Self.readLocalIPv4() ?? "—"
            refreshWifiSSID()
        } else {
            revealedWifiPassword = nil
            wifiPasswordError = nil
        }
        syncTimer()
    }

    public func refreshWifiSSID() {
        DispatchQueue.global(qos: .utility).async {
            let ssid = Self.detectCurrentWifiSSID()
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.wifiSSID != ssid {
                    self.revealedWifiPassword = nil
                    self.wifiPasswordError = nil
                }
                self.wifiSSID = ssid
            }
        }
    }

    public func fetchWifiPassword(reveal: Bool) {
        if reveal, revealedWifiPassword != nil {
            revealedWifiPassword = nil
            return
        }
        guard !isLoadingWifiPassword else { return }
        isLoadingWifiPassword = true
        wifiPasswordError = nil

        let currentSSID = wifiSSID
        DispatchQueue.global(qos: .userInitiated).async {
            guard let ssid = currentSSID ?? Self.detectCurrentWifiSSID(), !ssid.isEmpty else {
                Task { @MainActor [weak self] in
                    self?.isLoadingWifiPassword = false
                    self?.wifiSSID = nil
                    self?.wifiPasswordError = tr("Chưa kết nối mạng Wi-Fi nào.", "Not connected to any Wi-Fi network.")
                }
                return
            }

            let res = Self.readWifiPasswordFromKeychain(ssid: ssid)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isLoadingWifiPassword = false
                self.wifiSSID = ssid
                switch res {
                case .success(let password):
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(password, forType: .string)
                    if reveal {
                        self.revealedWifiPassword = password
                    }
                    self.wifiPasswordError = nil
                    HUDToastManager.shared.show(
                        icon: "wifi",
                        title: tr("Đã copy mật khẩu Wi-Fi \"\(ssid)\"", "Copied password for \"\(ssid)\""),
                        tint: Tone.good
                    )
                case .canceled:
                    break
                case .notFound:
                    self.wifiPasswordError = tr(
                        "Không thấy mật khẩu trong Keychain (Wi-Fi mở hoặc mạng doanh nghiệp).",
                        "No password found in Keychain (open or enterprise Wi-Fi)."
                    )
                case .failure(let msg):
                    self.wifiPasswordError = msg.isEmpty
                        ? tr("Không đọc được mật khẩu Wi-Fi từ Keychain.", "Could not read Wi-Fi password from Keychain.")
                        : msg
                }
            }
        }
    }

    private enum WifiKeychainResult {
        case success(String)
        case notFound
        case canceled
        case failure(String)
    }

    private nonisolated static func readWifiPasswordFromKeychain(ssid: String) -> WifiKeychainResult {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        proc.arguments = ["find-generic-password", "-D", "AirPort network password", "-a", ssid, "-w"]
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        do {
            try proc.run()
        } catch {
            return .failure(error.localizedDescription)
        }
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        let out = String(data: outData, encoding: .utf8)?
            .trimmingCharacters(in: .newlines) ?? ""
        let err = String(data: errData, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if proc.terminationStatus == 0 {
            return out.isEmpty ? .notFound : .success(out)
        }
        if proc.terminationStatus == 44 {
            return .notFound
        }
        let lowerErr = err.lowercased()
        if proc.terminationStatus == 128 || lowerErr.contains("canceled") || lowerErr.contains("user interaction is not allowed") {
            return .canceled
        }
        return .failure(err)
    }

    public nonisolated static func detectCurrentWifiSSID() -> String? {
        if let cwSSID = CWWiFiClient.shared().interface()?.ssid()?.trimmingCharacters(in: .whitespacesAndNewlines),
           !cwSSID.isEmpty,
           cwSSID != "<redacted>" {
            return cwSSID
        }

        let iface = detectWifiInterfaceName() ?? "en0"

        // ipconfig getsummary works on macOS 14/15 without Location Services permission
        let ipProc = Process()
        ipProc.executableURL = URL(fileURLWithPath: "/usr/sbin/ipconfig")
        ipProc.arguments = ["getsummary", iface]
        let ipPipe = Pipe()
        ipProc.standardOutput = ipPipe
        ipProc.standardError = FileHandle.nullDevice
        if (try? ipProc.run()) != nil {
            let ipData = ipPipe.fileHandleForReading.readDataToEndOfFile()
            ipProc.waitUntilExit()
            let out = String(data: ipData, encoding: .utf8) ?? ""
            for line in out.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("SSID : ") {
                    let val = String(trimmed.dropFirst("SSID : ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !val.isEmpty && val != "<redacted>" {
                        return val
                    }
                }
            }
        }

        // Fallback to networksetup -getairportnetwork
        let nsProc = Process()
        nsProc.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
        nsProc.arguments = ["-getairportnetwork", iface]
        let nsPipe = Pipe()
        nsProc.standardOutput = nsPipe
        nsProc.standardError = FileHandle.nullDevice
        if (try? nsProc.run()) != nil {
            let nsData = nsPipe.fileHandleForReading.readDataToEndOfFile()
            nsProc.waitUntilExit()
            let out = String(data: nsData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if let range = out.range(of: "Current Wi-Fi Network: ") {
                let val = String(out[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !val.isEmpty && val != "<redacted>" {
                    return val
                }
            }
        }
        // Fallback 3 (macOS 15+ without Location Services): check if Wi-Fi interface is active,
        // then read the #1 most-recently-connected network from `networksetup -listpreferredwirelessnetworks`
        if isWifiInterfaceActive(iface), let preferred = firstPreferredWirelessNetwork(iface: iface) {
            return preferred
        }
        return nil
    }

    private nonisolated static func isWifiInterfaceActive(_ iface: String) -> Bool {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/sbin/ifconfig")
        proc.arguments = [iface]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        guard (try? proc.run()) != nil else { return false }
        let outData = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        let out = String(data: outData, encoding: .utf8) ?? ""
        return out.contains("status: active")
    }

    private nonisolated static func firstPreferredWirelessNetwork(iface: String) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
        proc.arguments = ["-listpreferredwirelessnetworks", iface]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        guard (try? proc.run()) != nil else { return nil }
        let outData = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        let out = String(data: outData, encoding: .utf8) ?? ""
        for line in out.split(whereSeparator: \.isNewline) {
            let raw = String(line)
            if raw.hasPrefix("\t") || raw.hasPrefix("    ") {
                let ssid = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !ssid.isEmpty && ssid != "<redacted>" {
                    return ssid
                }
            }
        }
        return nil
    }

    private nonisolated static func detectWifiInterfaceName() -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
        proc.arguments = ["-listallhardwareports"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        guard (try? proc.run()) != nil else { return nil }
        let outData = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        let out = String(data: outData, encoding: .utf8) ?? ""
        var sawWifi = false
        for line in out.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.contains("Hardware Port: Wi-Fi") || trimmed.contains("Hardware Port: AirPort") {
                sawWifi = true
            } else if sawWifi && trimmed.hasPrefix("Device: ") {
                return String(trimmed.dropFirst("Device: ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            } else if trimmed.hasPrefix("Hardware Port:") {
                sawWifi = false
            }
        }
        return nil
    }

    public func formattedMenuBarSummary() -> String? {
        guard showInMenuBar else { return nil }
        return "↓\(Self.formatRate(downloadBytesPerSec)) ↑\(Self.formatRate(uploadBytesPerSec))"
    }

    public nonisolated static func formatRate(_ bytesPerSec: Double) -> String {
        if bytesPerSec >= 1_048_576 {
            return String(format: "%.1fM", bytesPerSec / 1_048_576.0)
        } else if bytesPerSec >= 1024 {
            return String(format: "%.0fK", bytesPerSec / 1024.0)
        } else {
            return "0K"
        }
    }

    private func syncTimer() {
        let needsPoll = showInMenuBar || isPopoverVisible
        guard needsPoll else {
            timer?.invalidate()
            timer = nil
            prevSample = nil
            downloadBytesPerSec = 0
            uploadBytesPerSec = 0
            onStatsUpdate?()
            return
        }
        sample()
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.sample()
            }
        }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func sample() {
        let now = Date()
        let counts = Self.readInterfaceBytes()
        defer { prevSample = (counts.rx, counts.tx, now) }
        guard let prev = prevSample else { return }
        let dt = max(0.25, now.timeIntervalSince(prev.date))
        let dRx = counts.rx >= prev.rx ? counts.rx - prev.rx : 0
        let dTx = counts.tx >= prev.tx ? counts.tx - prev.tx : 0
        let nextDl = Double(dRx) / dt
        let nextUl = Double(dTx) / dt
        if abs(downloadBytesPerSec - nextDl) >= 512 || (nextDl == 0 && downloadBytesPerSec != 0) {
            downloadBytesPerSec = nextDl
        }
        if abs(uploadBytesPerSec - nextUl) >= 512 || (nextUl == 0 && uploadBytesPerSec != 0) {
            uploadBytesPerSec = nextUl
        }
        onStatsUpdate?()
    }

    /// Runs macOS native `networkQuality` speed test (5s sequential) in the background.
    public func runSpeedTest() {
        guard !isTestingSpeed else { return }
        isTestingSpeed = true
        speedTestError = nil

        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/networkQuality")
            proc.arguments = ["-c", "-s", "-M", "5"]
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = FileHandle.nullDevice

            do {
                try proc.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                guard proc.terminationStatus == 0,
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    Task { @MainActor [weak self] in
                        self?.isTestingSpeed = false
                        self?.speedTestError = tr("Không đo được tốc độ mạng.", "Speed test failed.")
                    }
                    return
                }
                let dlBps = obj["dl_throughput"] as? Double ?? 0
                let ulBps = obj["ul_throughput"] as? Double ?? 0
                let rtt = obj["base_rtt"] as? Double
                Task { @MainActor [weak self] in
                    self?.isTestingSpeed = false
                    self?.lastDownloadMbps = dlBps / 1_000_000.0
                    self?.lastUploadMbps = ulBps / 1_000_000.0
                    self?.lastPingMs = rtt
                }
            } catch {
                Task { @MainActor [weak self] in
                    self?.isTestingSpeed = false
                    self?.speedTestError = error.localizedDescription
                }
            }
        }
    }

    private static func readInterfaceBytes() -> (rx: UInt64, tx: UInt64) {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len: size_t = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &len, nil, 0) == 0, len > 0 else { return (0, 0) }
        var buffer = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, UInt32(mib.count), &buffer, &len, nil, 0) == 0 else { return (0, 0) }

        var totalRx: UInt64 = 0
        var totalTx: UInt64 = 0
        var offset = 0

        buffer.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            while offset + MemoryLayout<if_msghdr>.size <= len {
                let hdr = base.advanced(by: offset).assumingMemoryBound(to: if_msghdr.self).pointee
                guard hdr.ifm_msglen > 0 else { break }
                if Int32(hdr.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= len {
                    let hdr2 = base.advanced(by: offset).assumingMemoryBound(to: if_msghdr2.self).pointee
                    let flags = Int32(hdr2.ifm_flags)
                    let isLoopback = (flags & IFF_LOOPBACK) != 0
                    let isUp = (flags & IFF_UP) != 0
                    if isUp && !isLoopback {
                        totalRx &+= hdr2.ifm_data.ifi_ibytes
                        totalTx &+= hdr2.ifm_data.ifi_obytes
                    }
                }
                offset += Int(hdr.ifm_msglen)
            }
        }
        return (totalRx, totalTx)
    }

    private static func readLocalIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & (IFF_UP | IFF_RUNNING)) == (IFF_UP | IFF_RUNNING)
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            if isUp && !isLoopback, let addr = current.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: hostname)
                    if !ip.hasPrefix("169.254.") { return ip }
                }
            }
            ptr = current.pointee.ifa_next
        }
        return nil
    }
}
