import Foundation
import AppKit

@MainActor
public final class QuickActionsManager: ObservableObject, SkyModule {
    public static let shared = QuickActionsManager()
    public let moduleID = "quick_actions"

    @Published public private(set) var showHiddenFiles: Bool = false
    @Published public var statusMessage: String?

    private init() {
        refreshHiddenFilesState()
    }

    public func start() {}
    public func stop() {}

    public func refreshHiddenFilesState() {
        let domain = UserDefaults(suiteName: "com.apple.finder")
        showHiddenFiles = domain?.bool(forKey: "AppleShowAllFiles") ?? false
    }

    public func toggleHiddenFiles() {
        let next = !showHiddenFiles
        showHiddenFiles = next
        runTool("/usr/bin/defaults", args: ["write", "com.apple.finder", "AppleShowAllFiles", "-bool", next ? "true" : "false"]) { [weak self] in
            self?.restartFinder()
            self?.statusMessage = next
                ? tr("Đã hiện file ẩn trong Finder.", "Hidden files shown in Finder.")
                : tr("Đã ẩn file hệ thống trong Finder.", "Hidden files hidden in Finder.")
        }
    }

    public func flushDNSCache() {
        runTool("/usr/bin/dscacheutil", args: ["-flushcache"]) { [weak self] in
            self?.statusMessage = tr("Đã làm sạch bộ nhớ đệm DNS.", "DNS cache flushed.")
        }
    }

    public func restartFinder() {
        runTool("/usr/bin/killall", args: ["Finder"]) { [weak self] in
            self?.statusMessage = tr("Đã khởi động lại Finder.", "Finder restarted.")
        }
    }

    public func sleepDisplayNow() {
        runTool("/usr/bin/pmset", args: ["displaysleepnow"]) {}
    }

    public func emptyTrashSafely() {
        let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            var count = 0
            if let items = try? fm.contentsOfDirectory(at: trashURL, includingPropertiesForKeys: nil) {
                for url in items {
                    if (try? fm.removeItem(at: url)) != nil { count += 1 }
                }
            }
            Task { @MainActor [weak self] in
                self?.statusMessage = tr("Đã dọn \(count) mục trong Thùng rác.", "Emptied \(count) Trash item(s).")
            }
        }
    }

    private func runTool(_ path: String, args: [String], completion: @escaping @MainActor () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: path)
            proc.arguments = args
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try? proc.run()
            proc.waitUntilExit()
            Task { @MainActor in
                completion()
            }
        }
    }
}
