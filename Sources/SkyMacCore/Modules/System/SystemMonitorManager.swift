import Foundation
import AppKit
import IOKit
import Darwin
import Combine

@MainActor
public final class SystemMonitorManager: ObservableObject, SkyModule {
    public static let shared = SystemMonitorManager()
    public let moduleID = "system_monitor"

    private enum Keys {
        static let showCPURAM = "skymac_menubar_cpu_ram"
        static let showGPU = "skymac_menubar_gpu"
        static let compactMenuBar = "skymymac_menubar_compact"
    }

    private static let machHostPort: mach_port_t = mach_host_self()
    private static let hostPageSizeBytes: UInt64 = {
        var size: vm_size_t = 0
        if host_page_size(machHostPort, &size) == KERN_SUCCESS, size > 0 {
            return UInt64(size)
        }
        return UInt64(vm_kernel_page_size)
    }()

    @Published public var showCPURAMMenuBar: Bool {
        didSet {
            UserDefaults.standard.set(showCPURAMMenuBar, forKey: Keys.showCPURAM)
            syncPollingState()
        }
    }

    @Published public var showGPUMenuBar: Bool {
        didSet {
            UserDefaults.standard.set(showGPUMenuBar, forKey: Keys.showGPU)
            syncPollingState()
        }
    }

    @Published public var compactMenuBarMode: Bool {
        didSet {
            UserDefaults.standard.set(compactMenuBarMode, forKey: Keys.compactMenuBar)
            onStatsUpdate?()
        }
    }

    @Published public private(set) var cpuUsagePercent: Double = 0
    @Published public private(set) var ramUsagePercent: Double = 0
    @Published public private(set) var ramUsedGB: Double = 0
    @Published public private(set) var ramCachedGB: Double = 0
    @Published public private(set) var ramTotalGB: Double = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0
    @Published public private(set) var gpuUsagePercent: Double = 0
    @Published public private(set) var hasGPU: Bool = false
    @Published public private(set) var cpuHistory: [Double] = []
    @Published public private(set) var powerHistory: [Double] = []

    public var onStatsUpdate: (() -> Void)?

    private struct CoreTicks {
        let user: UInt32
        let sys: UInt32
        let idle: UInt32
        let nice: UInt32
    }

    private var prevCoreTicks: [CoreTicks]?
    private var pollTimer: Timer?
    private var isPopoverVisible = false

    private init() {
        self.showCPURAMMenuBar = UserDefaults.standard.bool(forKey: Keys.showCPURAM)
        self.showGPUMenuBar = UserDefaults.standard.bool(forKey: Keys.showGPU)
        self.compactMenuBarMode = UserDefaults.standard.object(forKey: Keys.compactMenuBar) as? Bool ?? true
        if let gpu = Self.readGPUUtilization() {
            self.hasGPU = true
            self.gpuUsagePercent = gpu
        }
    }

    public func start() {
        syncPollingState()
    }

    public func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    public func didWake(sleepDuration: TimeInterval) {
        prevCoreTicks = nil
    }

    public func setPopoverVisible(_ visible: Bool) {
        isPopoverVisible = visible
        syncPollingState()
    }

    public func formattedMenuBarSummary() -> String? {
        if compactMenuBarMode { return nil }
        var parts: [String] = []
        if showCPURAMMenuBar {
            parts.append("CPU \(Int(cpuUsagePercent.rounded()))% · RAM \(Int(ramUsagePercent.rounded()))%")
        }
        if showGPUMenuBar && hasGPU {
            parts.append("GPU \(Int(gpuUsagePercent.rounded()))%")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Renders a compact stacked CPU/RAM (and optional GPU) micro-icon badge for the Menu Bar.
    public func renderCompactMenuBarImage() -> NSImage? {
        guard compactMenuBarMode else { return nil }
        let showCR = showCPURAMMenuBar
        let showG = showGPUMenuBar && hasGPU
        guard showCR || showG else { return nil }

        let cpuVal = Int(cpuUsagePercent.rounded())
        let ramVal = Int(ramUsagePercent.rounded())
        let gpuVal = Int(gpuUsagePercent.rounded())

        let font = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.labelColor
        ]

        let cpuText = NSAttributedString(string: "\(cpuVal)%", attributes: attrs)
        let ramText = NSAttributedString(string: "\(ramVal)%", attributes: attrs)
        let gpuText = NSAttributedString(string: "G \(gpuVal)%", attributes: attrs)

        let crTextWidth = showCR ? max(cpuText.size().width, ramText.size().width) : 0
        let crBlockWidth = showCR ? (10 + 2 + crTextWidth) : 0
        let gpuBlockWidth = showG ? (gpuText.size().width + (showCR ? 6 : 0)) : 0
        let totalWidth = ceil(crBlockWidth + gpuBlockWidth)
        let height: CGFloat = 18

        let img = NSImage(size: NSSize(width: totalWidth, height: height), flipped: false) { _ in
            NSColor.labelColor.setStroke()
            NSColor.labelColor.setFill()

            if showCR {
                // Top row: micro CPU chip icon + percentage
                let cpuIconRect = NSRect(x: 1, y: 10, width: 7, height: 7)
                let cpuPath = NSBezierPath(roundedRect: cpuIconRect, xRadius: 1.4, yRadius: 1.4)
                cpuPath.lineWidth = 1.0
                cpuPath.stroke()
                NSBezierPath(rect: NSRect(x: 3, y: 12, width: 3, height: 3)).fill()
                cpuText.draw(at: NSPoint(x: 11, y: 8.5))

                // Bottom row: micro RAM module icon + percentage
                let ramIconRect = NSRect(x: 0.5, y: 1.5, width: 8, height: 5.5)
                let ramPath = NSBezierPath(roundedRect: ramIconRect, xRadius: 1.0, yRadius: 1.0)
                ramPath.lineWidth = 1.0
                ramPath.stroke()
                NSBezierPath(rect: NSRect(x: 2.2, y: 0.5, width: 1.2, height: 1.0)).fill()
                NSBezierPath(rect: NSRect(x: 4.5, y: 0.5, width: 1.2, height: 1.0)).fill()
                NSBezierPath(rect: NSRect(x: 6.8, y: 0.5, width: 1.2, height: 1.0)).fill()
                ramText.draw(at: NSPoint(x: 11, y: -0.5))
            }

            if showG {
                let gx = showCR ? (crBlockWidth + 5) : 1
                let gy: CGFloat = showCR ? 4.0 : 4.0
                gpuText.draw(at: NSPoint(x: gx, y: gy))
            }
            return true
        }
        img.isTemplate = true
        return img
    }

    public func refreshNow() {
        sampleMetrics()
    }

    private func syncPollingState() {
        let shouldPoll = showCPURAMMenuBar || showGPUMenuBar || isPopoverVisible
        guard shouldPoll else {
            pollTimer?.invalidate()
            pollTimer = nil
            prevCoreTicks = nil
            onStatsUpdate?()
            return
        }

        sampleMetrics()
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.sampleMetrics()
            }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func sampleMetrics() {
        if let cpu = readCPUUsage(), abs(cpuUsagePercent - cpu) >= 0.4 {
            cpuUsagePercent = cpu
        }
        let ram = Self.readRAMUsage()
        if abs(ramUsagePercent - ram.percent) >= 0.2 { ramUsagePercent = ram.percent }
        if abs(ramUsedGB - ram.usedGB) >= 0.05 { ramUsedGB = ram.usedGB }
        if abs(ramCachedGB - ram.cachedGB) >= 0.05 { ramCachedGB = ram.cachedGB }
        if let gpu = Self.readGPUUtilization() {
            if !hasGPU { hasGPU = true }
            if abs(gpuUsagePercent - gpu) >= 0.5 { gpuUsagePercent = gpu }
        }
        if isPopoverVisible {
            cpuHistory.append(cpuUsagePercent)
            if cpuHistory.count > 30 { cpuHistory.removeFirst(cpuHistory.count - 30) }
            let sysW = BatteryManager.shared.systemPowerWatts
            if sysW > 0 {
                powerHistory.append(sysW)
                if powerHistory.count > 30 { powerHistory.removeFirst(powerHistory.count - 30) }
            }
        }
        onStatsUpdate?()
    }

    private func readCPUUsage() -> Double? {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0
        let err = host_processor_info(
            Self.machHostPort,
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfo,
            &numCPUInfo
        )
        guard err == KERN_SUCCESS, let cpuInfo else { return nil }
        defer {
            let size = vm_size_t(numCPUInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: cpuInfo), size)
        }

        var current: [CoreTicks] = []
        let stride = Int(CPU_STATE_MAX)
        for i in 0..<Int(numCPUs) {
            let base = i * stride
            current.append(CoreTicks(
                user: UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_USER)]),
                sys: UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_SYSTEM)]),
                idle: UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_IDLE)]),
                nice: UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_NICE)])
            ))
        }

        defer { prevCoreTicks = current }
        guard let prev = prevCoreTicks, prev.count == current.count else { return nil }

        var totalUsed: Double = 0
        var totalAll: Double = 0
        for i in 0..<current.count {
            let du = Double(current[i].user &- prev[i].user)
            let ds = Double(current[i].sys &- prev[i].sys)
            let di = Double(current[i].idle &- prev[i].idle)
            let dn = Double(current[i].nice &- prev[i].nice)
            let used = du + ds + dn
            let all = used + di
            totalUsed += used
            totalAll += all
        }
        guard totalAll > 0 else { return 0 }
        return min(100, max(0, (totalUsed / totalAll) * 100.0))
    }

    private static func readRAMUsage() -> (percent: Double, usedGB: Double, cachedGB: Double) {
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(machHostPort, HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (0, 0, 0) }
        let totalBytes = Double(ProcessInfo.processInfo.physicalMemory)
        let page = Double(hostPageSizeBytes)
        let active = Double(vmStats.active_count) * page
        let wired = Double(vmStats.wire_count) * page
        let compressed = Double(vmStats.compressor_page_count) * page
        let cached = (Double(vmStats.external_page_count) + Double(vmStats.purgeable_count)) * page
        let used = active + wired + compressed
        let pct = min(100, max(0, (used / max(1, totalBytes)) * 100.0))
        return (pct, used / 1_073_741_824.0, cached / 1_073_741_824.0)
    }

    private static func readGPUUtilization() -> Double? {
        guard let matching = IOServiceMatching("IOAccelerator") else { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = props?.takeRetainedValue() as? [String: Any],
               let perf = dict["PerformanceStatistics"] as? [String: Any] {
                if let num = perf["Device Utilization %"] as? NSNumber { return num.doubleValue }
                if let num = perf["Renderer Utilization %"] as? NSNumber { return num.doubleValue }
                if let num = perf["Tiler Utilization %"] as? NSNumber { return num.doubleValue }
            }
        }
        return nil
    }
}
