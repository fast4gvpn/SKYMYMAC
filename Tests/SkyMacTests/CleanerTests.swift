import Testing
import Foundation
@testable import SkyMacCore

struct CleanerTests {
    @Test @MainActor
    func leftoversRequireExactOwnershipNames() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("SkyMacOwnership-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        let owned = ["Caches/com.example.demo", "Preferences/com.example.demo.plist", "Saved Application State/com.example.demo.savedState"]
        let unrelated = ["Caches/com.example.demo2", "Caches/com.example.demo.pro", "Caches/other.com.example.demo", "Preferences/com.example.demo2.plist", "Group Containers/team.com.example.demo"]
        for path in owned + unrelated {
            try fm.createDirectory(at: root.appendingPathComponent("Library/" + path), withIntermediateDirectories: true)
        }
        let results = SystemCleanerManager.findLeftovers(bundleID: "com.example.demo", appName: "Demo", homeDirectory: root)
        #expect(Set(results.map { $0.url.lastPathComponent }) == Set(owned.map { URL(fileURLWithPath: $0).lastPathComponent }))
    }

    @Test @MainActor
    func failedUninstallPreservesAppAndData() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("SkyMacFailedUninstall-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let dataURL = root.appendingPathComponent("data")
        try Data("keep".utf8).write(to: dataURL)
        let manager = SystemCleanerManager(trashItemOperation: { url in
            if url.pathExtension == "app" { throw CocoaError(.fileWriteNoPermission) }
            try FileManager.default.removeItem(at: url)
        })
        let app = InstalledAppItem(id: "audit", name: "Audit", bundleID: "audit", appURL: root.appendingPathComponent("Audit.app"), appSizeBytes: 1, leftovers: [LeftoverFileItem(categoryName: "Caches", url: dataURL, sizeBytes: 4)])
        manager.installedApps = [app]
        manager.uninstallApp(app)
        for _ in 0..<200 where manager.lastCleanMessage == nil { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(manager.lastCleanMessage != nil)
        #expect(manager.installedApps == [app])
        #expect(fm.fileExists(atPath: dataURL.path))
        #expect(manager.lastCleanMessage?.contains("Không thể gỡ") == true || manager.lastCleanMessage?.contains("Could not uninstall") == true)
    }

    @Test(arguments: [false, true]) @MainActor
    func largeFileTrashReflectsActualResult(succeeds: Bool) {
        let manager = SystemCleanerManager(trashItemOperation: { _ in
            if !succeeds { throw CocoaError(.fileWriteNoPermission) }
        })
        let item = LargeFileItem(name: "Audit", url: URL(fileURLWithPath: "/unused/Audit"), sizeBytes: 1, modificationDate: Date())
        manager.largeFiles = [item]
        manager.trashLargeFile(item)
        #expect(manager.largeFiles.isEmpty == succeeds)
        #expect(manager.lastCleanMessage != nil)
    }

    @Test(arguments: [false, true]) @MainActor
    func successfulUninstallReportsLeftoverFailures(leftoverFails: Bool) async throws {
        let manager = SystemCleanerManager(trashItemOperation: { url in
            if leftoverFails && url.lastPathComponent == "data" { throw CocoaError(.fileWriteNoPermission) }
        })
        let app = InstalledAppItem(id: "audit", name: "Audit", bundleID: "audit", appURL: URL(fileURLWithPath: "/unused/Audit.app"), appSizeBytes: 1, leftovers: [LeftoverFileItem(categoryName: "Caches", url: URL(fileURLWithPath: "/unused/data"), sizeBytes: 1)])
        manager.installedApps = [app]
        manager.uninstallApp(app)
        for _ in 0..<200 where manager.lastCleanMessage == nil { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(manager.installedApps.isEmpty)
        #expect(manager.lastCleanMessage != nil)
        if leftoverFails {
            #expect(manager.lastCleanMessage?.contains("không xoá được 1") == true || manager.lastCleanMessage?.contains("could not remove 1") == true)
        }
    }

    @Test
    @MainActor
    func measureDirectoryAndLeftovers() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("SkyMacCleanerTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }

        let caches = root.appendingPathComponent("Library/Caches/com.example.demo", isDirectory: true)
        try fm.createDirectory(at: caches, withIntermediateDirectories: true)
        let payload = Data(repeating: 0x41, count: 4096)
        try payload.write(to: caches.appendingPathComponent("cache.bin"))

        let stats = SystemCleanerManager.measureDirectory(at: root)
        #expect(stats.files == 1)
        #expect(stats.bytes >= 4096)

        let leftovers = SystemCleanerManager.findLeftovers(
            bundleID: "com.example.demo",
            appName: "DemoApp",
            homeDirectory: root
        )
        #expect(leftovers.count == 1)
        #expect(leftovers[0].categoryName == "Caches")
    }

    @Test
    @MainActor
    func largeFilesFinderFiltersByThreshold() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("SkyMacLargeTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)

        let smallFile = root.appendingPathComponent("small.dat")
        let bigFile = root.appendingPathComponent("big.dat")
        try Data(repeating: 0x01, count: 1024).write(to: smallFile)
        try Data(repeating: 0x02, count: 2 * 1024 * 1024).write(to: bigFile)

        let cleaner = SystemCleanerManager(homeDirectory: root)
        cleaner.minLargeFileMB = 1
        cleaner.scanLargeFiles(directories: [root])

        for _ in 0..<100 where cleaner.isScanningLargeFiles {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(cleaner.largeFiles.count == 1)
        #expect(cleaner.largeFiles[0].name == "big.dat")
    }
}
