import Foundation
import AppKit
import DiskArbitration
import Darwin
import Combine

public enum NTFSDriverKind: String, Equatable, Sendable {
    case fuseT = "FUSE-T + NTFS-3G"
    case macFUSE = "macFUSE + NTFS-3G"
    case tuxera = "Tuxera NTFS"
    case paragon = "Paragon NTFS"
    case none = "None"

    @MainActor
    public var displayTitle: String {
        switch self {
        case .fuseT: return "FUSE-T + NTFS-3G (Open Source)"
        case .macFUSE: return "macFUSE + NTFS-3G"
        case .tuxera: return "Tuxera NTFS Driver"
        case .paragon: return "Paragon NTFS Driver"
        case .none: return tr("Chưa cài driver ghi NTFS", "No NTFS R/W driver installed")
        }
    }
}

public struct NTFSVolumeItem: Identifiable, Equatable, Sendable {
    public let id: String // Partition BSD name e.g. disk5s1
    public let name: String
    public let mountPath: String
    public let fsSubtype: String
    public let isReadOnly: Bool
    public let freeGB: Double
    public let totalGB: Double

    public var isWritable: Bool { !isReadOnly }
}

private func daDiskAppearedCallback(_ disk: DADisk, _ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let manager = Unmanaged<NTFSManager>.fromOpaque(context).takeUnretainedValue()
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            manager.handleDiskArbitrationEvent(disk: disk, isAppear: true)
        }
    }
}

private func daDiskDescriptionChangedCallback(_ disk: DADisk, _ watchKeys: CFArray, _ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let manager = Unmanaged<NTFSManager>.fromOpaque(context).takeUnretainedValue()
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            manager.handleDiskArbitrationEvent(disk: disk, isAppear: false)
        }
    }
}

private func daDiskDisappearedCallback(_ disk: DADisk, _ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let bsd = DADiskGetBSDName(disk).map { String(cString: $0) } ?? ""
    let manager = Unmanaged<NTFSManager>.fromOpaque(context).takeUnretainedValue()
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            manager.handleDiskDisappeared(bsdName: bsd)
        }
    }
}

/// Manages direct NTFS Read/Write mounting, dirty-volume repair, and instant DiskArbitration auto-remounting on plug-in.
@MainActor
public final class NTFSManager: ObservableObject, SkyModule {
    public static let shared = NTFSManager()
    public let moduleID = "ntfs_rw"

    @Published public var isAutoRemountEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isAutoRemountEnabled, forKey: "skymymac_ntfs_auto_rw")
            if isAutoRemountEnabled {
                failureCounts.removeAll()
                scheduleAutoRemountPasses()
            }
        }
    }

    @Published public var isAutoUnmountOnSleepEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isAutoUnmountOnSleepEnabled, forKey: "skymymac_ntfs_unmount_sleep")
        }
    }

    @Published public private(set) var detectedDriver: NTFSDriverKind = .none
    @Published public private(set) var volumes: [NTFSVolumeItem] = []
    @Published public private(set) var busyPartitionID: String?
    @Published public private(set) var isInstallingDriver: Bool = false
    @Published public private(set) var hasFuseTNFSMounts: Bool = false
    @Published public private(set) var statusMessage: String?
    @Published public private(set) var statusIsError: Bool = false

    private var mountObserver: NSObjectProtocol?
    private var unmountObserver: NSObjectProtocol?
    private var willSleepObserver: NSObjectProtocol?
    private var didWakeObserver: NSObjectProtocol?
    private var appActiveObserver: NSObjectProtocol?
    private var daSession: DASession?
    private var remountQueue: [NTFSVolumeItem] = []
    private var failureCounts: [String: Int] = [:]
    private var suppressedWholeDisksUntil: [String: Date] = [:]
    private var pendingPassTask: Task<Void, Never>?
    private var isUnmountingForSleep: Bool = false

    private init() {
        if UserDefaults.standard.object(forKey: "skymymac_ntfs_auto_rw") != nil {
            self.isAutoRemountEnabled = UserDefaults.standard.bool(forKey: "skymymac_ntfs_auto_rw")
        } else {
            self.isAutoRemountEnabled = true
        }
        if UserDefaults.standard.object(forKey: "skymymac_ntfs_unmount_sleep") != nil {
            self.isAutoUnmountOnSleepEnabled = UserDefaults.standard.bool(forKey: "skymymac_ntfs_unmount_sleep")
        } else {
            self.isAutoUnmountOnSleepEnabled = true
        }
        refreshDriverStatus()
    }

    public func start() {
        refresh()
        startDiskArbitrationSession()

        let nc = NSWorkspace.shared.notificationCenter
        mountObserver = nc.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isUnmountingForSleep, self.busyPartitionID == nil else { return }
                self.scheduleAutoRemountPasses()
            }
        }
        unmountObserver = nc.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        willSleepObserver = nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleWillSleep()
            }
        }
        didWakeObserver = nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isUnmountingForSleep = false
                // Wait 3s for macOS IOMediaBSDClient & USB bus to finish waking before scanning
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled else { return }
                self.refresh()
                if self.isAutoRemountEnabled {
                    self.enqueueAllReadOnlyVolumes()
                }
            }
        }
        appActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.detectedDriver == .none else { return }
                self.refresh()
                if self.isAutoRemountEnabled, self.detectedDriver != .none {
                    self.enqueueAllReadOnlyVolumes()
                }
            }
        }

        // Also auto-unlock any Read-Only NTFS drives that were already plugged in before SkyMyMac launched
        if isAutoRemountEnabled {
            scheduleAutoRemountPasses()
        }
    }

    public func stop() {
        pendingPassTask?.cancel()
        pendingPassTask = nil
        if let session = daSession {
            let ctx = Unmanaged.passUnretained(self).toOpaque()
            DAUnregisterCallback(session, unsafeBitCast(daDiskAppearedCallback, to: UnsafeMutableRawPointer.self), ctx)
            DAUnregisterCallback(session, unsafeBitCast(daDiskDescriptionChangedCallback, to: UnsafeMutableRawPointer.self), ctx)
            DAUnregisterCallback(session, unsafeBitCast(daDiskDisappearedCallback, to: UnsafeMutableRawPointer.self), ctx)
            DASessionUnscheduleFromRunLoop(session, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            daSession = nil
        }
        let nc = NSWorkspace.shared.notificationCenter
        if let mountObserver { nc.removeObserver(mountObserver); self.mountObserver = nil }
        if let unmountObserver { nc.removeObserver(unmountObserver); self.unmountObserver = nil }
        if let willSleepObserver { nc.removeObserver(willSleepObserver); self.willSleepObserver = nil }
        if let didWakeObserver { nc.removeObserver(didWakeObserver); self.didWakeObserver = nil }
        if let appActiveObserver { NotificationCenter.default.removeObserver(appActiveObserver); self.appActiveObserver = nil }
    }

    public func setPopoverVisible(_ visible: Bool) {
        if visible {
            refresh()
            if isAutoRemountEnabled {
                enqueueAllReadOnlyVolumes()
            }
        }
    }

    /// Suppresses auto-remount on a whole disk (e.g. `disk6`) for 12s while user is actively ejecting it.
    public func markWholeDiskEjecting(_ wholeDiskBSD: String) {
        suppressedWholeDisksUntil[wholeDiskBSD] = Date().addingTimeInterval(12.0)
        remountQueue.removeAll { Self.belongsToWholeDisk(partitionBSD: $0.id, wholeDiskBSD: wholeDiskBSD) }
    }

    public nonisolated static func belongsToWholeDisk(partitionBSD: String, wholeDiskBSD: String) -> Bool {
        partitionBSD == wholeDiskBSD || partitionBSD.hasPrefix(wholeDiskBSD + "s")
    }

    public nonisolated static func blockDeviceExists(_ partitionBSD: String) -> Bool {
        var st = stat()
        guard stat("/dev/\(partitionBSD)", &st) == 0 else { return false }
        return (st.st_mode & S_IFMT) == S_IFBLK
    }

    private func isSuppressed(partitionBSD: String) -> Bool {
        let now = Date()
        suppressedWholeDisksUntil = suppressedWholeDisksUntil.filter { $0.value > now }
        return suppressedWholeDisksUntil.keys.contains { whole in
            Self.belongsToWholeDisk(partitionBSD: partitionBSD, wholeDiskBSD: whole)
        }
    }

    private func startDiskArbitrationSession() {
        guard daSession == nil, let session = DASessionCreate(kCFAllocatorDefault) else { return }
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        DARegisterDiskAppearedCallback(session, nil, daDiskAppearedCallback, ctx)
        DARegisterDiskDescriptionChangedCallback(session, nil, nil, daDiskDescriptionChangedCallback, ctx)
        DARegisterDiskDisappearedCallback(session, nil, daDiskDisappearedCallback, ctx)
        DASessionScheduleWithRunLoop(session, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        daSession = session
    }

    fileprivate func handleDiskDisappeared(bsdName: String) {
        guard !bsdName.isEmpty else { return }
        remountQueue.removeAll { $0.id == bsdName || Self.belongsToWholeDisk(partitionBSD: $0.id, wholeDiskBSD: bsdName) }
        refresh()
    }

    fileprivate func handleDiskArbitrationEvent(disk: DADisk, isAppear: Bool) {
        guard let desc = DADiskCopyDescription(disk) as? [String: Any] else { return }
        // Ignore internal drives, non-leaf whole disks, and virtual Disk Images (.dmg)
        if (desc[kDADiskDescriptionDeviceInternalKey as String] as? Bool) == true { return }
        if (desc[kDADiskDescriptionMediaWholeKey as String] as? Bool) == true { return }
        if let model = (desc[kDADiskDescriptionDeviceModelKey as String] as? String)?.lowercased(),
           model.contains("disk image") {
            return
        }

        if let bsdCString = DADiskGetBSDName(disk) {
            let partBSD = String(cString: bsdCString)
            if isSuppressed(partitionBSD: partBSD) { return }
        }

        // Only react when a volume is actually mounted at /Volumes/... (never react to unmount transitions where DAVolumePath becomes nil!)
        let hasMountedPath = desc[kDADiskDescriptionVolumePathKey as String] != nil
        guard isAppear || hasMountedPath else { return }

        let volKind = (desc[kDADiskDescriptionVolumeKindKey as String] as? String)?.lowercased() ?? ""
        let mediaContent = (desc[kDADiskDescriptionMediaContentKey as String] as? String)?.lowercased() ?? ""
        let isLikelyNTFS = volKind.contains("ntfs") || mediaContent.contains("ntfs") || mediaContent.contains("microsoft basic data")

        if isLikelyNTFS {
            guard !isUnmountingForSleep, busyPartitionID == nil else { return }
            if let bsdCString = DADiskGetBSDName(disk) {
                let partBSD = String(cString: bsdCString)
                if (failureCounts[partBSD] ?? 0) >= 2 { return }
            }
            scheduleAutoRemountPasses()
        }
    }

    private func handleWillSleep() {
        guard isAutoUnmountOnSleepEnabled else { return }
        refresh()
        guard !volumes.isEmpty || hasFuseTNFSMounts else { return }

        isUnmountingForSleep = true
        pendingPassTask?.cancel()
        pendingPassTask = nil
        remountQueue.removeAll()

        for vol in volumes {
            if let wholeDisk = Self.extractWholeDiskBSD(from: vol.id) {
                markWholeDiskEjecting(wholeDisk)
            }
        }

        // Safety timeout: if user cancels sleep after willSleepNotification, restore auto-remount after 15s
        DispatchQueue.main.asyncAfter(deadline: .now() + 15.0) { [weak self] in
            if self?.isUnmountingForSleep == true {
                self?.isUnmountingForSleep = false
            }
        }

        // Run synchronously on a worker thread with a 4.0s cap so graceful unmount completes cleanly before macOS sleeps
        let currentVolumes = volumes
        let sem = DispatchSemaphore(value: 0)
        var unmountExitCode: Int32 = 0
        DispatchQueue.global(qos: .userInitiated).async {
            if PrivilegedHelper.isInstalled && PrivilegedHelper.installedVersion() >= PrivilegedHelper.ntfsMinVersion {
                let res = PrivilegedHelper.runPowerCommand(["ntfs-unmount-all"])
                unmountExitCode = res.exitCode
            } else {
                for vol in currentVolumes {
                    let proc = Process()
                    proc.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
                    let target = vol.id.hasPrefix("fuset:") ? vol.mountPath : "/dev/\(vol.id)"
                    proc.arguments = ["unmount", target]
                    try? proc.run()
                    proc.waitUntilExit()
                    if proc.terminationStatus != 0 { unmountExitCode = proc.terminationStatus }
                }
            }
            sem.signal()
        }
        let waitRes = sem.wait(timeout: .now() + 4.0)
        refresh()
        if waitRes == .timedOut || unmountExitCode != 0 {
            statusIsError = true
            statusMessage = tr(
                "⚠️ Có ổ NTFS đang bận nên chưa thể ngắt hoàn toàn trước khi Sleep — hãy đóng tệp đang ghi.",
                "⚠️ An NTFS drive was busy and could not safely unmount before Sleep."
            )
        } else {
            statusIsError = false
            statusMessage = tr(
                "🌙 Đã tự ngắt ổ NTFS trước khi Sleep để tránh treo hệ thống.",
                "🌙 Safely unmounted NTFS drives before Sleep."
            )
        }
    }

    public nonisolated static func extractWholeDiskBSD(from partitionBSD: String) -> String? {
        guard partitionBSD.hasPrefix("disk") else { return nil }
        let rest = partitionBSD.dropFirst(4)
        let digits = rest.prefix(while: \.isNumber)
        guard !digits.isEmpty else { return nil }
        return "disk" + digits
    }

    /// Runs staggered checks (0.5s, 1.6s, 3.2s) after a disk event so FSKit / Spotlight / USB spin-up delays never miss a new drive.
    private func scheduleAutoRemountPasses() {
        guard !isUnmountingForSleep else { return }
        pendingPassTask?.cancel()
        pendingPassTask = Task { @MainActor [weak self] in
            for delayNs: UInt64 in [500_000_000, 1_100_000_000, 1_600_000_000] {
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled, let self, !self.isUnmountingForSleep else { return }
                self.refresh()
                if self.isAutoRemountEnabled {
                    self.enqueueAllReadOnlyVolumes()
                }
            }
        }
    }

    public func refresh() {
        refreshDriverStatus()
        volumes = Self.scanNTFSVolumes()
        hasFuseTNFSMounts = Self.detectFuseTNFSMounts()
        let writableIDs = Set(volumes.filter(\.isWritable).map(\.id))
        // Only clear failure count when the drive succeeded (writable) or was physically unplugged (block device gone).
        // Never wipe failureCounts during transient unmounts while ntfs-rw is running or failing!
        failureCounts = failureCounts.filter { key, _ in
            !writableIDs.contains(key) && Self.blockDeviceExists(key)
        }

        // Auto-clear stale error messages from unplugged/old drives when all current NTFS volumes are healthy R/W
        if statusIsError, !volumes.contains(where: \.isReadOnly), detectedDriver != .none {
            statusIsError = false
            statusMessage = nil
        }
    }

    private func enqueueAllReadOnlyVolumes() {
        guard isAutoRemountEnabled, !isUnmountingForSleep, busyPartitionID == nil, detectedDriver != .none else { return }
        for vol in volumes where vol.isReadOnly {
            if isSuppressed(partitionBSD: vol.id) { continue }
            if (failureCounts[vol.id] ?? 0) >= 2 { continue }
            enqueueVolumeForAutoRemount(vol, delayMs: 0)
        }
    }

    private func enqueueVolumeForAutoRemount(_ vol: NTFSVolumeItem, delayMs: UInt64) {
        guard !isSuppressed(partitionBSD: vol.id), Self.blockDeviceExists(vol.id) else { return }
        if busyPartitionID == vol.id || remountQueue.contains(where: { $0.id == vol.id }) {
            return
        }
        if delayMs > 0 {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: delayMs * 1_000_000)
                guard let self, self.isAutoRemountEnabled, !self.isSuppressed(partitionBSD: vol.id) else { return }
                // Re-verify the partition is still connected and mounted Read-Only
                self.refresh()
                if let live = self.volumes.first(where: { $0.id == vol.id }),
                   live.isReadOnly,
                   Self.blockDeviceExists(live.id) {
                    self.remountQueue.append(live)
                    self.processNextInQueue()
                }
            }
        } else {
            remountQueue.append(vol)
            processNextInQueue()
        }
    }

    private func processNextInQueue() {
        guard busyPartitionID == nil, !remountQueue.isEmpty else { return }
        let next = remountQueue.removeFirst()
        performEnableReadWrite(for: next, isAutomatic: true)
    }

    public func refreshDriverStatus() {
        detectedDriver = Self.detectAvailableDriver()
    }

    public nonisolated static func detectAvailableDriver() -> NTFSDriverKind {
        let fm = FileManager.default
        // Align strictly with skymac-power trusted paths (exclude /opt/homebrew which skymac-power rejects)
        let ntfs3gPaths = [
            "/Library/Application Support/SkyMyMac/ntfs/ntfs-3g",
            "/usr/local/bin/ntfs-3g",
            "/usr/local/sbin/ntfs-3g"
        ]
        if let activePath = ntfs3gPaths.first(where: { fm.isExecutableFile(atPath: $0) }) {
            let resolvedName = URL(fileURLWithPath: activePath).resolvingSymlinksInPath().lastPathComponent
            if resolvedName == "ntfs-3g-macfuse" {
                if isMacFUSEInstalled() {
                    return .macFUSE
                }
                // Fall through to commercial drivers instead of hiding Tuxera/Paragon on broken symlink
            } else if resolvedName == "ntfs-3g-fuset" {
                if isFuseTInstalled() {
                    return .fuseT
                }
            } else if isMacFUSEInstalled() {
                return .macFUSE
            } else if isFuseTInstalled() {
                return .fuseT
            }
        }
        if fm.isExecutableFile(atPath: "/Library/Filesystems/tuxera_ntfs.fs/Contents/Resources/mount_tuxera_ntfs") {
            return .tuxera
        }
        if fm.isExecutableFile(atPath: "/Library/Filesystems/ufsd_NTFS.fs/Contents/Resources/mount_ufsd_NTFS") {
            return .paragon
        }
        return .none
    }

    /// Extracts partition BSD slice (e.g. `disk5s1`) from `/dev/disk5s1`, `//dev/disk5s1`, `@/dev/disk4s1`.
    public nonisolated static func extractPartitionBSD(from mntFrom: String) -> String? {
        guard let devRange = mntFrom.range(of: "/dev/disk") else { return nil }
        let suffix = mntFrom[devRange.upperBound...]
        let allowed = suffix.prefix { $0.isNumber || $0 == "s" }
        guard allowed.contains("s"),
              allowed.first?.isNumber == true,
              allowed.last?.isNumber == true else { return nil }
        return "disk" + allowed
    }

    public nonisolated static func detectFuseTNFSMounts() -> Bool {
        var fsList: UnsafeMutablePointer<statfs>?
        let count = Int(getmntinfo(&fsList, MNT_NOWAIT))
        guard count > 0, let fsList else { return false }
        for i in 0..<count {
            var stat = fsList[i]
            let dev = withUnsafePointer(to: &stat.f_mntfromname) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
            }
            let fsType = withUnsafePointer(to: &stat.f_fstypename) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MFSTYPENAMELEN)) { String(cString: $0) }
            }
            if fsType == "nfs", dev.hasPrefix("fuse-t:/") {
                return true
            }
        }
        return false
    }

    public nonisolated static func isFSKitModulePresent() -> Bool {
        FileManager.default.fileExists(atPath: "/Applications/fuse-t.app/Contents/Extensions/FskitSrvModule.appex")
    }

    public func openFSKitExtensionSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
        statusIsError = false
        statusMessage = tr(
            "Trong cửa sổ vừa mở: kéo xuống mục 'Phần mở rộng hệ thống tệp' (File System Extensions) → bấm (i) → Bật 'fuse-t', sau đó bấm 'Gắn lại dạng ổ rời'.",
            "In Settings: scroll to 'File System Extensions' → click (i) → Enable 'fuse-t', then click 'Remount as Disks'."
        )
    }

    public func remountNFSVolumesAsFSKit() {
        statusIsError = false
        statusMessage = tr("Đang gỡ mục mạng fuse-t và gắn lại từng ổ NTFS...", "Unmounting fuse-t network share and remounting NTFS disks...")
        DispatchQueue.global(qos: .userInitiated).async {
            if !PrivilegedHelper.isInstalled || PrivilegedHelper.installedVersion() < PrivilegedHelper.ntfsMinVersion {
                _ = PrivilegedHelper.install()
            }
            _ = PrivilegedHelper.runPowerCommand(["ntfs-remount-fskit"])
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.failureCounts.removeAll()
                self.refresh()
                self.scheduleAutoRemountPasses()
            }
        }
    }

    public func openSecurityPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?General") {
            NSWorkspace.shared.open(url)
        }
    }

    public nonisolated static func isNTFSFilesystem(fsTypeName: String, formatDescription: String?) -> Bool {
        let fs = fsTypeName.lowercased()
        if fs.contains("ntfs") || fs == "tuxera_ntfs" || fs == "ufsd_ntfs" {
            return true
        }
        if let desc = formatDescription?.lowercased(), desc.contains("ntfs") {
            return true
        }
        return false
    }

    public nonisolated static func scanNTFSVolumes() -> [NTFSVolumeItem] {
        var items: [NTFSVolumeItem] = []
        var fsList: UnsafeMutablePointer<statfs>?
        let count = Int(getmntinfo(&fsList, MNT_NOWAIT))
        guard count > 0, let fsList else { return [] }

        for i in 0..<count {
            var stat = fsList[i]
            let flags = Int32(stat.f_flags)
            if (flags & MNT_DONTBROWSE) != 0 { continue }

            let mnt = withUnsafePointer(to: &stat.f_mntonname) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
            }
            guard mnt.hasPrefix("/Volumes/") else { continue }

            let dev = withUnsafePointer(to: &stat.f_mntfromname) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
            }
            let fsType = withUnsafePointer(to: &stat.f_fstypename) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MFSTYPENAMELEN)) { String(cString: $0) }
            }

            let url = URL(fileURLWithPath: mnt)
            let isFuseTNFS = (fsType == "nfs" && dev.hasPrefix("fuse-t:/"))
            let knownNTFSByFSType = isNTFSFilesystem(fsTypeName: fsType, formatDescription: nil)
            // Only query resourceValues when fsType alone is ambiguous; never issue blocking IPC to FUSE/NTFS daemons during heavy disk I/O
            let vals: URLResourceValues? = (isFuseTNFS || knownNTFSByFSType) ? nil : (try? url.resourceValues(forKeys: [
                .volumeLocalizedFormatDescriptionKey,
                .volumeIsReadOnlyKey
            ]))

            let formatDesc = vals?.volumeLocalizedFormatDescription
            let isDiskNTFS = knownNTFSByFSType || isNTFSFilesystem(fsTypeName: fsType, formatDescription: formatDesc)
            guard isDiskNTFS || isFuseTNFS else { continue }

            let itemID: String
            if isFuseTNFS {
                itemID = "fuset:\(mnt)"
            } else {
                guard let partBSD = extractPartitionBSD(from: dev) else { continue }
                // Filter out internal Boot Camp partitions and virtual .dmg disk images
                if Self.isInternalOrVirtualPartition(partBSD) { continue }
                itemID = partBSD
            }

            let isRO = ((flags & MNT_RDONLY) != 0) || (vals?.volumeIsReadOnly == true)
            let blockSize = Double(stat.f_bsize)
            let freeGB = (Double(stat.f_bavail) * blockSize) / 1_000_000_000.0
            let totalGB = (Double(stat.f_blocks) * blockSize) / 1_000_000_000.0

            items.append(NTFSVolumeItem(
                id: itemID,
                name: url.lastPathComponent,
                mountPath: mnt,
                fsSubtype: isFuseTNFS ? "FUSE-T (NFS)" : (formatDesc ?? fsType.uppercased()),
                isReadOnly: isRO,
                freeGB: freeGB,
                totalGB: totalGB
            ))
        }

        return items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public nonisolated static func isInternalOrVirtualPartition(_ partitionBSD: String) -> Bool {
        guard let session = DASessionCreate(kCFAllocatorDefault),
              let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, partitionBSD),
              let desc = DADiskCopyDescription(disk) as? [String: Any] else {
            return false
        }
        if (desc[kDADiskDescriptionDeviceInternalKey as String] as? Bool) == true { return true }
        if let model = (desc[kDADiskDescriptionDeviceModelKey as String] as? String)?.lowercased(),
           model.contains("disk image") {
            return true
        }
        return false
    }

    public func enableReadWrite(for volume: NTFSVolumeItem) {
        guard !isUnmountingForSleep else { return }
        failureCounts[volume.id] = 0
        if busyPartitionID != nil {
            if !remountQueue.contains(where: { $0.id == volume.id }) {
                remountQueue.append(volume)
            }
            return
        }
        performEnableReadWrite(for: volume, isAutomatic: false)
    }

    private func performEnableReadWrite(for volume: NTFSVolumeItem, isAutomatic: Bool) {
        // Silently skip if drive was unplugged or is currently being ejected
        if isAutomatic && (!Self.blockDeviceExists(volume.id) || isSuppressed(partitionBSD: volume.id)) {
            processNextInQueue()
            return
        }
        if detectedDriver == .none {
            statusIsError = true
            statusMessage = tr(
                "Chưa có driver ghi NTFS. Bấm 'Cài 1 chạm' ở trên để tự cài FUSE-T + NTFS-3G miễn phí (không cần Brew hay Recovery).",
                "No NTFS R/W driver found. Click '1-Click Install' above for free kextless FUSE-T + NTFS-3G (no Brew/Recovery)."
            )
            return
        }

        busyPartitionID = volume.id
        statusMessage = tr("Đang mở khóa Đọc/Ghi cho ổ \(volume.name)...", "Remounting \(volume.name) as Read/Write...")
        statusIsError = false

        let partID = volume.id
        let volName = volume.name
        let uid = String(getuid())
        let gid = String(getgid())

        DispatchQueue.global(qos: .userInitiated).async {
            if !PrivilegedHelper.isInstalled || PrivilegedHelper.installedVersion() < PrivilegedHelper.ntfsMinVersion {
                if isAutomatic {
                    // Never ambush the user with an unsolicited admin password modal on background plug-in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.busyPartitionID = nil
                        self.statusIsError = true
                        self.statusMessage = tr(
                            "Cần cập nhật Helper SMC/NTFS lên phiên bản mới (v\(PrivilegedHelper.ntfsMinVersion)). Bấm 'Mở Đọc/Ghi' để nâng cấp 1 lần.",
                            "Hardware/NTFS Helper needs updating to v\(PrivilegedHelper.ntfsMinVersion). Click 'Enable R/W' to upgrade once."
                        )
                    }
                    return
                }
                guard PrivilegedHelper.install() else {
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.busyPartitionID = nil
                        self.statusIsError = true
                        self.statusMessage = tr("Đã huỷ hoặc cài Helper NTFS thất bại.", "NTFS helper installation canceled or failed.")
                        self.processNextInQueue()
                    }
                    return
                }
            }
            let res = PrivilegedHelper.runPowerCommand(["ntfs-rw", partID, volName, uid, gid])
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.busyPartitionID = nil
                self.refresh()
                DiskSpeedManager.shared.refreshIfVisible()
                if res.exitCode == 0 {
                    self.failureCounts[partID] = 0
                    self.statusIsError = false
                    self.statusMessage = isAutomatic
                        ? tr("⚡ Đã tự động mở Đọc/Ghi cho ổ \(volName)!", "⚡ Auto-enabled Read/Write on \(volName)!")
                        : tr("Đã mở khóa Đọc/Ghi trực tiếp cho ổ \(volName)!", "Enabled direct Read/Write on \(volName)!")
                } else if isAutomatic && (res.exitCode == 3 || !Self.blockDeviceExists(partID)) {
                    // Device was unplugged or re-enumerated under a new disk number — silently clear transient message
                    self.statusIsError = false
                    self.statusMessage = nil
                } else if res.exitCode == 5 {
                    // macFUSE installed but kernel/system extension not yet allowed or pending reboot — stop retrying!
                    self.failureCounts[partID] = 99
                    self.statusIsError = true
                    self.statusMessage = res.output
                } else {
                    let prevFails = (self.failureCounts[partID] ?? 0) + 1
                    self.failureCounts[partID] = prevFails
                    self.statusIsError = true
                    self.statusMessage = res.output.isEmpty
                        ? tr("Không thể mount Đọc/Ghi cho \(volName).", "Failed to remount \(volName) as R/W.")
                        : res.output

                    // Automatic 1.8s retry on first transient busy error (e.g. Spotlight indexing on fresh plug-in)
                    if isAutomatic && prevFails == 1 {
                        self.enqueueVolumeForAutoRemount(volume, delayMs: 1800)
                    }
                }
                self.processNextInQueue()
            }
        }
    }

    public func repairDirtyNTFS(for volume: NTFSVolumeItem) {
        guard busyPartitionID == nil else { return }
        busyPartitionID = volume.id
        statusIsError = false
        statusMessage = tr("Đang gỡ khóa Hibernate / sửa lỗi phân vùng \(volume.name)...", "Repairing NTFS dirty bit on \(volume.name)...")
        let partID = volume.id
        let volName = volume.name

        DispatchQueue.global(qos: .userInitiated).async {
            if !PrivilegedHelper.isInstalled || PrivilegedHelper.installedVersion() < PrivilegedHelper.ntfsMinVersion {
                guard PrivilegedHelper.install() else {
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.busyPartitionID = nil
                        self.statusIsError = true
                        self.statusMessage = tr("Đã huỷ hoặc cài Helper NTFS thất bại.", "NTFS helper installation canceled or failed.")
                        self.processNextInQueue()
                    }
                    return
                }
            }
            let res = PrivilegedHelper.runPowerCommand(["ntfs-fix", partID])
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.busyPartitionID = nil
                self.refresh()
                DiskSpeedManager.shared.refreshIfVisible()
                if res.exitCode == 0 {
                    self.failureCounts[partID] = 0
                    self.statusIsError = false
                    self.statusMessage = tr("Đã sửa khóa NTFS cho \(volName). Đang bật lại Đọc/Ghi...", "Repaired \(volName). Enabling Read/Write...")
                    if let updated = self.volumes.first(where: { $0.id == partID }), updated.isReadOnly {
                        self.enableReadWrite(for: updated)
                    }
                } else {
                    self.statusIsError = true
                    self.statusMessage = res.output
                }
                self.processNextInQueue()
            }
        }
    }

    public func openInFinder(_ volume: NTFSVolumeItem) {
        NSWorkspace.shared.open(URL(fileURLWithPath: volume.mountPath))
    }

    public enum NTFSInstallMode: Int, Sendable {
        case macFUSE = 0
        case fuseT = 1
    }

    public nonisolated static let fuseTPkgURL = URL(
        string: "https://github.com/macos-fuse-t/fuse-t/releases/download/1.2.9/fuse-t-macos-installer-1.2.9.pkg"
    )!
    public nonisolated static let macFUSEDmgURL = URL(
        string: "https://github.com/macfuse/macfuse/releases/download/macfuse-5.5.0/macfuse-5.5.0.dmg"
    )!

    public nonisolated static func bundledNTFSBinaries() -> (fuset: URL, macfuse: URL, ntfsfix: URL)? {
        let fm = FileManager.default
        var candidateRoots: [URL] = []
        if let res = Bundle.main.resourceURL {
            candidateRoots.append(res.appendingPathComponent("ntfs"))
        }
        let cwdNTFS = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("Resources/ntfs")
        candidateRoots.append(cwdNTFS)

        for root in candidateRoots {
            let binFuset = root.appendingPathComponent("ntfs-3g")
            let binMacfuse = root.appendingPathComponent("ntfs-3g-macfuse")
            let binFix = root.appendingPathComponent("ntfsfix")
            if fm.fileExists(atPath: binFuset.path),
               fm.fileExists(atPath: binMacfuse.path),
               fm.fileExists(atPath: binFix.path),
               fm.fileExists(atPath: binFix.path + "-macfuse") {
                return (binFuset, binMacfuse, binFix)
            }
        }
        return nil
    }

    public nonisolated static func isFuseTInstalled() -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: "/Library/Application Support/fuse-t")
            || fm.fileExists(atPath: "/Library/Filesystems/fuse-t.fs")
            || fm.fileExists(atPath: "/usr/local/lib/libfuse-t.dylib")
    }

    public nonisolated static func isMacFUSEInstalled() -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: "/Library/Filesystems/macfuse.fs")
            && fm.fileExists(atPath: "/usr/local/lib/libfuse.2.dylib")
    }

    public nonisolated static func buildDirectInstallCommand(
        mode: NTFSInstallMode,
        packagePath: String?,
        binaryPath: String,
        ntfsfixPath: String
    ) -> String {
        func shQuote(_ s: String) -> String {
            "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
        var lines: [String] = ["set -e"]

        // Never leave both FUSE-T and macFUSE active simultaneously (gracefully sync + unmount before stopping daemon)
        if mode == .macFUSE {
            lines.append("/bin/sync >/dev/null 2>&1 || true")
            lines.append("mount | awk -F' on ' '/^fuse-t:\\// && /\\(nfs/ { sub(/ \\(nfs.*/, \"\", $2); print $2 }' | while IFS= read -r MNT; do [ -n \"$MNT\" ] && (/sbin/umount \"$MNT\" >/dev/null 2>&1 || /sbin/umount -f \"$MNT\" >/dev/null 2>&1 || true); done")
            lines.append("/usr/bin/pkill -TERM -f go-nfsv4 >/dev/null 2>&1 || true; sleep 0.3; /usr/bin/pkill -9 -f go-nfsv4 >/dev/null 2>&1 || true")
            lines.append("if [ -x '/Library/Application Support/fuse-t/uninstall.sh' ]; then printf 'Y\\n' | '/Library/Application Support/fuse-t/uninstall.sh' >/dev/null 2>&1 || true; fi")
            lines.append("rm -rf '/Applications/fuse-t.app' '/Library/Application Support/fuse-t' '/Library/Filesystems/fuse-t.fs' /usr/local/lib/libfuse-t.dylib /usr/local/bin/ntfs-3g-fuset '/Library/Application Support/SkyMyMac/ntfs/ntfs-3g-fuset' 2>/dev/null || true")
        } else {
            lines.append("if [ -x '/Library/Filesystems/macfuse.fs/Contents/Resources/uninstall_macfuse.app/Contents/Resources/Scripts/uninstall_macfuse.sh' ]; then '/Library/Filesystems/macfuse.fs/Contents/Resources/uninstall_macfuse.app/Contents/Resources/Scripts/uninstall_macfuse.sh' >/dev/null 2>&1 || true; elif [ -x '/Library/Filesystems/macfuse.fs/Contents/Resources/uninstall_macfuse' ]; then '/Library/Filesystems/macfuse.fs/Contents/Resources/uninstall_macfuse' >/dev/null 2>&1 || true; fi")
            lines.append("rm -rf /usr/local/bin/ntfs-3g-macfuse '/Library/Application Support/SkyMyMac/ntfs/ntfs-3g-macfuse' 2>/dev/null || true")
        }

        // Ensure target system directories have clean root:wheel 0755 permissions to prevent PKInstallErrorDomain 120
        lines.append("mkdir -p /Library/Filesystems /usr/local/bin /usr/local/lib '/Library/Application Support/SkyMyMac/ntfs'")
        lines.append("chown root:wheel '/Library/Application Support/SkyMyMac' '/Library/Application Support/SkyMyMac/ntfs' 2>/dev/null || true")
        lines.append("chmod 755 /Library/Filesystems /usr/local/bin /usr/local/lib '/Library/Application Support/SkyMyMac' '/Library/Application Support/SkyMyMac/ntfs' 2>/dev/null || true")

        if let pkg = packagePath {
            switch mode {
            case .fuseT:
                lines.append("/usr/sbin/pkgutil --check-signature \(shQuote(pkg)) >/dev/null")
                lines.append("/usr/sbin/installer -pkg \(shQuote(pkg)) -target /")
                lines.append("rm -f \(shQuote(pkg))")
            case .macFUSE:
                lines.append("MNT_DIR=$(/usr/bin/mktemp -d /private/tmp/skymymac-macfuse.XXXXXXXX)")
                lines.append("PKG_STAGE=$(/usr/bin/mktemp -d /private/tmp/skymymac-pkgstage.XXXXXXXX)")
                lines.append("chmod 755 \"$MNT_DIR\" \"$PKG_STAGE\"")
                lines.append("trap '/usr/bin/hdiutil detach \"$MNT_DIR\" -force >/dev/null 2>&1 || true; /bin/rm -rf \"$MNT_DIR\" \"$PKG_STAGE\" \(shQuote(pkg)) 2>/dev/null || true' EXIT")
                lines.append("/usr/bin/hdiutil attach \(shQuote(pkg)) -mountpoint \"$MNT_DIR\" -nobrowse -readonly -noautoopen >/dev/null")
                lines.append("PKG_PATH=\"$(find \"$MNT_DIR/Extras\" -maxdepth 1 -name 'macFUSE*.pkg' 2>/dev/null | head -n 1)\"")
                lines.append("if [ -z \"$PKG_PATH\" ]; then PKG_PATH=\"$(find \"$MNT_DIR\" -maxdepth 3 -name '*.pkg' 2>/dev/null | head -n 1)\"; fi")
                lines.append("if [ -z \"$PKG_PATH\" ] || [ ! -e \"$PKG_PATH\" ]; then echo 'ERROR: Không tìm thấy file .pkg trong macFUSE.dmg'; exit 1; fi")
                lines.append("STAGED_PKG=\"$PKG_STAGE/macFUSE.pkg\"")
                lines.append("/bin/cp -p \"$PKG_PATH\" \"$STAGED_PKG\" && chown root:wheel \"$STAGED_PKG\" && chmod 644 \"$STAGED_PKG\"")
                lines.append("/usr/sbin/pkgutil --check-signature \"$STAGED_PKG\" >/dev/null")
                lines.append("/usr/sbin/installer -pkg \"$STAGED_PKG\" -target /")
                lines.append("/usr/bin/hdiutil detach \"$MNT_DIR\" -force >/dev/null 2>&1 || true")
                lines.append("/bin/rm -rf \"$MNT_DIR\" \"$PKG_STAGE\" \(shQuote(pkg)) 2>/dev/null || true")
                lines.append("trap - EXIT")
            }
        }

        let targetName = (mode == .macFUSE) ? "ntfs-3g-macfuse" : "ntfs-3g-fuset"
        let managedDir = "/Library/Application Support/SkyMyMac/ntfs"
        let managedBin = "\(managedDir)/\(targetName)"
        let targetBin = "/usr/local/bin/\(targetName)"
        let selectedFix = mode == .macFUSE ? ntfsfixPath + "-macfuse" : ntfsfixPath

        // Install into SkyMyMac's root-owned directory (immune to user-owned /usr/local/bin) AND maintain /usr/local/bin symlink
        lines.append("/usr/bin/install -o root -g wheel -m 755 \(shQuote(binaryPath)) \(shQuote(managedBin))")
        lines.append("/usr/bin/install -o root -g wheel -m 755 \(shQuote(selectedFix)) \(shQuote(managedDir + "/ntfsfix"))")
        lines.append("ln -sf \(shQuote(managedBin)) \(shQuote(managedDir + "/ntfs-3g"))")
        lines.append("/usr/bin/install -o root -g wheel -m 755 \(shQuote(binaryPath)) \(targetBin)")
        lines.append("/usr/bin/install -o root -g wheel -m 755 \(shQuote(selectedFix)) /usr/local/bin/ntfsfix")
        lines.append("ln -sf \(targetBin) /usr/local/bin/ntfs-3g")
        lines.append("chmod 755 \(targetBin) /usr/local/bin/ntfsfix \(shQuote(managedBin)) \(shQuote(managedDir + "/ntfsfix"))")
        lines.append("xattr -dr com.apple.quarantine \(targetBin) /usr/local/bin/ntfsfix \(shQuote(managedBin)) \(shQuote(managedDir + "/ntfsfix")) 2>/dev/null || true")

        // Re-mount external physical Windows_NTFS partitions only (never touch ExFAT/FAT32)
        lines.append("for DSK in $(/usr/sbin/diskutil list external physical | awk '/Windows_NTFS/ {print $NF}'); do /usr/sbin/diskutil mount \"/dev/$DSK\" >/dev/null 2>&1 || true; done")
        return lines.joined(separator: "\n")
    }

    /// 1-click zero-Brew installer supporting both native local-disk macFUSE (recommended, Recovery enabled) and kext-less FUSE-T (quick mode).
    public func installOpenSourceDriver(mode: NTFSInstallMode = .macFUSE) {
        guard !isInstallingDriver else { return }
        guard let bins = Self.bundledNTFSBinaries() else {
            statusIsError = true
            statusMessage = tr(
                "Không tìm thấy gói ntfs-3g đi kèm trong ứng dụng. Vui lòng tải lại bản phát hành mới nhất.",
                "Bundled ntfs-3g binaries not found inside app bundle. Please re-download the latest release."
            )
            return
        }

        isInstallingDriver = true
        statusIsError = false
        let needPackage = (mode == .macFUSE) ? !Self.isMacFUSEInstalled() : !Self.isFuseTInstalled()
        let modeName = (mode == .macFUSE) ? "macFUSE" : "FUSE-T"

        statusMessage = needPackage
            ? tr("Đang tải \(modeName) chính chủ (không cần Brew)...", "Downloading official \(modeName) (no Brew required)...")
            : tr("Đang chuyển sang \(modeName) + NTFS-3G...", "Switching to \(modeName) + NTFS-3G...")

        Task { @MainActor [weak self] in
            guard let self else { return }
            var downloadedPkgURL: URL?

            do {
                if needPackage {
                    let downloadURL = (mode == .macFUSE) ? Self.macFUSEDmgURL : Self.fuseTPkgURL
                    let ext = (mode == .macFUSE) ? "dmg" : "pkg"
                    let (tempFile, response) = try await URLSession.shared.download(from: downloadURL)
                    if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                        throw NSError(
                            domain: "SkyMyMac.NTFS",
                            code: http.statusCode,
                            userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"]
                        )
                    }
                    // Stage downloaded installer in /private/tmp with 0644 perms so root installd never hits PKInstallErrorDomain 120
                    let dest = URL(fileURLWithPath: "/private/tmp/skymymac-\(modeName.lowercased())-\(UUID().uuidString).\(ext)")
                    try? FileManager.default.removeItem(at: dest)
                    try FileManager.default.moveItem(at: tempFile, to: dest)
                    try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: dest.path)
                    downloadedPkgURL = dest
                }

                self.statusMessage = tr(
                    "Đang cài đặt \(modeName) + NTFS-3G — nhập mật khẩu Mac 1 lần trong hộp thoại hiện ra...",
                    "Installing \(modeName) + NTFS-3G — enter your Mac password once in the prompt..."
                )

                let binURL = (mode == .macFUSE) ? bins.macfuse : bins.fuset
                let shellCmd = Self.buildDirectInstallCommand(
                    mode: mode,
                    packagePath: downloadedPkgURL?.path,
                    binaryPath: binURL.path,
                    ntfsfixPath: bins.ntfsfix.path
                )

                let result: (exitCode: Int32, output: String) = await withCheckedContinuation { continuation in
                    DispatchQueue.global(qos: .userInitiated).async {
                        let scriptURL = FileManager.default.temporaryDirectory
                            .appendingPathComponent("skymymac-ntfs-install-\(UUID().uuidString).sh")
                        let scriptBody = "#!/bin/bash\nexport PATH=/usr/bin:/bin:/usr/sbin:/sbin\n" + shellCmd + "\n"
                        do {
                            try scriptBody.write(to: scriptURL, atomically: true, encoding: .utf8)
                            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)
                        } catch {
                            continuation.resume(returning: (-1, error.localizedDescription))
                            return
                        }
                        let escapedPath = scriptURL.path
                            .replacingOccurrences(of: "\\", with: "\\\\")
                            .replacingOccurrences(of: "\"", with: "\\\"")
                        let appleScript = "do shell script \"/bin/bash \\\"\(escapedPath)\\\"\" with administrator privileges"
                        let proc = Process()
                        let pipe = Pipe()
                        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                        proc.arguments = ["-e", appleScript]
                        proc.standardOutput = pipe
                        proc.standardError = pipe
                        do {
                            try proc.run()
                            let data = pipe.fileHandleForReading.readDataToEndOfFile()
                            proc.waitUntilExit()
                            try? FileManager.default.removeItem(at: scriptURL)
                            let out = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                            continuation.resume(returning: (proc.terminationStatus, out))
                        } catch {
                            try? FileManager.default.removeItem(at: scriptURL)
                            continuation.resume(returning: (-1, error.localizedDescription))
                        }
                    }
                }

                if let pkg = downloadedPkgURL {
                    try? FileManager.default.removeItem(at: pkg)
                }

                self.isInstallingDriver = false
                self.refresh()

                if result.exitCode == 0, self.detectedDriver != .none {
                    self.statusIsError = false
                    if mode == .macFUSE && needPackage {
                        self.statusMessage = tr(
                            "Đã cài macFUSE + NTFS-3G! Nếu macOS hỏi cấp quyền 'Benjamin Fleischer' trong Bảo mật & Quyền riêng tư, hãy bấm Cho phép & khởi động lại Mac.",
                            "Installed macFUSE + NTFS-3G! If macOS prompts to allow 'Benjamin Fleischer' in Privacy & Security, click Allow and restart."
                        )
                    } else {
                        self.statusMessage = tr(
                            "Đã chuyển sang \(modeName) + NTFS-3G! Đang tự mở Đọc/Ghi cho các ổ NTFS...",
                            "Switched to \(modeName) + NTFS-3G! Unlocking NTFS drives..."
                        )
                    }
                    if self.isAutoRemountEnabled {
                        self.failureCounts.removeAll()
                        self.scheduleAutoRemountPasses()
                    }
                } else if result.output.lowercased().contains("user canceled") || result.output.contains("-128") {
                    self.statusIsError = false
                    self.statusMessage = tr(
                        "Đã huỷ cài đặt. Bấm nút cài bất kỳ lúc nào khi bạn sẵn sàng.",
                        "Installation canceled. Click install whenever you're ready."
                    )
                } else {
                    self.statusIsError = true
                    self.statusMessage = result.output.isEmpty
                        ? tr("Cài đặt \(modeName) + NTFS-3G thất bại.", "\(modeName) + NTFS-3G installation failed.")
                        : result.output
                }
            } catch {
                if let pkg = downloadedPkgURL {
                    try? FileManager.default.removeItem(at: pkg)
                }
                self.isInstallingDriver = false
                self.statusIsError = true
                self.statusMessage = tr(
                    "Không tải được \(modeName): \(error.localizedDescription)",
                    "Failed to download \(modeName): \(error.localizedDescription)"
                )
            }
        }
    }

    public func cleanupConflictingFuseT() {
        let cmd = """
        set -e
        /bin/sync >/dev/null 2>&1 || true
        mount | awk -F' on ' '/^fuse-t:\\// && /\\(nfs/ { sub(/ \\(nfs.*/, "", $2); print $2 }' | while IFS= read -r MNT; do [ -n "$MNT" ] && (/sbin/umount "$MNT" >/dev/null 2>&1 || /sbin/umount -f "$MNT" >/dev/null 2>&1 || true); done
        /usr/bin/pkill -TERM -f go-nfsv4 >/dev/null 2>&1 || true; sleep 0.3; /usr/bin/pkill -9 -f go-nfsv4 >/dev/null 2>&1 || true
        if [ -x '/Library/Application Support/fuse-t/uninstall.sh' ]; then printf 'Y\\n' | '/Library/Application Support/fuse-t/uninstall.sh' >/dev/null 2>&1 || true; fi
        rm -rf '/Applications/fuse-t.app' '/Library/Application Support/fuse-t' '/Library/Filesystems/fuse-t.fs' /usr/local/lib/libfuse-t.dylib /usr/local/bin/ntfs-3g-fuset '/Library/Application Support/SkyMyMac/ntfs/ntfs-3g-fuset' 2>/dev/null || true
        """
        DispatchQueue.global(qos: .userInitiated).async {
            let escaped = cmd
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            let proc = Process()
            let pipe = Pipe()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", "do shell script \"\(escaped)\" with administrator privileges"]
            proc.standardOutput = pipe
            proc.standardError = pipe
            try? proc.run()
            let errData = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let exitStatus = proc.terminationStatus
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.failureCounts.removeAll()
                self.refresh()
                if exitStatus == 0 {
                    self.statusIsError = false
                    self.statusMessage = tr(
                        "Đã gỡ sạch FUSE-T cũ để tránh trùng ổ. Nếu macFUSE chưa chạy, hãy bấm 'Mở Bảo mật' → Cho phép → khởi động lại Mac.",
                        "Removed old FUSE-T cleanly. If macFUSE isn't active yet, open Security → Allow → restart Mac."
                    )
                } else if errText.lowercased().contains("user canceled") || errText.contains("-128") {
                    self.statusIsError = false
                    self.statusMessage = tr("Đã huỷ gỡ FUSE-T.", "Canceled FUSE-T cleanup.")
                } else {
                    self.statusIsError = true
                    self.statusMessage = errText.isEmpty ? tr("Gỡ FUSE-T thất bại.", "Failed to remove FUSE-T.") : errText
                }
            }
        }
    }

    public func installOpenSourceDriverInTerminal() {
        installOpenSourceDriver(mode: .macFUSE)
    }
}
