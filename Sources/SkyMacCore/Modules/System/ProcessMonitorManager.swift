import Foundation
import AppKit
import IOKit
import Darwin
import Combine

public struct RunningProcessItem: Identifiable, Equatable {
    public let id: pid_t
    public let name: String
    public let bundleID: String
    public let isSelf: Bool
    public let memoryMB: Double
    public let cacheMB: Double
    public let cacheURLs: [URL]
    public let cpuPercent: Double
    public let gpuPercent: Double
    public let powerWatts: Double
    public let energyScore: Double
    public let icon: NSImage?

    public static func == (lhs: RunningProcessItem, rhs: RunningProcessItem) -> Bool {
        lhs.id == rhs.id &&
        Int(lhs.memoryMB) == Int(rhs.memoryMB) &&
        Int(lhs.cacheMB * 10) == Int(rhs.cacheMB * 10) &&
        Int(lhs.cpuPercent * 10) == Int(rhs.cpuPercent * 10) &&
        Int(lhs.gpuPercent * 10) == Int(rhs.gpuPercent * 10) &&
        Int(lhs.powerWatts * 10) == Int(rhs.powerWatts * 10)
    }
}

/// Lightweight Task, Cache, GPU & Energy Monitor for macOS apps (zero shell spawns).
@MainActor
public final class ProcessMonitorManager: ObservableObject, SkyModule {
    public static let shared = ProcessMonitorManager()
    public let moduleID = "process_monitor"

    public enum SortOrder: String, CaseIterable, Identifiable {
        case memory
        case cache
        case cpu
        case gpu
        case power
        public var id: String { rawValue }
    }

    @Published public private(set) var processes: [RunningProcessItem] = []
    @Published public private(set) var totalAppCacheMB: Double = 0
    @Published public var sortOrder: SortOrder = .memory {
        didSet { sortCurrentProcesses() }
    }

    /// Top power-consuming apps for AlDente-style "Using Significant Energy" badge.
    public var significantEnergyApps: [RunningProcessItem] {
        processes
            .filter { !$0.isSelf && ($0.energyScore >= 5.0 || $0.powerWatts >= 1.2) }
            .sorted { $0.energyScore > $1.energyScore }
            .prefix(3)
            .map { $0 }
    }

    private var timer: Timer?
    private var isPopoverVisible = false
    private var isTaskViewActive = false
    private var isRefreshing = false
    private var prevStats: [pid_t: (cpuNS: UInt64, gpuNS: UInt64, diskBytes: UInt64, wakeups: UInt64, time: Date)] = [:]

    private struct CachedDiskUsage {
        let mb: Double
        let urls: [URL]
        let measuredAt: Date
    }
    private var cacheStats: [String: CachedDiskUsage] = [:]
    private var scanningKeys: Set<String> = []

    private init() {}

    public func start() {}
    public func stop() {
        timer?.invalidate()
        timer = nil
        prevStats.removeAll()
    }

    public func setPopoverVisible(_ visible: Bool) {
        isPopoverVisible = visible
        syncTimer()
    }

    public func setTaskViewActive(_ active: Bool) {
        isTaskViewActive = active
        syncTimer()
    }

    public func quitApp(pid: pid_t, force: Bool = false) {
        guard pid != ProcessInfo.processInfo.processIdentifier,
              let app = NSRunningApplication(processIdentifier: pid) else { return }
        if force {
            app.forceTerminate()
        } else {
            app.terminate()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.refreshNow()
        }
    }

    public func clearCache(for item: RunningProcessItem) {
        let urls = item.cacheURLs
        let cacheKey = Self.cacheKey(bundleID: item.bundleID, name: item.name)
        guard !urls.isEmpty else { return }

        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let homeCaches = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches").path
            let homeContainers = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Containers").path

            for dirURL in urls {
                let path = dirURL.path
                guard path.hasPrefix(homeCaches) || path.hasPrefix(homeContainers) else { continue }
                guard let children = try? fm.contentsOfDirectory(
                    at: dirURL,
                    includingPropertiesForKeys: nil,
                    options: []
                ) else { continue }
                for child in children {
                    try? fm.removeItem(at: child)
                }
            }

            let remeasured = Self.measureCacheDirectories(urls)
            Task { @MainActor [weak self] in
                self?.cacheStats[cacheKey] = CachedDiskUsage(mb: remeasured, urls: urls, measuredAt: Date())
                self?.refreshNow()
            }
        }
    }

    public func refreshNow() {
        guard !isRefreshing else { return }
        isRefreshing = true

        let now = Date()
        let selfPID = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter {
            ($0.activationPolicy == .regular || $0.processIdentifier == selfPID) && !$0.isTerminated
        }
        struct AppSnapshot: Sendable {
            let pid: pid_t
            let name: String
            let bundleID: String
            let bundleURL: URL?
            let isSelf: Bool
        }
        let appSnapshots: [AppSnapshot] = apps.map { app in
            let isSelf = (app.processIdentifier == selfPID)
            return AppSnapshot(
                pid: app.processIdentifier,
                name: app.localizedName ?? (isSelf ? "SkyMyMac" : "App"),
                bundleID: app.bundleIdentifier ?? (isSelf ? "com.opensource.skymymac" : ""),
                bundleURL: app.bundleURL,
                isSelf: isSelf
            )
        }
        let sysWatts = max(4.0, BatteryManager.shared.systemPowerWatts > 0 ? BatteryManager.shared.systemPowerWatts : 18.0)
        let prevSnapshot = prevStats

        DispatchQueue.global(qos: .utility).async {
            let appPIDSet = Set(appSnapshots.map(\.pid))
            let pidOwnerMap = Self.buildOwnerPIDMap(for: appPIDSet)
            let rawGPUByPID = Self.readGPUNanosecondsByPID()
            var rolledGPUByApp: [pid_t: UInt64] = [:]
            for (pid, ns) in rawGPUByPID {
                let owner = pidOwnerMap[pid] ?? pid
                if appPIDSet.contains(owner) {
                    rolledGPUByApp[owner, default: 0] &+= ns
                }
            }
            var childrenByOwner: [pid_t: [pid_t]] = [:]
            for (pid, owner) in pidOwnerMap where pid != owner {
                childrenByOwner[owner, default: []].append(pid)
            }

            struct WorkerSample: Sendable {
                let pid: pid_t
                let name: String
                let bundleID: String
                let isSelf: Bool
                let cacheKey: String
                let candidateURLs: [URL]
                let memMB: Double
                let cpuPct: Double
                let gpuPct: Double
                let energyScore: Double
                let nextStat: (cpuNS: UInt64, gpuNS: UInt64, diskBytes: UInt64, wakeups: UInt64, time: Date)
            }

            var samples: [WorkerSample] = []
            var totalEnergyScore = 0.0

            for app in appSnapshots {
                let pid = app.pid
                var mainInfo = rusage_info_v4()
                let ok = withUnsafeMutablePointer(to: &mainInfo) { ptr in
                    ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rPtr in
                        proc_pid_rusage(pid, RUSAGE_INFO_V4, rPtr)
                    }
                }
                guard ok == 0 else { continue }

                var totalMemBytes = mainInfo.ri_phys_footprint
                var totalCPUNS = mainInfo.ri_user_time &+ mainInfo.ri_system_time
                var totalDiskBytes = mainInfo.ri_diskio_bytesread &+ mainInfo.ri_diskio_byteswritten
                var totalWakeups = mainInfo.ri_interrupt_wkups &+ mainInfo.ri_pkg_idle_wkups

                for childPID in childrenByOwner[pid] ?? [] {
                    var cInfo = rusage_info_v4()
                    let cOK = withUnsafeMutablePointer(to: &cInfo) { ptr in
                        ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rPtr in
                            proc_pid_rusage(childPID, RUSAGE_INFO_V4, rPtr)
                        }
                    }
                    if cOK == 0 {
                        totalMemBytes &+= cInfo.ri_phys_footprint
                        totalCPUNS &+= (cInfo.ri_user_time &+ cInfo.ri_system_time)
                        totalDiskBytes &+= (cInfo.ri_diskio_bytesread &+ cInfo.ri_diskio_byteswritten)
                        totalWakeups &+= (cInfo.ri_interrupt_wkups &+ cInfo.ri_pkg_idle_wkups)
                    }
                }

                let memMB = Double(totalMemBytes) / (1024 * 1024)
                let gpuNS = rolledGPUByApp[pid] ?? 0
                var cpuPct = 0.0
                var gpuPct = 0.0
                var diskMBps = 0.0
                var wakeupsPerSec = 0.0

                if let prev = prevSnapshot[pid] {
                    let dtSec = now.timeIntervalSince(prev.time)
                    let dtNS = dtSec * 1_000_000_000.0
                    if dtSec > 0.05 {
                        if totalCPUNS >= prev.cpuNS {
                            cpuPct = min(1200.0, Double(totalCPUNS - prev.cpuNS) / dtNS * 100.0)
                        }
                        if gpuNS >= prev.gpuNS {
                            gpuPct = min(100.0, Double(gpuNS - prev.gpuNS) / dtNS * 100.0)
                        }
                        if totalDiskBytes >= prev.diskBytes {
                            diskMBps = Double(totalDiskBytes - prev.diskBytes) / (1024 * 1024) / dtSec
                        }
                        if totalWakeups >= prev.wakeups {
                            wakeupsPerSec = Double(totalWakeups - prev.wakeups) / dtSec
                        }
                    }
                }

                let energyScore = cpuPct + (gpuPct * 1.4) + (diskMBps * 1.5) + min(15.0, wakeupsPerSec * 0.02)
                totalEnergyScore += energyScore
                let cKey = Self.cacheKey(bundleID: app.bundleID, name: app.name)
                let candidateURLs = Self.candidateCacheURLs(bundleID: app.bundleID, appName: app.name, bundleURL: app.bundleURL)

                samples.append(WorkerSample(
                    pid: pid,
                    name: app.name,
                    bundleID: app.bundleID,
                    isSelf: app.isSelf,
                    cacheKey: cKey,
                    candidateURLs: candidateURLs,
                    memMB: memMB,
                    cpuPct: cpuPct,
                    gpuPct: gpuPct,
                    energyScore: energyScore,
                    nextStat: (totalCPUNS, gpuNS, totalDiskBytes, totalWakeups, now)
                ))
            }

            let finalSamples = samples
            let finalTotalEnergy = totalEnergyScore
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isRefreshing = false
                let activePowerBudget = max(0, sysWatts - 5.5)
                let scoreDenom = max(100.0, finalTotalEnergy)
                var activePIDs = Set<pid_t>()
                var activeCacheKeys = Set<String>()
                var nextList: [RunningProcessItem] = []

                for s in finalSamples {
                    activePIDs.insert(s.pid)
                    activeCacheKeys.insert(s.cacheKey)
                    self.prevStats[s.pid] = s.nextStat
                    self.scheduleCacheScanIfNeeded(key: s.cacheKey, urls: s.candidateURLs)
                    let cachedEntry = self.cacheStats[s.cacheKey]
                    let estWatts = activePowerBudget * (s.energyScore / scoreDenom)
                    nextList.append(RunningProcessItem(
                        id: s.pid,
                        name: s.name,
                        bundleID: s.bundleID,
                        isSelf: s.isSelf,
                        memoryMB: s.memMB,
                        cacheMB: cachedEntry?.mb ?? 0,
                        cacheURLs: cachedEntry?.urls ?? s.candidateURLs,
                        cpuPercent: s.cpuPct,
                        gpuPercent: s.gpuPct,
                        powerWatts: estWatts,
                        energyScore: s.energyScore,
                        icon: NSRunningApplication(processIdentifier: s.pid)?.icon
                    ))
                }

                self.prevStats = self.prevStats.filter { activePIDs.contains($0.key) }
                // Prune stale cacheStats entries (> 5 minutes and not running)
                self.cacheStats = self.cacheStats.filter { key, entry in
                    activeCacheKeys.contains(key) || now.timeIntervalSince(entry.measuredAt) < 300
                }
                self.processes = nextList
                self.totalAppCacheMB = nextList.reduce(0) { $0 + $1.cacheMB }
                self.sortCurrentProcesses()
            }
        }
    }

    private func sortCurrentProcesses() {
        switch sortOrder {
        case .memory:
            processes.sort { $0.memoryMB > $1.memoryMB }
        case .cache:
            processes.sort { $0.cacheMB > $1.cacheMB }
        case .cpu:
            processes.sort { $0.cpuPercent > $1.cpuPercent }
        case .gpu:
            processes.sort { $0.gpuPercent > $1.gpuPercent }
        case .power:
            processes.sort { $0.energyScore > $1.energyScore }
        }
    }

    private func syncTimer() {
        let interval = isTaskViewActive ? 2.0 : 2.5
        guard isPopoverVisible else {
            timer?.invalidate()
            timer = nil
            return
        }
        refreshNow()
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshNow()
            }
        }
        t.tolerance = 0.4
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: - Cache Size Helpers

    private nonisolated static func cacheKey(bundleID: String, name: String) -> String {
        bundleID.isEmpty ? name.lowercased() : bundleID.lowercased()
    }

    private nonisolated static func candidateCacheURLs(bundleID: String, appName: String, bundleURL: URL?) -> [URL] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        var candidates: [URL] = []

        if !bundleID.isEmpty {
            candidates.append(home.appendingPathComponent("Library/Caches/\(bundleID)"))
            candidates.append(home.appendingPathComponent("Library/Containers/\(bundleID)/Data/Library/Caches"))
        }
        if let bundleName = bundleURL?.deletingPathExtension().lastPathComponent, !bundleName.isEmpty {
            candidates.append(home.appendingPathComponent("Library/Caches/\(bundleName)"))
        }
        if !appName.isEmpty {
            candidates.append(home.appendingPathComponent("Library/Caches/\(appName)"))
        }

        var seen = Set<String>()
        var existing: [URL] = []
        for url in candidates {
            let std = url.standardizedFileURL.path
            guard !seen.contains(std), fm.fileExists(atPath: std) else { continue }
            seen.insert(std)
            existing.append(url)
        }
        return existing
    }

    private func scheduleCacheScanIfNeeded(key: String, urls: [URL]) {
        guard !urls.isEmpty, !scanningKeys.contains(key) else { return }
        if let existing = cacheStats[key], Date().timeIntervalSince(existing.measuredAt) < 15.0 {
            return
        }
        scanningKeys.insert(key)
        DispatchQueue.global(qos: .utility).async {
            let mb = Self.measureCacheDirectories(urls)
            Task { @MainActor [weak self] in
                self?.scanningKeys.remove(key)
                self?.cacheStats[key] = CachedDiskUsage(mb: mb, urls: urls, measuredAt: Date())
            }
        }
    }

    private nonisolated static func measureCacheDirectories(_ urls: [URL]) -> Double {
        let totalBytes = urls.reduce(Int64(0)) { acc, url in
            acc + SystemCleanerManager.measureDirectory(at: url).bytes
        }
        return Double(totalBytes) / (1024 * 1024)
    }

    // MARK: - Per-PID GPU & Process Tree Helpers

    private nonisolated static func readGPUNanosecondsByPID() -> [pid_t: UInt64] {
        guard let matching = IOServiceMatching("IOAccelerator") else { return [:] }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return [:]
        }
        defer { IOObjectRelease(iterator) }

        var gpuByPID: [pid_t: UInt64] = [:]
        var accelerator = IOIteratorNext(iterator)
        while accelerator != 0 {
            defer {
                IOObjectRelease(accelerator)
                accelerator = IOIteratorNext(iterator)
            }

            var childIter: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(accelerator, kIOServicePlane, &childIter) == KERN_SUCCESS else {
                continue
            }
            defer { IOObjectRelease(childIter) }

            var child = IOIteratorNext(childIter)
            while child != 0 {
                defer {
                    IOObjectRelease(child)
                    child = IOIteratorNext(childIter)
                }

                var props: Unmanaged<CFMutableDictionary>?
                guard IORegistryEntryCreateCFProperties(child, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                      let dict = props?.takeRetainedValue() as? [String: Any],
                      let creator = dict["IOUserClientCreator"] as? String,
                      let pid = parsePID(fromCreator: creator),
                      let appUsage = dict["AppUsage"] as? [[String: Any]] else { continue }

                var sumNS: UInt64 = 0
                for entry in appUsage {
                    if let ns = (entry["accumulatedGPUTime"] as? NSNumber)?.uint64Value {
                        sumNS &+= ns
                    }
                }
                if sumNS > 0 {
                    gpuByPID[pid, default: 0] &+= sumNS
                }
            }
        }
        return gpuByPID
    }

    private nonisolated static func parsePID(fromCreator creator: String) -> pid_t? {
        guard creator.hasPrefix("pid ") else { return nil }
        let rest = creator.dropFirst(4)
        let digits = rest.prefix { $0.isNumber }
        guard !digits.isEmpty else { return nil }
        return pid_t(digits)
    }

    private nonisolated static func buildOwnerPIDMap(for rootPIDs: Set<pid_t>) -> [pid_t: pid_t] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [:] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 32)
        let filled = pids.withUnsafeMutableBufferPointer { buf -> Int32 in
            proc_listallpids(buf.baseAddress, Int32(buf.count * MemoryLayout<pid_t>.stride))
        }
        let pidCount = Int(filled) / MemoryLayout<pid_t>.stride
        guard pidCount > 0 else { return [:] }

        var ppidMap: [pid_t: pid_t] = [:]
        ppidMap.reserveCapacity(pidCount)
        let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.stride)
        for i in 0..<pidCount {
            let pid = pids[i]
            guard pid > 1 else { continue }
            var info = proc_bsdinfo()
            let read = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, bsdSize)
            if read == bsdSize {
                ppidMap[pid] = pid_t(info.pbi_ppid)
            }
        }

        var ownerMap: [pid_t: pid_t] = [:]
        ownerMap.reserveCapacity(ppidMap.count)
        for pid in ppidMap.keys {
            var cur = pid
            for _ in 0..<8 {
                if rootPIDs.contains(cur) {
                    ownerMap[pid] = cur
                    break
                }
                guard let parent = ppidMap[cur], parent > 1, parent != cur else { break }
                cur = parent
            }
        }
        return ownerMap
    }
}
