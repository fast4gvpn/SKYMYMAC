import Foundation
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

    public func setPopoverVisible(_ visible: Bool) {
        isPopoverVisible = visible
        if visible {
            localIPAddress = Self.readLocalIPv4() ?? "—"
        }
        syncTimer()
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
        downloadBytesPerSec = Double(dRx) / dt
        uploadBytesPerSec = Double(dTx) / dt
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
                proc.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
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
