import Foundation
import AppKit
import IOKit
import IOKit.storage
import Darwin
import Combine

public struct DriveSpeedItem: Identifiable, Equatable, Sendable {
    public let id: String // Physical whole-disk BSD name e.g. disk0, disk4, disk5
    public let name: String
    public let isExternal: Bool
    public let readMBps: Double
    public let writeMBps: Double
    public let mountPath: String?
    public let freeGB: Double?
    public let totalGB: Double?

    public var canEject: Bool { isExternal && mountPath != nil }
}

/// Lightweight IOKit per-drive physical disk read/write speed & volume monitor.
/// Filters out virtual DMG/UDIF images & empty card slots, resolves Tuxera/FSKit/APFS mounts,
/// and supports one-click safe Eject.
@MainActor
public final class DiskSpeedManager: ObservableObject, SkyModule {
    public static let shared = DiskSpeedManager()
    public let moduleID = "disk_speed"

    @Published public var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "skymymac_disk_speed_enabled")
            syncTimer()
        }
    }

    @Published public var isExpanded: Bool = true
    @Published public private(set) var readMBps: Double = 0
    @Published public private(set) var writeMBps: Double = 0
    @Published public private(set) var drives: [DriveSpeedItem] = []
    @Published public private(set) var ejectMessage: String?
    @Published public private(set) var ejectIsWarning: Bool = false
    @Published public private(set) var ejectingDriveID: String?
    @Published public private(set) var armedForceEjectDriveID: String?

    private var timer: Timer?
    private var armedResetTask: Task<Void, Never>?
    private var isPopoverVisible = false
    private var isSampling = false
    private var prevSamples: [String: (read: UInt64, write: UInt64, time: Date)] = [:]

    private init() {
        self.isEnabled = UserDefaults.standard.bool(forKey: "skymymac_disk_speed_enabled")
    }

    public func start() {}
    public func stop() {
        timer?.invalidate()
        timer = nil
        prevSamples.removeAll()
    }

    public func didWake(sleepDuration: TimeInterval) {
        prevSamples.removeAll()
        if isEnabled && isPopoverVisible {
            sample()
        }
    }

    public func setPopoverVisible(_ visible: Bool) {
        isPopoverVisible = visible
        if !visible {
            ejectMessage = nil
        }
        syncTimer()
    }

    public func refreshIfVisible() {
        if isEnabled && isPopoverVisible {
            sample()
        }
    }

    private func syncTimer() {
        guard isEnabled && isPopoverVisible else {
            timer?.invalidate()
            timer = nil
            prevSamples.removeAll()
            readMBps = 0
            writeMBps = 0
            drives = []
            return
        }
        sample()
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.sample()
            }
        }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func sample() {
        guard !isSampling else { return }
        isSampling = true
        DispatchQueue.global(qos: .utility).async {
            let snapshots = Self.readPerDriveCounters()
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isSampling = false
                guard self.isEnabled && self.isPopoverVisible else { return }
                let now = Date()
                var nextDrives: [DriveSpeedItem] = []
                var totalR = 0.0
                var totalW = 0.0

                for snap in snapshots {
                    let prev = self.prevSamples[snap.bsdName]
                    self.prevSamples[snap.bsdName] = (snap.readBytes, snap.writeBytes, now)

                    var rMB = 0.0
                    var wMB = 0.0
                    if let prev {
                        let dt = max(0.25, now.timeIntervalSince(prev.time))
                        let dr = snap.readBytes >= prev.read ? snap.readBytes - prev.read : 0
                        let dw = snap.writeBytes >= prev.write ? snap.writeBytes - prev.write : 0
                        rMB = Double(dr) / (1024 * 1024) / dt
                        wMB = Double(dw) / (1024 * 1024) / dt
                    }
                    totalR += rMB
                    totalW += wMB
                    nextDrives.append(DriveSpeedItem(
                        id: snap.bsdName,
                        name: snap.displayName,
                        isExternal: snap.isExternal,
                        readMBps: rMB,
                        writeMBps: wMB,
                        mountPath: snap.mountPath,
                        freeGB: snap.freeGB,
                        totalGB: snap.totalGB
                    ))
                }

                let activeIDs = Set(snapshots.map(\.bsdName))
                self.prevSamples = self.prevSamples.filter { activeIDs.contains($0.key) }

                self.readMBps = totalR
                self.writeMBps = totalW
                self.drives = nextDrives.sorted {
                    if $0.isExternal != $1.isExternal { return !$0.isExternal }
                    return $0.name.localizedStandardCompare($1.name) == .orderedAscending
                }
            }
        }
    }

    public func openDriveInFinder(_ drive: DriveSpeedItem) {
        guard let mountPath = drive.mountPath else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: mountPath))
    }

    public func ejectDrive(_ drive: DriveSpeedItem, force: Bool = false) {
        guard let mountPath = drive.mountPath, ejectingDriveID == nil else { return }

        // Safe Eject Guard: warn first if drive is actively transferring data (> 0.5 MB/s)
        let currentThroughput = drive.readMBps + drive.writeMBps
        if !force && currentThroughput > 0.5 && armedForceEjectDriveID != drive.id {
            armedForceEjectDriveID = drive.id
            ejectIsWarning = true
            ejectMessage = tr(
                "⚠️ Ổ \(drive.name) đang đọc/ghi (\(String(format: "%.1f", currentThroughput)) MB/s)! Bấm ⏏ lần nữa trong 6s để buộc tháo.",
                "⚠️ \(drive.name) is busy (\(String(format: "%.1f", currentThroughput)) MB/s)! Click ⏏ again within 6s to force eject."
            )
            armedResetTask?.cancel()
            armedResetTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                guard !Task.isCancelled else { return }
                if self?.armedForceEjectDriveID == drive.id {
                    self?.armedForceEjectDriveID = nil
                }
            }
            return
        }

        armedForceEjectDriveID = nil
        armedResetTask?.cancel()
        ejectingDriveID = drive.id
        ejectMessage = nil
        ejectIsWarning = false
        NTFSManager.shared.markWholeDiskEjecting(drive.id)
        let targetURL = URL(fileURLWithPath: mountPath)
        let bsdName = drive.id
        let driveName = drive.name

        DispatchQueue.global(qos: .userInitiated).async {
            // Flush all dirty OS filesystem buffers to physical disk before unmounting (critical for NTFS/ExFAT safety)
            let syncProc = Process()
            syncProc.executableURL = URL(fileURLWithPath: "/bin/sync")
            try? syncProc.run()
            syncProc.waitUntilExit()

            var succeeded = false
            var lastError = ""
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: targetURL)
                succeeded = true
            } catch {
                lastError = error.localizedDescription
                // Fallback to `diskutil eject <diskN>` for Tuxera NTFS / FSKit ExFAT / multi-partition drives
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
                proc.arguments = ["eject", bsdName]
                let pipe = Pipe()
                proc.standardOutput = pipe
                proc.standardError = pipe
                if (try? proc.run()) != nil {
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    proc.waitUntilExit()
                    if proc.terminationStatus == 0 {
                        succeeded = true
                    } else {
                        if let out = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                           !out.isEmpty {
                            lastError = out
                        }
                    }
                }
            }

            let blockers = succeeded ? [] : Self.detectBlockingApps(mountPath: mountPath)

            Task { @MainActor [weak self] in
                self?.ejectingDriveID = nil
                if succeeded {
                    self?.ejectIsWarning = false
                    self?.ejectMessage = tr("Đã tháo an toàn \(driveName).", "Safely ejected \(driveName).")
                    self?.sample()
                } else {
                    self?.ejectIsWarning = true
                    if !blockers.isEmpty {
                        let list = blockers.joined(separator: ", ")
                        self?.ejectMessage = tr(
                            "Không thể tháo \(driveName): Đang được sử dụng bởi \(list).",
                            "Cannot eject \(driveName): In use by \(list)."
                        )
                    } else {
                        self?.ejectMessage = tr("Không thể tháo \(driveName): \(lastError)", "Failed to eject \(driveName): \(lastError)")
                    }
                }
            }
        }
    }

    private nonisolated static func detectBlockingApps(mountPath: String) -> [String] {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        proc.arguments = ["-Fc", mountPath]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        guard (try? proc.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard let output = String(data: data, encoding: .utf8) else { return [] }
        var names: [String] = []
        for line in output.split(separator: "\n") where line.first == "c" {
            let cmd = String(line.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
            if !cmd.isEmpty && cmd != "lsof" && !names.contains(cmd) {
                names.append(cmd)
            }
        }
        return Array(names.prefix(3))
    }

    public func ejectAllExternalDrives() {
        let externals = drives.filter(\.canEject)
        guard !externals.isEmpty, ejectingDriveID == nil else { return }
        ejectingDriveID = "all"
        ejectMessage = nil
        for ext in externals {
            NTFSManager.shared.markWholeDiskEjecting(ext.id)
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let syncProc = Process()
            syncProc.executableURL = URL(fileURLWithPath: "/bin/sync")
            try? syncProc.run()
            syncProc.waitUntilExit()

            var ejectedCount = 0
            for d in externals {
                if let path = d.mountPath,
                   (try? NSWorkspace.shared.unmountAndEjectDevice(at: URL(fileURLWithPath: path))) != nil {
                    ejectedCount += 1
                    continue
                }
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
                proc.arguments = ["eject", d.id]
                proc.standardOutput = FileHandle.nullDevice
                proc.standardError = FileHandle.nullDevice
                if (try? proc.run()) != nil {
                    proc.waitUntilExit()
                    if proc.terminationStatus == 0 { ejectedCount += 1 }
                }
            }
            Task { @MainActor [weak self] in
                self?.ejectingDriveID = nil
                self?.ejectMessage = tr("Đã tháo an toàn \(ejectedCount)/\(externals.count) ổ rời.", "Safely ejected \(ejectedCount)/\(externals.count) external drives.")
                self?.sample()
            }
        }
    }

    // MARK: - IOKit & Mount Resolution

    private struct DriveCounterSnapshot {
        let bsdName: String
        let displayName: String
        let isExternal: Bool
        let readBytes: UInt64
        let writeBytes: UInt64
        let mountPath: String?
        let freeGB: Double?
        let totalGB: Double?
    }

    private struct MountedVolumeInfo {
        let name: String
        let isExternal: Bool
        let mountPath: String
        let freeGB: Double
        let totalGB: Double
    }

    /// Extracts whole-disk BSD identifier (`disk0`, `disk4`, `disk5`) from any mount-from string,
    /// including standard `/dev/disk3s1`, Tuxera NTFS `//dev/disk5s1`, and macOS FSKit `@/dev/disk4s1`.
    public nonisolated static func extractWholeDiskBSD(from mntFrom: String) -> String? {
        guard let devRange = mntFrom.range(of: "/dev/disk") else { return nil }
        let afterDisk = mntFrom[devRange.upperBound...]
        let digits = afterDisk.prefix { $0.isNumber }
        guard !digits.isEmpty else { return nil }
        return "disk" + digits
    }

    /// Walks up `kIOServicePlane` from a synthesized APFS container (`disk3`, `disk6`) to find
    /// its backing physical whole-disk `IOMedia` (`disk0`, `disk5`) owned by `IOBlockStorageDriver`.
    private nonisolated static func resolvePhysicalWholeDisk(forBSD wholeBSD: String, physicalSet: Set<String>) -> String {
        if physicalSet.contains(wholeBSD) { return wholeBSD }
        guard let matching = IOBSDNameMatching(kIOMainPortDefault, 0, wholeBSD) else { return wholeBSD }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return wholeBSD }
        defer { IOObjectRelease(service) }

        var current: io_registry_entry_t = service
        IOObjectRetain(current)
        defer { IOObjectRelease(current) }

        for _ in 0..<10 {
            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent) == KERN_SUCCESS else { break }
            IOObjectRelease(current)
            current = parent

            if let bsdCF = IORegistryEntryCreateCFProperty(current, "BSD Name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String {
                if let base = extractWholeDiskBSD(from: "/dev/" + bsdCF), physicalSet.contains(base) {
                    return base
                }
            }
        }
        return wholeBSD
    }

    private nonisolated static func mountedVolumesByPhysicalDisk(physicalDisks: Set<String>, internalDiskBSD: String?) -> [String: MountedVolumeInfo] {
        var result: [String: MountedVolumeInfo] = [:]
        var fsList: UnsafeMutablePointer<statfs>?
        let count = Int(getmntinfo(&fsList, MNT_NOWAIT))
        guard count > 0, let fsList else { return result }

        for i in 0..<count {
            var stat = fsList[i]
            let flags = Int32(stat.f_flags)
            let dev = withUnsafePointer(to: &stat.f_mntfromname) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
            }
            let mnt = withUnsafePointer(to: &stat.f_mntonname) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
            }

            guard let rawWhole = extractWholeDiskBSD(from: dev) else { continue }
            let isRoot = (mnt == "/System/Volumes/Data" || mnt == "/")
            if !isRoot {
                if (flags & MNT_DONTBROWSE) != 0 { continue }
                guard mnt.hasPrefix("/Volumes/") else { continue }
            }

            let fsType = withUnsafePointer(to: &stat.f_fstypename) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MFSTYPENAMELEN)) { String(cString: $0) }.lowercased()
            }
            let blockSize = Double(stat.f_bsize)
            let fallbackFree = (Double(stat.f_bavail) * blockSize) / 1_000_000_000.0
            let fallbackTotal = (Double(stat.f_blocks) * blockSize) / 1_000_000_000.0
            let url = URL(fileURLWithPath: mnt)

            // Skip synchronous resourceValues IPC on FUSE/NTFS/NFS mounts (can block during heavy HDD copies)
            let isUserSpaceFS = fsType.contains("fuse") || fsType.contains("ntfs") || fsType == "nfs" || fsType.contains("ufsd")
            let vals: URLResourceValues? = isUserSpaceFS ? nil : (try? url.resourceValues(forKeys: [
                .volumeAvailableCapacityForImportantUsageKey,
                .volumeAvailableCapacityKey,
                .volumeTotalCapacityKey
            ]))
            let freeBytes = vals?.volumeAvailableCapacityForImportantUsage
                ?? Int64(vals?.volumeAvailableCapacity ?? 0)
            let totalBytes = Int64(vals?.volumeTotalCapacity ?? 0)
            let freeGB = freeBytes > 0 ? Double(freeBytes) / 1_000_000_000.0 : fallbackFree
            let totalGB = totalBytes > 0 ? Double(totalBytes) / 1_000_000_000.0 : fallbackTotal

            // Internal system volume ("/" or "/System/Volumes/Data")
            if isRoot {
                let targetDisk = internalDiskBSD ?? resolvePhysicalWholeDisk(forBSD: rawWhole, physicalSet: physicalDisks)
                if mnt == "/System/Volumes/Data" || result[targetDisk] == nil {
                    result[targetDisk] = MountedVolumeInfo(
                        name: "SSD nội bộ",
                        isExternal: false,
                        mountPath: "/",
                        freeGB: freeGB,
                        totalGB: totalGB
                    )
                }
                continue
            }

            let physicalBSD = resolvePhysicalWholeDisk(forBSD: rawWhole, physicalSet: physicalDisks)
            let volName = url.lastPathComponent
            if result[physicalBSD] == nil {
                result[physicalBSD] = MountedVolumeInfo(
                    name: volName,
                    isExternal: true,
                    mountPath: mnt,
                    freeGB: freeGB,
                    totalGB: totalGB
                )
            }
        }
        return result
    }

    private nonisolated static func isVirtualDiskImage(_ entry: io_registry_entry_t, ioName: String) -> Bool {
        let lower = ioName.lowercased()
        if lower.contains("disk image") || lower.contains("udif") || lower.contains("sparse") || lower.contains("ram disk") {
            return true
        }
        // Walk ancestors up to 6 levels to catch AppleDiskImages / IOHDIXHDDrive virtual controllers
        var cur = entry
        IOObjectRetain(cur)
        defer { IOObjectRelease(cur) }
        for _ in 0..<6 {
            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(cur, kIOServicePlane, &parent) == KERN_SUCCESS else { break }
            IOObjectRelease(cur)
            cur = parent
            var clsBuf = [CChar](repeating: 0, count: 128)
            IOObjectGetClass(cur, &clsBuf)
            let cls = String(cString: clsBuf).lowercased()
            if cls.contains("diskimage") || cls.contains("hdix") || cls.contains("virtual") {
                return true
            }
        }
        return false
    }

    private nonisolated static func readPerDriveCounters() -> [DriveCounterSnapshot] {
        guard let matching = IOServiceMatching("IOMedia") else { return [] }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        struct RawHardwareDisk {
            let bsdName: String
            let ioName: String
            let isInternalAppleSSD: Bool
            let readBytes: UInt64
            let writeBytes: UInt64
        }

        var rawDisks: [RawHardwareDisk] = []
        var seen = Set<String>()

        var media = IOIteratorNext(iterator)
        while media != 0 {
            defer {
                IOObjectRelease(media)
                media = IOIteratorNext(iterator)
            }

            var mediaPropsRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(media, &mediaPropsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let mediaDict = mediaPropsRef?.takeRetainedValue() as? [String: Any],
                  (mediaDict["Whole"] as? Bool) == true,
                  let bsdName = mediaDict["BSD Name"] as? String,
                  !seen.contains(bsdName) else { continue }

            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(media, kIOServicePlane, &parent) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(parent) }

            var classNameBuf = [CChar](repeating: 0, count: 128)
            IOObjectGetClass(parent, &classNameBuf)
            guard String(cString: classNameBuf) == "IOBlockStorageDriver" else { continue }

            var nameBuf = [CChar](repeating: 0, count: 128)
            IORegistryEntryGetName(media, &nameBuf)
            let ioName = String(cString: nameBuf)

            if isVirtualDiskImage(media, ioName: ioName) {
                continue
            }

            var parentPropsRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(parent, &parentPropsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let parentDict = parentPropsRef?.takeRetainedValue() as? [String: Any],
                  let stats = parentDict["Statistics"] as? [String: Any] else { continue }

            let readBytes = (stats["Bytes (Read)"] as? UInt64) ?? 0
            let writeBytes = (stats["Bytes (Write)"] as? UInt64) ?? 0
            let isInternalSSD = ioName.uppercased().contains("APPLE SSD") || bsdName == "disk0"

            seen.insert(bsdName)
            rawDisks.append(RawHardwareDisk(
                bsdName: bsdName,
                ioName: ioName,
                isInternalAppleSSD: isInternalSSD,
                readBytes: readBytes,
                writeBytes: writeBytes
            ))
        }

        let physicalSet = Set(rawDisks.map(\.bsdName))
        let internalBSD = rawDisks.first(where: \.isInternalAppleSSD)?.bsdName
        let volMap = mountedVolumesByPhysicalDisk(physicalDisks: physicalSet, internalDiskBSD: internalBSD)

        var results: [DriveCounterSnapshot] = []
        for d in rawDisks {
            if d.isInternalAppleSSD {
                let vol = volMap[d.bsdName]
                results.append(DriveCounterSnapshot(
                    bsdName: d.bsdName,
                    displayName: vol?.name ?? "SSD nội bộ",
                    isExternal: false,
                    readBytes: d.readBytes,
                    writeBytes: d.writeBytes,
                    mountPath: vol?.mountPath ?? "/",
                    freeGB: vol?.freeGB,
                    totalGB: vol?.totalGB
                ))
            } else if let vol = volMap[d.bsdName] {
                // External drives / SD cards: only show when actually mounted under /Volumes/
                // (hides empty SDXC slots & unmounted ghost partitions)
                results.append(DriveCounterSnapshot(
                    bsdName: d.bsdName,
                    displayName: vol.name,
                    isExternal: true,
                    readBytes: d.readBytes,
                    writeBytes: d.writeBytes,
                    mountPath: vol.mountPath,
                    freeGB: vol.freeGB,
                    totalGB: vol.totalGB
                ))
            }
        }
        return results
    }
}
