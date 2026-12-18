import Testing
import Foundation
import CoreGraphics
@testable import SkyMacCore

struct CameraRawXmpTests {
    @Test
    func defaultShortcutMatchesOptionShiftSWithoutConflict() {
        let config = ShortcutConfiguration()
        let match = config.match(1, flags: [.maskAlternate, .maskShift])
        #expect(match?.action == .cameraRawSaveXMP)

        let binding = ShortcutBinding(1, [.maskAlternate, .maskShift])
        #expect(config.conflict(for: binding, action: .cameraRawSaveXMP, replacing: 0) == nil)
    }

    @Test
    func mainCameraRawTitleFilterBlocksSubDialogs() {
        #expect(CameraRawXmpController.isMainCameraRawTitle("Camera Raw 18.7") == true)
        #expect(CameraRawXmpController.isMainCameraRawTitle("Camera Raw") == true)
        #expect(CameraRawXmpController.isMainCameraRawTitle("Camera Raw Preferences") == false)
        #expect(CameraRawXmpController.isMainCameraRawTitle("Camera Raw Save Options") == false)
        #expect(CameraRawXmpController.isMainCameraRawTitle("Export Settings") == false)
        #expect(CameraRawXmpController.isMainCameraRawTitle("Camera Raw Progress") == false)
        #expect(CameraRawXmpController.isMainCameraRawTitle("Adobe Bridge 2026") == false)
    }

    @Test
    func rightRailOffsetValidationRejectsLeftSideClicks() {
        #expect(CameraRawXmpController.isValidRightRailOffset(19.0) == true)
        #expect(CameraRawXmpController.isValidRightRailOffset(4.0) == true)
        #expect(CameraRawXmpController.isValidRightRailOffset(55.0) == true)
        #expect(CameraRawXmpController.isValidRightRailOffset(2.0) == false)
        #expect(CameraRawXmpController.isValidRightRailOffset(250.0) == false)
        #expect(CameraRawXmpController.isValidRightRailOffset(-10.0) == false)
    }

    @Test
    func xmpBackupWatcherCreatesRollingBackups() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("SkyMacXmpBackupTest-\(UUID().uuidString)")
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let xmpFile = tempDir.appendingPathComponent("ADN06500.xmp")
        try "<x:xmpmeta>v1</x:xmpmeta>".write(to: xmpFile, atomically: true, encoding: .utf8)

        let watcher = XmpBackupWatcher { tempDir.path }
        watcher.scanOnce(folderPath: tempDir.path)

        let backupDir = tempDir.appendingPathComponent(".xmp_backup")
        let files = try fm.contentsOfDirectory(atPath: backupDir.path)
        #expect(files.count == 1)
        #expect(files[0].hasPrefix("ADN06500_"))
        #expect(files[0].hasSuffix(".xmp"))

        // Unchanged file must not duplicate backup
        watcher.scanOnce(folderPath: tempDir.path)
        let filesAfterSecond = try fm.contentsOfDirectory(atPath: backupDir.path)
        #expect(filesAfterSecond.count == 1)
    }
}
