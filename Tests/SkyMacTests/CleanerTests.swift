import Testing
import Foundation
@testable import SkyMacCore

struct CleanerTests {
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
