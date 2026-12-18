import Foundation
import AppKit
import SwiftUI
import Combine
import CryptoKit

public struct DuplicateGroupItem: Identifiable, Equatable, Sendable {
    public let id: String // SHA-256 hex
    public let fileSize: Int64
    public var files: [URL]

    public var wastedBytes: Int64 {
        fileSize * Int64(max(0, files.count - 1))
    }
}

public struct JunkCategoryItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let icon: String
    public var sizeBytes: Int64
    public var fileCount: Int
    public var isSelected: Bool
    public let directoryURLs: [URL]

    public init(
        id: String,
        icon: String,
        sizeBytes: Int64 = 0,
        fileCount: Int = 0,
        isSelected: Bool = true,
        directoryURLs: [URL]
    ) {
        self.id = id
        self.icon = icon
        self.sizeBytes = sizeBytes
        self.fileCount = fileCount
        self.isSelected = isSelected
        self.directoryURLs = directoryURLs
    }

    public var sizeFormatted: String {
        SystemCleanerManager.formatBytes(sizeBytes)
    }

    @MainActor
    public var localizedTitle: String {
        switch id {
        case "caches": return tr("Bộ nhớ đệm ứng dụng", "App & Web Caches")
        case "media_cache": return tr("Cache Media & Render", "Media & Render Cache")
        case "logs": return tr("Nhật ký & Báo cáo lỗi", "Logs & Crash Reports")
        case "trash": return tr("Thùng rác hệ thống", "System Trash")
        case "developer": return tr("Dữ liệu rác Xcode", "Xcode DerivedData")
        case "dev_cache": return tr("Cache Dev (npm / pip / Brew / Cargo)", "Dev Caches (npm / pip / Brew / Cargo)")
        case "ai_models": return tr("Model AI (HuggingFace / Ollama)", "AI Models (HuggingFace / Ollama)")
        case "installers": return tr("Bộ cài cũ (.dmg / .pkg)", "Old Installers (.dmg / .pkg)")
        default: return id
        }
    }
}

public struct LeftoverFileItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let categoryName: String
    public let url: URL
    public let sizeBytes: Int64
    public var isSelected: Bool

    public init(id: UUID = UUID(), categoryName: String, url: URL, sizeBytes: Int64, isSelected: Bool = true) {
        self.id = id
        self.categoryName = categoryName
        self.url = url
        self.sizeBytes = sizeBytes
        self.isSelected = isSelected
    }

    public var sizeFormatted: String { SystemCleanerManager.formatBytes(sizeBytes) }
}

public struct InstalledAppItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let bundleID: String
    public let appURL: URL
    public var appSizeBytes: Int64
    public var leftovers: [LeftoverFileItem]
    public var isInspectingLeftovers: Bool

    public init(
        id: String,
        name: String,
        bundleID: String,
        appURL: URL,
        appSizeBytes: Int64,
        leftovers: [LeftoverFileItem] = [],
        isInspectingLeftovers: Bool = false
    ) {
        self.id = id
        self.name = name
        self.bundleID = bundleID
        self.appURL = appURL
        self.appSizeBytes = appSizeBytes
        self.leftovers = leftovers
        self.isInspectingLeftovers = isInspectingLeftovers
    }

    public var totalSizeBytes: Int64 {
        appSizeBytes + leftovers.filter(\.isSelected).reduce(0) { $0 + $1.sizeBytes }
    }

    public var totalSizeFormatted: String { SystemCleanerManager.formatBytes(totalSizeBytes) }
}

public struct LargeFileItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let url: URL
    public let sizeBytes: Int64
    public let modificationDate: Date

    public init(id: UUID = UUID(), name: String, url: URL, sizeBytes: Int64, modificationDate: Date) {
        self.id = id
        self.name = name
        self.url = url
        self.sizeBytes = sizeBytes
        self.modificationDate = modificationDate
    }

    public var sizeFormatted: String { SystemCleanerManager.formatBytes(sizeBytes) }
}

public struct FolderSpaceItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let url: URL
    public let sizeBytes: Int64
    public let isDirectory: Bool

    public var sizeFormatted: String { SystemCleanerManager.formatBytes(sizeBytes) }
}

@MainActor
public final class SystemCleanerManager: ObservableObject, SkyModule {
    public static let shared = SystemCleanerManager()
    public let moduleID = "cleaner"

    @Published public var selectedSection: Int = 0 // 0: Junk, 1: Apps, 2: Large Files
    @Published public var junkCategories: [JunkCategoryItem] = []
    @Published public var isScanningJunk: Bool = false
    @Published public var isCleaningJunk: Bool = false
    @Published public var lastCleanMessage: String?

    @Published public var installedApps: [InstalledAppItem] = []
    @Published public var isScanningApps: Bool = false
    @Published public private(set) var inspectedAppIDs: Set<String> = []

    @Published public var largeFiles: [LargeFileItem] = []
    @Published public var isScanningLargeFiles: Bool = false
    @Published public var minLargeFileMB: Int = 100
    @Published public var largeFileMaxResults: Int = 80
    @Published public var customLargeFileDirectory: URL?
    @Published public private(set) var largeFileScannedCount: Int = 0
    @Published public private(set) var largeFileScanNote: String?
    @Published public private(set) var duplicateGroups: [DuplicateGroupItem] = []
    @Published public private(set) var isScanningDuplicates: Bool = false
    @Published public var duplicateScanDirectory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    @Published public private(set) var folderSpaceItems: [FolderSpaceItem] = []
    @Published public private(set) var isScanningFolderSpace: Bool = false
    @Published public var folderSpaceRoot: URL = FileManager.default.homeDirectoryForCurrentUser
    public var onModalPanelStateChange: ((Bool) -> Void)?

    private final class AtomicTokenBox: @unchecked Sendable {
        private let lock = NSLock()
        private var token: UUID?
        func set(_ value: UUID?) {
            lock.lock(); defer { lock.unlock() }
            token = value
        }
        func matches(_ value: UUID) -> Bool {
            lock.lock(); defer { lock.unlock() }
            return token == value
        }
    }

    private let homeDirectory: URL
    private let trashItemOperation: @Sendable (URL) throws -> Void
    private let largeFileScanTokenBox = AtomicTokenBox()

    private nonisolated func setLargeFileScanToken(_ token: UUID?) {
        largeFileScanTokenBox.set(token)
    }

    private nonisolated func isLargeFileScanActive(_ token: UUID) -> Bool {
        largeFileScanTokenBox.matches(token)
    }

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        trashItemOperation: @escaping @Sendable (URL) throws -> Void = {
            try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
        }
    ) {
        self.homeDirectory = homeDirectory
        self.trashItemOperation = trashItemOperation
    }

    public func start() {}
    public func stop() {}

    public var totalSelectedJunkBytes: Int64 {
        junkCategories.filter(\.isSelected).reduce(0) { $0 + $1.sizeBytes }
    }

    public nonisolated static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useGB, .useKB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: max(0, bytes))
    }

    // MARK: - 1. Junk Scanner

    public func scanJunk() {
        guard !isScanningJunk else { return }
        isScanningJunk = true
        lastCleanMessage = nil
        let home = homeDirectory

        let definitions: [(id: String, icon: String, defaultSelected: Bool, urls: [URL])] = [
            ("caches", "archivebox", true, [home.appendingPathComponent("Library/Caches")]),
            ("media_cache", "film.stack", true, [
                home.appendingPathComponent("Library/Application Support/Adobe/Common/Media Cache Files"),
                home.appendingPathComponent("Library/Application Support/Adobe/Common/Media Cache"),
                home.appendingPathComponent("Library/Application Support/Adobe/Common/Peak Files")
            ]),
            ("logs", "doc.text.magnifyingglass", true, [
                home.appendingPathComponent("Library/Logs")
            ]),
            ("trash", "trash", false, [home.appendingPathComponent(".Trash")]),
            ("developer", "hammer", true, [
                home.appendingPathComponent("Library/Developer/Xcode/DerivedData"),
                home.appendingPathComponent("Library/Developer/CoreSimulator/Caches")
            ]),
            ("dev_cache", "shippingbox", true, [
                home.appendingPathComponent(".npm/_cacache"),
                home.appendingPathComponent(".cache/uv"),
                home.appendingPathComponent(".gradle/caches"),
                home.appendingPathComponent(".cargo/registry/cache")
            ]),
            ("ai_models", "cpu", false, [
                home.appendingPathComponent(".cache/huggingface/hub"),
                home.appendingPathComponent(".ollama/models")
            ]),
            ("installers", "opticaldisc", false, [
                home.appendingPathComponent("Downloads")
            ])
        ]

        DispatchQueue.global(qos: .userInitiated).async {
            var results: [JunkCategoryItem] = []
            for def in definitions {
                var totalBytes: Int64 = 0
                var count = 0
                if def.id == "installers" {
                    let dlStats = Self.measureInstallerFiles(in: def.urls[0])
                    totalBytes = dlStats.bytes
                    count = dlStats.files
                } else {
                    for url in def.urls {
                        let stats = Self.measureDirectory(at: url)
                        totalBytes += stats.bytes
                        count += stats.files
                    }
                }
                results.append(JunkCategoryItem(
                    id: def.id,
                    icon: def.icon,
                    sizeBytes: totalBytes,
                    fileCount: count,
                    isSelected: def.defaultSelected && totalBytes > 0,
                    directoryURLs: def.urls
                ))
            }
            Task { @MainActor [weak self] in
                self?.junkCategories = results
                self?.isScanningJunk = false
            }
        }
    }

    public func cleanSelectedJunk() {
        guard !isCleaningJunk else { return }
        let selected = junkCategories.filter { $0.isSelected && $0.sizeBytes > 0 }
        guard !selected.isEmpty else { return }

        isCleaningJunk = true
        let trash = trashItemOperation
        DispatchQueue.global(qos: .userInitiated).async {
            var freedBytes: Int64 = 0
            var failedCount = 0
            let fm = FileManager.default
            for cat in selected {
                for dirURL in cat.directoryURLs {
                    guard let children = try? fm.contentsOfDirectory(
                        at: dirURL,
                        includingPropertiesForKeys: [.totalFileAllocatedSizeKey],
                        options: []
                    ) else { continue }
                    for child in children {
                        if cat.id == "installers" {
                            let ext = child.pathExtension.lowercased()
                            guard ext == "dmg" || ext == "pkg" else { continue }
                        }
                        let size = Self.measureDirectory(at: child).bytes
                        if cat.id == "trash" {
                            if (try? fm.removeItem(at: child)) != nil {
                                freedBytes += size
                            } else {
                                failedCount += 1
                            }
                        } else {
                            // Never silently fall back to permanent fm.removeItem if trashing fails.
                            if (try? trash(child)) != nil {
                                freedBytes += size
                            } else {
                                failedCount += 1
                            }
                        }
                    }
                }
            }
            let skipped = failedCount
            Task { @MainActor [weak self] in
                self?.isCleaningJunk = false
                let base = tr("Đã giải phóng ", "Freed ") + Self.formatBytes(freedBytes)
                self?.lastCleanMessage = skipped == 0
                    ? base
                    : base + tr(" (bỏ qua \(skipped) mục đang bị khoá).", " (skipped \(skipped) locked item(s)).")
                self?.scanJunk()
            }
        }
    }

    // MARK: - 2. Smart App Uninstaller

    public func scanInstalledApps(applicationsDir: URL = URL(fileURLWithPath: "/Applications")) {
        guard !isScanningApps else { return }
        isScanningApps = true

        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let urls = (try? fm.contentsOfDirectory(
                at: applicationsDir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )) ?? []

            var apps: [InstalledAppItem] = []
            for url in urls where url.pathExtension == "app" {
                let bundle = Bundle(url: url)
                let bundleID = bundle?.bundleIdentifier ?? url.deletingPathExtension().lastPathComponent
                let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                let size = Self.measureDirectory(at: url).bytes
                apps.append(InstalledAppItem(
                    id: bundleID + "|" + url.path,
                    name: name,
                    bundleID: bundleID,
                    appURL: url,
                    appSizeBytes: size
                ))
            }
            apps.sort { $0.appSizeBytes > $1.appSizeBytes }
            Task { @MainActor [weak self] in
                self?.installedApps = apps
                self?.isScanningApps = false
            }
        }
    }

    public func inspectLeftovers(for app: InstalledAppItem) {
        guard let idx = installedApps.firstIndex(where: { $0.id == app.id }) else { return }
        installedApps[idx].isInspectingLeftovers = true
        let home = homeDirectory
        let bundleID = app.bundleID
        let appName = app.name

        DispatchQueue.global(qos: .userInitiated).async {
            let found = Self.findLeftovers(bundleID: bundleID, appName: appName, homeDirectory: home)
            Task { @MainActor [weak self] in
                guard let self, let currentIdx = self.installedApps.firstIndex(where: { $0.id == app.id }) else { return }
                self.installedApps[currentIdx].leftovers = found
                self.installedApps[currentIdx].isInspectingLeftovers = false
                self.inspectedAppIDs.insert(app.id)
            }
        }
    }

    public func toggleLeftoverSelection(appID: String, itemID: UUID) {
        guard let aIdx = installedApps.firstIndex(where: { $0.id == appID }),
              let lIdx = installedApps[aIdx].leftovers.firstIndex(where: { $0.id == itemID }) else { return }
        installedApps[aIdx].leftovers[lIdx].isSelected.toggle()
    }

    public func deleteLeftover(for app: InstalledAppItem, item: LeftoverFileItem) {
        let trash = trashItemOperation
        DispatchQueue.global(qos: .userInitiated).async {
            var errorText: String?
            do {
                try trash(item.url)
            } catch {
                errorText = error.localizedDescription
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let err = errorText {
                    self.lastCleanMessage = tr("Không thể đưa \(item.url.lastPathComponent) vào Thùng rác: ", "Could not trash \(item.url.lastPathComponent): ") + err
                    return
                }
                if let aIdx = self.installedApps.firstIndex(where: { $0.id == app.id }) {
                    self.installedApps[aIdx].leftovers.removeAll { $0.id == item.id }
                }
                self.lastCleanMessage = tr(
                    "Đã đưa \(item.url.lastPathComponent) (\(item.sizeFormatted)) vào Thùng rác.",
                    "Moved \(item.url.lastPathComponent) (\(item.sizeFormatted)) to Trash."
                )
            }
        }
    }

    public func cleanSelectedLeftovers(for app: InstalledAppItem) {
        let selected = app.leftovers.filter(\.isSelected)
        guard !selected.isEmpty else { return }
        let trash = trashItemOperation
        DispatchQueue.global(qos: .userInitiated).async {
            var freed: Int64 = 0
            var removedIDs = Set<UUID>()
            var failed = 0
            for item in selected {
                if (try? trash(item.url)) != nil {
                    freed += item.sizeBytes
                    removedIDs.insert(item.id)
                } else {
                    failed += 1
                }
            }
            let failedCount = failed
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let aIdx = self.installedApps.firstIndex(where: { $0.id == app.id }) {
                    self.installedApps[aIdx].leftovers.removeAll { removedIDs.contains($0.id) }
                }
                let base = tr(
                    "Đã đưa \(Self.formatBytes(freed)) rác của \(app.name) vào Thùng rác.",
                    "Moved \(Self.formatBytes(freed)) leftovers for \(app.name) to Trash."
                )
                self.lastCleanMessage = failedCount == 0
                    ? base
                    : base + tr(" (\(failedCount) mục không xoá được).", " (\(failedCount) item(s) could not be trashed).")
            }
        }
    }

    public func uninstallApp(_ app: InstalledAppItem) {
        if let selfBundle = Bundle.main.bundleIdentifier,
           !selfBundle.isEmpty,
           app.bundleID.caseInsensitiveCompare(selfBundle) == .orderedSame {
            lastCleanMessage = tr("Không thể tự gỡ SkyMyMac khi ứng dụng đang chạy.", "Cannot uninstall SkyMyMac while it is running.")
            return
        }
        if !app.bundleID.isEmpty,
           !NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty {
            lastCleanMessage = tr("Hãy thoát ứng dụng \(app.name) trước khi gỡ để tránh lỗi dữ liệu.", "Please quit \(app.name) before uninstalling.")
            return
        }
        let trash = trashItemOperation
        DispatchQueue.global(qos: .userInitiated).async {
            // Do not remove user data if the application itself could not be removed.
            do {
                try trash(app.appURL)
            } catch {
                let detail = error.localizedDescription
                Task { @MainActor [weak self] in
                    self?.lastCleanMessage = tr("Không thể gỡ \(app.name): ", "Could not uninstall \(app.name): ") + detail
                }
                return
            }
            var failedLeftovers = 0
            for item in app.leftovers where item.isSelected {
                do { try trash(item.url) }
                catch { failedLeftovers += 1 }
            }
            let failureCount = failedLeftovers
            Task { @MainActor [weak self] in
                self?.installedApps.removeAll { $0.id == app.id }
                self?.lastCleanMessage = failureCount == 0
                    ? tr("Đã chuyển \(app.name) vào Thùng rác.", "Moved \(app.name) to Trash.")
                    : tr("Đã gỡ \(app.name), nhưng không xoá được \(failureCount) mục dữ liệu dư.", "Uninstalled \(app.name), but could not remove \(failureCount) leftover item(s).")
            }
        }
    }

    public nonisolated static func findLeftovers(
        bundleID: String,
        appName: String,
        homeDirectory: URL
    ) -> [LeftoverFileItem] {
        let library = homeDirectory.appendingPathComponent("Library")
        let searchRoots: [(label: String, url: URL)] = [
            ("Application Support", library.appendingPathComponent("Application Support")),
            ("Caches", library.appendingPathComponent("Caches")),
            ("Preferences", library.appendingPathComponent("Preferences")),
            ("Saved State", library.appendingPathComponent("Saved Application State")),
            ("Containers", library.appendingPathComponent("Containers")),
            ("Group Containers", library.appendingPathComponent("Group Containers")),
            ("Logs", library.appendingPathComponent("Logs"))
        ]

        let fm = FileManager.default
        let lowerBundle = bundleID.lowercased()
        let lowerName = appName.lowercased()
        var results: [LeftoverFileItem] = []

        for root in searchRoots {
            guard let contents = try? fm.contentsOfDirectory(at: root.url, includingPropertiesForKeys: nil, options: []) else {
                continue
            }
            for itemURL in contents {
                let itemName = itemURL.lastPathComponent.lowercased()
                // Only known exact names belong to this app. Prefix/substring matches can
                // include a different app (e.g. com.example.demo2 or com.example.demo.pro).
                let bundleFileName: String
                switch root.label {
                case "Preferences": bundleFileName = lowerBundle + ".plist"
                case "Saved State": bundleFileName = lowerBundle + ".savedstate"
                default: bundleFileName = lowerBundle
                }
                let matchesBundle = !lowerBundle.isEmpty && itemName == bundleFileName
                let matchesName = lowerName.count >= 3 && itemName == lowerName
                if matchesBundle || matchesName {
                    let size = measureDirectory(at: itemURL).bytes
                    results.append(LeftoverFileItem(
                        categoryName: root.label,
                        url: itemURL,
                        sizeBytes: size,
                        isSelected: root.label != "Group Containers"
                    ))
                }
            }
        }
        return results.sorted { $0.sizeBytes > $1.sizeBytes }
    }

    // MARK: - 3. Large Files Finder

    public func pickLargeFileDirectory() {
        onModalPanelStateChange?(true)
        defer { onModalPanelStateChange?(false) }
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = tr("Chọn thư mục", "Select Folder")
        panel.message = tr("Chọn thư mục hoặc ổ cứng cần quét tìm tệp dung lượng lớn", "Choose a folder or external drive to scan for large files")
        if panel.runModal() == .OK, let url = panel.url {
            customLargeFileDirectory = url
            scanLargeFiles()
        }
    }

    public func resetLargeFileDirectory() {
        customLargeFileDirectory = nil
    }

    public func cancelLargeFileScan() {
        setLargeFileScanToken(nil)
        isScanningLargeFiles = false
        largeFileScanNote = tr("Đã dừng quét (hiển thị các tệp đã tìm thấy).", "Scan stopped (showing files found so far).")
    }

    public func scanLargeFiles(directories: [URL]? = nil) {
        guard !isScanningLargeFiles else { return }
        let token = UUID()
        setLargeFileScanToken(token)
        isScanningLargeFiles = true
        largeFileScannedCount = 0
        largeFileScanNote = nil

        let thresholdBytes = Int64(minLargeFileMB) * 1024 * 1024
        let maxResults = max(20, min(500, largeFileMaxResults))
        let targets: [URL]
        if let directories {
            targets = directories
        } else if let custom = customLargeFileDirectory {
            targets = [custom]
        } else {
            targets = [
                homeDirectory.appendingPathComponent("Downloads"),
                homeDirectory.appendingPathComponent("Movies"),
                homeDirectory.appendingPathComponent("Documents")
            ]
        }

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let fm = FileManager.default
            var topItems: [LargeFileItem] = []
            var smallestKept: Int64 = 0
            let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
            let skipDirNames: Set<String> = ["node_modules", ".git", "DerivedData", ".Trash", "System", ".Spotlight-V100", ".fseventsd"]
            var scanned = 0
            let maxFilesToVisit = 200_000
            var hitCap = false
            var lastPublish = CFAbsoluteTimeGetCurrent()

            outer: for dir in targets {
                guard let enumerator = fm.enumerator(
                    at: dir,
                    includingPropertiesForKeys: keys,
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]
                ) else { continue }

                for case let fileURL as URL in enumerator {
                    if scanned % 250 == 0 {
                        guard let self, self.isLargeFileScanActive(token) else { break outer }
                    }

                    scanned += 1
                    if scanned >= maxFilesToVisit {
                        hitCap = true
                        break outer
                    }

                    if skipDirNames.contains(fileURL.lastPathComponent) {
                        if (try? fileURL.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                            enumerator.skipDescendants()
                            continue
                        }
                    }

                    if let values = try? fileURL.resourceValues(forKeys: Set(keys)),
                       values.isRegularFile == true,
                       let size = values.fileSize,
                       Int64(size) >= thresholdBytes {
                        let byteSize = Int64(size)
                        if topItems.count < maxResults || byteSize > smallestKept {
                            topItems.append(LargeFileItem(
                                name: fileURL.lastPathComponent,
                                url: fileURL,
                                sizeBytes: byteSize,
                                modificationDate: values.contentModificationDate ?? Date()
                            ))
                            if topItems.count > maxResults * 2 {
                                topItems.sort { $0.sizeBytes > $1.sizeBytes }
                                topItems = Array(topItems.prefix(maxResults))
                                smallestKept = topItems.last?.sizeBytes ?? 0
                            }
                        }
                    }

                    let now = CFAbsoluteTimeGetCurrent()
                    if now - lastPublish >= 0.25 {
                        lastPublish = now
                        let snapshotCount = scanned
                        let snapshotItems = topItems.sorted { $0.sizeBytes > $1.sizeBytes }.prefix(maxResults)
                        DispatchQueue.main.async { [weak self] in
                            guard let self, self.isLargeFileScanActive(token) else { return }
                            self.largeFileScannedCount = snapshotCount
                            self.largeFiles = Array(snapshotItems)
                        }
                    }
                }
            }

            topItems.sort { $0.sizeBytes > $1.sizeBytes }
            let finalItems = Array(topItems.prefix(maxResults))
            let finalScanned = scanned
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if self.isLargeFileScanActive(token) {
                    self.setLargeFileScanToken(nil)
                    self.largeFiles = finalItems
                    self.largeFileScannedCount = finalScanned
                    self.isScanningLargeFiles = false
                    if hitCap {
                        self.largeFileScanNote = tr(
                            "Đã quét tối đa \(maxFilesToVisit) tệp để tránh treo máy; hiển thị Top \(finalItems.count) tệp lớn nhất.",
                            "Stopped at \(maxFilesToVisit) files to keep UI responsive; showing top \(finalItems.count) largest files."
                        )
                    }
                }
            }
        }
    }

    public func trashLargeFile(_ item: LargeFileItem) {
        do {
            try trashItemOperation(item.url)
            largeFiles.removeAll { $0.id == item.id }
            lastCleanMessage = tr("Đã chuyển \(item.name) vào Thùng rác.", "Moved \(item.name) to Trash.")
        } catch {
            lastCleanMessage = tr("Không thể xoá \(item.name): ", "Could not delete \(item.name): ") + error.localizedDescription
        }
    }

    // MARK: - Directory Size Helper

    private nonisolated static func measureInstallerFiles(in dir: URL) -> (bytes: Int64, files: Int) {
        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return (0, 0) }
        var total: Int64 = 0
        var count = 0
        for child in children {
            let ext = child.pathExtension.lowercased()
            guard ext == "dmg" || ext == "pkg" else { continue }
            if let vals = try? child.resourceValues(forKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]),
               vals.isRegularFile == true {
                total += Int64(vals.totalFileAllocatedSize ?? vals.fileSize ?? 0)
                count += 1
            }
        }
        return (total, count)
    }

    public nonisolated static func measureDirectory(at url: URL) -> (bytes: Int64, files: Int) {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            return (0, 0)
        }
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        if !isDir.boolValue {
            let vals = try? url.resourceValues(forKeys: Set(keys))
            let sz = Int64(vals?.totalFileAllocatedSize ?? vals?.fileSize ?? 0)
            return (sz, 1)
        }

        var totalBytes: Int64 = 0
        var fileCount = 0
        guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: keys, options: []) else {
            return (0, 0)
        }
        for case let fileURL as URL in enumerator {
            guard let vals = try? fileURL.resourceValues(forKeys: Set(keys)),
                  vals.isRegularFile == true else { continue }
            totalBytes += Int64(vals.totalFileAllocatedSize ?? vals.fileSize ?? 0)
            fileCount += 1
        }
        return (totalBytes, fileCount)
    }

    // MARK: - Duplicate Finder

    public func pickDuplicateDirectory() {
        onModalPanelStateChange?(true)
        defer { onModalPanelStateChange?(false) }
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = duplicateScanDirectory
        panel.prompt = tr("Chọn thư mục quét trùng", "Select Folder")
        if panel.runModal() == .OK, let url = panel.url {
            duplicateScanDirectory = url
        }
    }

    public func scanDuplicates(in directory: URL? = nil) {
        guard !isScanningDuplicates else { return }
        let targetDir = directory ?? duplicateScanDirectory
        isScanningDuplicates = true
        duplicateGroups = []
        lastCleanMessage = nil

        DispatchQueue.global(qos: .userInitiated).async {
            let groups = Self.findDuplicateGroups(in: targetDir)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isScanningDuplicates = false
                self.duplicateGroups = groups
                let extraCount = groups.reduce(0) { $0 + max(0, $1.files.count - 1) }
                let wasted = groups.reduce(Int64(0)) { $0 + $1.wastedBytes }
                if extraCount > 0 {
                    self.lastCleanMessage = tr(
                        "Tìm thấy \(groups.count) nhóm trùng (\(extraCount) bản thừa • \(Self.formatBytes(wasted))).",
                        "Found \(groups.count) duplicate groups (\(extraCount) extra • \(Self.formatBytes(wasted)))."
                    )
                } else {
                    self.lastCleanMessage = tr("Không tìm thấy tệp/ảnh trùng lặp trong thư mục này.", "No duplicate files found in this folder.")
                }
            }
        }
    }

    public func trashDuplicateFile(_ url: URL, in groupID: String) {
        do {
            try trashItemOperation(url)
            if let idx = duplicateGroups.firstIndex(where: { $0.id == groupID }) {
                duplicateGroups[idx].files.removeAll { $0 == url }
                if duplicateGroups[idx].files.count <= 1 {
                    duplicateGroups.remove(at: idx)
                }
            }
            lastCleanMessage = tr("Đã chuyển \(url.lastPathComponent) vào Thùng rác.", "Moved \(url.lastPathComponent) to Trash.")
        } catch {
            lastCleanMessage = tr("Không thể xoá: ", "Delete failed: ") + error.localizedDescription
        }
    }

    public func trashAllExtraDuplicates() {
        let snapshot = duplicateGroups
        guard !snapshot.isEmpty else { return }
        let trash = trashItemOperation
        DispatchQueue.global(qos: .userInitiated).async {
            var trashed = 0
            var failed = 0
            var freed: Int64 = 0
            var remainingGroups: [DuplicateGroupItem] = []

            for group in snapshot {
                var keptFiles: [URL] = []
                if let first = group.files.first {
                    keptFiles.append(first)
                }
                for extra in group.files.dropFirst() {
                    if (try? trash(extra)) != nil {
                        trashed += 1
                        freed += group.fileSize
                    } else {
                        failed += 1
                        keptFiles.append(extra)
                    }
                }
                if keptFiles.count >= 2 {
                    var updated = group
                    updated.files = keptFiles
                    remainingGroups.append(updated)
                }
            }

            let finalTrashed = trashed
            let finalFailed = failed
            let finalFreed = freed
            let finalRemaining = remainingGroups
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.duplicateGroups = finalRemaining
                let base = tr(
                    "Đã đưa \(finalTrashed) bản trùng vào Thùng rác (giải phóng \(Self.formatBytes(finalFreed))).",
                    "Trashed \(finalTrashed) duplicate(s) (freed \(Self.formatBytes(finalFreed)))."
                )
                self.lastCleanMessage = finalFailed == 0
                    ? base
                    : base + tr(" (\(finalFailed) tệp không xoá được).", " (\(finalFailed) item(s) could not be trashed).")
            }
        }
    }

    /// Groups exact duplicate files inside `directory` by file size + SHA-256 hash.
    /// Skips hardlinks sharing the same underlying file resource identifier (inode).
    public nonisolated static func findDuplicateGroups(in directory: URL, minBytes: Int64 = 1024) -> [DuplicateGroupItem] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .fileResourceIdentifierKey]
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        var bySize: [Int64: [URL]] = [:]
        var seenInodes: [NSObject] = []
        var seenInodeHashes = Set<Int>()
        var scanned = 0
        for case let fileURL as URL in enumerator {
            if scanned >= 12000 { break }
            guard let vals = try? fileURL.resourceValues(forKeys: Set(keys)),
                  vals.isRegularFile == true,
                  vals.isSymbolicLink != true,
                  let sz = vals.fileSize,
                  Int64(sz) >= minBytes else { continue }
            if let resID = vals.fileResourceIdentifier as? NSObject {
                let h = resID.hash
                if seenInodeHashes.contains(h), seenInodes.contains(where: { $0.isEqual(resID) }) {
                    continue
                }
                seenInodeHashes.insert(h)
                seenInodes.append(resID)
            }
            scanned += 1
            bySize[Int64(sz), default: []].append(fileURL)
        }

        var byHash: [String: (size: Int64, urls: [URL])] = [:]
        for (sz, urls) in bySize where urls.count >= 2 {
            for url in urls {
                guard let digest = sha256Hex(of: url) else { continue }
                let key = "\(sz):\(digest)"
                if var entry = byHash[key] {
                    entry.urls.append(url)
                    byHash[key] = entry
                } else {
                    byHash[key] = (sz, [url])
                }
            }
        }

        return byHash.compactMap { key, val in
            guard val.urls.count >= 2 else { return nil }
            let sorted = val.urls.sorted { $0.path < $1.path }
            return DuplicateGroupItem(id: key, fileSize: val.size, files: sorted)
        }
        .sorted { $0.wastedBytes > $1.wastedBytes }
    }

    private nonisolated static func sha256Hex(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = (try? handle.read(upToCount: 256 * 1024)) ?? Data()
            if chunk.isEmpty { return false }
            hasher.update(data: chunk)
            return true
        }) {}
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - 5. Folder Space Analyzer (Kleaner-style Tree)

    public func scanFolderSpace(at root: URL? = nil) {
        guard !isScanningFolderSpace else { return }
        let target = root ?? folderSpaceRoot
        folderSpaceRoot = target
        isScanningFolderSpace = true

        DispatchQueue.global(qos: .userInitiated).async {
            let items = Self.measureTopChildren(in: target)
            Task { @MainActor [weak self] in
                self?.folderSpaceItems = items
                self?.isScanningFolderSpace = false
            }
        }
    }

    public func navigateFolderSpaceUp() {
        let parent = folderSpaceRoot.deletingLastPathComponent()
        guard parent.path != folderSpaceRoot.path else { return }
        scanFolderSpace(at: parent)
    }

    public nonisolated static func isProtectedPath(_ url: URL, homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let standardized = url.standardizedFileURL.resolvingSymlinksInPath().path
        let home = homeDirectory.standardizedFileURL.resolvingSymlinksInPath().path
        let protectedExact: Set<String> = [
            "/", "/System", "/Applications", "/Library", "/Users", "/usr", "/bin", "/sbin", "/private", "/Volumes",
            home,
            home + "/Library",
            home + "/Desktop",
            home + "/Documents",
            home + "/Pictures",
            home + "/Movies",
            home + "/Downloads",
            home + "/Music",
            home + "/Applications"
        ]
        if protectedExact.contains(standardized) { return true }
        if standardized.hasPrefix("/System/") { return true }
        return false
    }

    public func trashFolderSpaceItem(_ item: FolderSpaceItem) {
        if Self.isProtectedPath(item.url, homeDirectory: homeDirectory) {
            lastCleanMessage = tr(
                "Đã chặn xoá thư mục hệ thống/quan trọng: \(item.name).",
                "Blocked trashing protected system/user folder: \(item.name)."
            )
            return
        }
        do {
            try trashItemOperation(item.url)
            folderSpaceItems.removeAll { $0.id == item.id }
            lastCleanMessage = tr(
                "Đã đưa \(item.name) (\(item.sizeFormatted)) vào Thùng rác.",
                "Moved \(item.name) (\(item.sizeFormatted)) to Trash."
            )
        } catch {
            lastCleanMessage = tr("Không thể xóa \(item.name): \(error.localizedDescription)", "Could not trash \(item.name): \(error.localizedDescription)")
        }
    }

    public nonisolated static func measureTopChildren(in directory: URL) -> [FolderSpaceItem] {
        let fm = FileManager.default
        let protectedNames: Set<String> = ["CloudDocs", "Mobile Documents", "Google Drive", "Dropbox", "OneDrive"]
        guard let children = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var results: [FolderSpaceItem] = []
        for child in children {
            if protectedNames.contains(child.lastPathComponent) { continue }
            guard let vals = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileSizeKey]),
                  vals.isSymbolicLink != true else { continue }
            let isDir = vals.isDirectory == true
            let sz: Int64
            if isDir {
                sz = measureDirectory(at: child).bytes
            } else {
                sz = Int64(vals.totalFileAllocatedSize ?? vals.fileSize ?? 0)
            }
            if sz > 0 {
                results.append(FolderSpaceItem(
                    id: child.path,
                    name: child.lastPathComponent,
                    url: child,
                    sizeBytes: sz,
                    isDirectory: isDir
                ))
            }
        }
        return results.sorted { $0.sizeBytes > $1.sizeBytes }.prefix(30).map { $0 }
    }
}
