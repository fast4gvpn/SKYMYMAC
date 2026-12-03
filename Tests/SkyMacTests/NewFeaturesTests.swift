import Testing
import Foundation
import CoreGraphics
@testable import SkyMacCore

struct NewFeaturesTests {
    @Test
    func ntfsPartitionParsingAndDetection() {
        #expect(NTFSManager.extractPartitionBSD(from: "/dev/disk5s1") == "disk5s1")
        #expect(NTFSManager.extractPartitionBSD(from: "//dev/disk5s2") == "disk5s2")
        #expect(NTFSManager.extractPartitionBSD(from: "@/dev/disk4s1") == "disk4s1")
        #expect(NTFSManager.extractPartitionBSD(from: "/dev/disk0") == nil) // whole disk without slice rejected
        #expect(NTFSManager.extractPartitionBSD(from: "devfs") == nil)

        #expect(NTFSManager.isNTFSFilesystem(fsTypeName: "ntfs", formatDescription: nil) == true)
        #expect(NTFSManager.isNTFSFilesystem(fsTypeName: "tuxera_ntfs", formatDescription: nil) == true)
        #expect(NTFSManager.isNTFSFilesystem(fsTypeName: "nfs", formatDescription: "Windows NT File System (NTFS)") == true)
        #expect(NTFSManager.isNTFSFilesystem(fsTypeName: "exfat", formatDescription: "ExFAT") == false)

        #expect(NTFSManager.belongsToWholeDisk(partitionBSD: "disk8s2", wholeDiskBSD: "disk8") == true)
        #expect(NTFSManager.belongsToWholeDisk(partitionBSD: "disk80s1", wholeDiskBSD: "disk8") == false)
        #expect(NTFSManager.blockDeviceExists("disk999s9") == false)
    }

    @Test
    func dragShakeDetectorPhysics() {
        var detector = DragShakeDetector()
        // Slow or one-directional movement must NOT trigger
        #expect(detector.record(x: 100, timestamp: 1.00) == false)
        #expect(detector.record(x: 140, timestamp: 1.08) == false)
        #expect(detector.record(x: 180, timestamp: 1.16) == false)

        // Rapid left-right-left-right shake within 0.55s MUST trigger on 3rd reversal
        detector.reset()
        #expect(detector.record(x: 200, timestamp: 2.00) == false)
        #expect(detector.record(x: 245, timestamp: 2.08) == false) // right
        #expect(detector.record(x: 195, timestamp: 2.16) == false) // left (rev 1)
        #expect(detector.record(x: 250, timestamp: 2.24) == false) // right (rev 2)
        #expect(detector.record(x: 190, timestamp: 2.32) == true)  // left (rev 3 -> triggers!)
    }

    @Test
    func smartPerAppVietnameseDefaults() {
        // Premiere Pro, Photoshop, DaVinci, CapCut, Terminal must default to EN (false) even when global is VI (true)
        #expect(VietnameseInputManager.defaultSmartState(for: "com.adobe.PremierePro.26", globalFallback: true) == false)
        #expect(VietnameseInputManager.defaultSmartState(for: "com.adobe.Photoshop", globalFallback: true) == false)
        #expect(VietnameseInputManager.defaultSmartState(for: "com.blackmagic-design.DaVinciResolve", globalFallback: true) == false)
        #expect(VietnameseInputManager.defaultSmartState(for: "com.lemon.lvoverseas", globalFallback: true) == false)
        #expect(VietnameseInputManager.defaultSmartState(for: "com.apple.Terminal", globalFallback: true) == false)

        // Browsers, Zalo, Notes, Word follow global fallback
        #expect(VietnameseInputManager.defaultSmartState(for: "com.microsoft.edgemac", globalFallback: true) == true)
        #expect(VietnameseInputManager.defaultSmartState(for: "com.vng.zalo", globalFallback: true) == true)
        #expect(VietnameseInputManager.defaultSmartState(for: "com.microsoft.Word", globalFallback: false) == false)
    }

    @Test
    @MainActor
    func mouseBoostFileTemplatesAndProjectTree() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("skymac_mouseboost_test_\(UUID().uuidString)")
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let first = MouseBoostManager.shared.createNewFile(template: .md, in: tempDir, revealInFinder: false)
        let second = MouseBoostManager.shared.createNewFile(template: .md, in: tempDir, revealInFinder: false)
        #expect(first?.lastPathComponent == "Notes.md")
        #expect(second?.lastPathComponent == "Notes 2.md")

        let shURL = MouseBoostManager.shared.createNewFile(template: .sh, in: tempDir, revealInFinder: false)
        #expect(shURL != nil)
        #expect(fm.isExecutableFile(atPath: shURL!.path))

        let projURL = MouseBoostManager.shared.createVideoProjectStructure(in: tempDir, revealInFinder: false)
        #expect(projURL != nil)
        #expect(fm.fileExists(atPath: projURL!.appendingPathComponent("01_SOURCE_CLIP").path))
        #expect(fm.fileExists(atPath: projURL!.appendingPathComponent("03_PROJECT_PR").path))
        #expect(fm.fileExists(atPath: projURL!.appendingPathComponent("05_EXPORT").path))

        #expect(MouseBoostManager.shellEscaped("/Volumes/External SSD/clip's 1.mp4") == "'/Volumes/External SSD/clip'\\''s 1.mp4'")
    }

    @Test
    func appUpdaterSemanticVersionComparison() {
        #expect(AppUpdaterManager.isRemoteNewer(remote: "v1.3.2", local: "1.3.1") == true)
        #expect(AppUpdaterManager.isRemoteNewer(remote: "1.4.0", local: "1.3.9") == true)
        #expect(AppUpdaterManager.isRemoteNewer(remote: "v1.3.1", local: "1.3.1") == false)
        #expect(AppUpdaterManager.isRemoteNewer(remote: "v1.2.9", local: "1.3.1") == false)
    }

    @Test
    func newShortcutDefaultsHaveNoConflicts() {
        let config = ShortcutConfiguration()
        #expect(config.match(19, flags: [.maskCommand, .maskShift])?.action == .pinScreenshot)
        #expect(config.match(2, flags: [.maskControl, .maskShift])?.action == .dropShelf)
        #expect(config.match(46, flags: [.maskControl, .maskShift])?.action == .micMute)
        #expect(config.match(3, flags: [.maskControl, .maskShift])?.action == .mouseBoostMenu)
        #expect(config.match(37, flags: [.maskControl, .maskAlternate, .maskCommand])?.action == .cleanKeyboard)
    }

    @Test
    @MainActor
    func virtualDisplayPresetsAndPowerTimerFormatting() {
        #expect(VirtualDisplayPreset.allPresets.count == 8)
        let has120Hz = VirtualDisplayPreset.allPresets.contains { $0.width == 1920 && $0.height == 1080 && $0.refreshHz == 120 }
        #expect(has120Hz)

        let timer = PowerTimerManager.shared
        timer.startTimer(minutes: 95, action: .sleepMac)
        #expect(timer.isActive == true)
        #expect(timer.selectedMinutes == 95)
        #expect(timer.remainingFormatted == "1:35:00")
        timer.cancel()
        #expect(timer.isActive == false)
        #expect(timer.remainingFormatted == "00:00")
        #expect(PrivilegedHelper.ntfsMinVersion == 7)
    }
}
