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

    @Published public private(set) var detectedDriver: NTFSDriverKind = .none
    @Published public private(set) var volumes: [NTFSVolumeItem] = []
    @Published public private(set) var busyPartitionID: String?
    @Published public private(set) var statusMessage: String?
    @Published public private(set) var statusIsError: Bool = false

    private var mountObserver: NSObjectProtocol?
    private var unmountObserver: NSObjectProtocol?
    private var daSession: DASession?
    private var remountQueue: [NTFSVolumeItem] = []
    private var failureCounts: [String: Int] = [:]
    private var suppressedWholeDisksUntil: [String: Date] = [:]
    private var pendingPassTask: Task<Void, Never>?

    private init() {
        if UserDefaults.standard.object(forKey: "skymymac_ntfs_auto_rw") != nil {
            self.isAutoRemountEnabled = UserDefaults.standard.bool(forKey: "skymymac_ntfs_auto_rw")
        } else {
            self.isAutoRemountEnabled = true
        }
        refreshDriverStatus()
    }

    public func start() {
        refresh()
        startDiskArbitrationSession()

        let nc = NSWorkspace.shared.notificationCenter
        mountObserver = nc.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleAutoRemountPasses()
            }
        }
        unmountObserver = nc.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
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
            DASessionUnscheduleFromRunLoop(session, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            daSession = nil
        }
        let nc = NSWorkspace.shared.notificationCenter
        if let mountObserver { nc.removeObserver(mountObserver); self.mountObserver = nil }
        if let unmountObserver { nc.removeObserver(unmountObserver); self.unmountObserver = nil }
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
            scheduleAutoRemountPasses()
        }
    }

    /// Runs staggered checks (0.5s, 1.6s, 3.2s) after a disk event so FSKit / Spotlight / USB spin-up delays never miss a new drive.
    private func scheduleAutoRemountPasses() {
        pendingPassTask?.cancel()
        pendingPassTask = Task { @MainActor [weak self] in
            for delayNs: UInt64 in [500_000_000, 1_100_000_000, 1_600_000_000] {
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled, let self else { return }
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
        let activeIDs = Set(volumes.map(\.id))
        failureCounts = failureCounts.filter { activeIDs.contains($0.key) }

        // Auto-clear stale error messages from unplugged/old drives when all current NTFS volumes are healthy R/W
        if statusIsError, !volumes.contains(where: \.isReadOnly), detectedDriver != .none {
            statusIsError = false
            statusMessage = nil
        }
    }

    private func enqueueAllReadOnlyVolumes() {
        guard isAutoRemountEnabled, detectedDriver != .none else { return }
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
        let ntfs3gPaths = [
            "/usr/local/bin/ntfs-3g",
            "/opt/homebrew/bin/ntfs-3g",
            "/opt/homebrew/sbin/ntfs-3g",
            "/usr/local/sbin/ntfs-3g"
        ]
        let hasNTFS3G = ntfs3gPaths.contains { fm.isExecutableFile(atPath: $0) }
        if hasNTFS3G {
            if fm.fileExists(atPath: "/Library/Filesystems/fuse-t.fs") || fm.fileExists(atPath: "/Library/Application Support/fuse-t") {
                return .fuseT
            }
            if fm.fileExists(atPath: "/Library/Filesystems/macfuse.fs") {
                return .macFUSE
            }
            return .fuseT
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
            let vals = try? url.resourceValues(forKeys: [
                .volumeLocalizedFormatDescriptionKey,
                .volumeAvailableCapacityForImportantUsageKey,
                .volumeAvailableCapacityKey,
                .volumeTotalCapacityKey,
                .volumeIsReadOnlyKey
            ])

            let formatDesc = vals?.volumeLocalizedFormatDescription
            guard isNTFSFilesystem(fsTypeName: fsType, formatDescription: formatDesc) else { continue }
            guard let partBSD = extractPartitionBSD(from: dev) else { continue }

            let isRO = ((flags & MNT_RDONLY) != 0) || (vals?.volumeIsReadOnly == true)
            let blockSize = Double(stat.f_bsize)
            let fallbackFree = (Double(stat.f_bavail) * blockSize) / 1_000_000_000.0
            let fallbackTotal = (Double(stat.f_blocks) * blockSize) / 1_000_000_000.0
            let freeBytes = vals?.volumeAvailableCapacityForImportantUsage ?? Int64(vals?.volumeAvailableCapacity ?? 0)
            let totalBytes = Int64(vals?.volumeTotalCapacity ?? 0)

            items.append(NTFSVolumeItem(
                id: partBSD,
                name: url.lastPathComponent,
                mountPath: mnt,
                fsSubtype: formatDesc ?? fsType.uppercased(),
                isReadOnly: isRO,
                freeGB: freeBytes > 0 ? Double(freeBytes) / 1_000_000_000.0 : fallbackFree,
                totalGB: totalBytes > 0 ? Double(totalBytes) / 1_000_000_000.0 : fallbackTotal
            ))
        }

        return items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func enableReadWrite(for volume: NTFSVolumeItem) {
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
                "Chưa có driver ghi NTFS. Bấm 'Cài qua Brew' bên dưới để cài miễn phí (không cần vào Recovery).",
                "No NTFS R/W driver found. Click 'Install via Brew' below."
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
                _ = PrivilegedHelper.install()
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
                _ = PrivilegedHelper.install()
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

    public func installOpenSourceDriverInTerminal() {
        let script = """
        tell application "Terminal"
            activate
            do script "brew tap gromgit/fuse && brew install --cask fuse-t && brew install ntfs-3g-mac && echo '✅ Đã cài xong FUSE-T + NTFS-3G cho SkyMyMac!'"
        end tell
        """
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script]
        try? proc.run()
    }
}
