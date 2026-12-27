import Testing
import Foundation
import AppKit
import SQLite3
@testable import SkyMacCore

struct ClipboardTests {
    @MainActor
    private func makeManager() -> (ClipboardManager, UserDefaults, String, URL) {
        let suite = "SkyMac.ClipboardTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("SkyMacClipTest-\(UUID().uuidString)", isDirectory: true)
        let manager = ClipboardManager(defaults: defaults, storageDirectory: tempDir, startMonitoring: false)
        return (manager, defaults, suite, tempDir)
    }

    @Test
    func sensitiveBundleAndHexColorDetection() {
        #expect(ClipboardPrivacy.isSensitive(bundleID: "com.1password.1password", pasteboardTypes: []))
        #expect(ClipboardPrivacy.isSensitive(bundleID: "com.apple.Safari", pasteboardTypes: [.init("org.nspasteboard.ConcealedType")]))
        #expect(!ClipboardPrivacy.isSensitive(bundleID: "com.apple.Safari", pasteboardTypes: [.string]))

        #expect(ClipboardPrivacy.parseHexColor("#ff00aa") == "#FF00AA")
        #expect(ClipboardPrivacy.parseHexColor("#12345") == nil)
        #expect(ClipboardPrivacy.parseHexColor("hello") == nil)
    }

    @Test
    @MainActor
    func deduplicationPinningAndRetentionCleanup() {
        let (manager, defaults, suite, tempDir) = makeManager()
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let oldDate = Date().addingTimeInterval(-40 * 86400)
        let oldPinned = ClipItem(type: .text, title: "Pinned", detail: "Pinned", plainText: "Pinned", timestamp: oldDate, isPinned: true)
        let oldUnpinned = ClipItem(type: .text, title: "Old", detail: "Old", plainText: "Old", timestamp: oldDate, isPinned: false)
        let recent = ClipItem(type: .text, title: "Recent", detail: "Recent", plainText: "Recent", timestamp: Date(), isPinned: false)

        manager.addItem(oldPinned)
        manager.addItem(oldUnpinned)
        manager.addItem(recent)
        #expect(manager.items.count == 3)

        // Duplicate moves to top and preserves pin
        manager.addItem(ClipItem(type: .text, title: "Pinned", detail: "Pinned", plainText: "Pinned"))
        #expect(manager.items.count == 3)
        #expect(manager.items[0].isPinned)

        // Setting autoCleanupDays = 30 automatically runs retention policy
        manager.autoCleanupDays = 30
        #expect(manager.items.count == 2)

        // Calling applyRetentionPolicy with a future date removes the remaining unpinned item
        let removed = manager.applyRetentionPolicy(now: Date().addingTimeInterval(35 * 86400))
        #expect(removed == 1)
        #expect(manager.items.count == 1)
        #expect(manager.items[0].isPinned)
    }

    @Test
    @MainActor
    func maxItemsTrimmingPreservesPinned() {
        let (manager, defaults, suite, tempDir) = makeManager()
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        manager.maxItemsCount = 2
        manager.addItem(ClipItem(type: .text, title: "P", detail: "P", plainText: "P", isPinned: true))
        manager.addItem(ClipItem(type: .text, title: "1", detail: "1", plainText: "1"))
        manager.addItem(ClipItem(type: .text, title: "2", detail: "2", plainText: "2"))
        manager.addItem(ClipItem(type: .text, title: "3", detail: "3", plainText: "3"))

        // 1 pinned + 2 unpinned = 3 total
        #expect(manager.items.count == 3)
        #expect(manager.items.contains(where: { $0.title == "P" && $0.isPinned }))
        #expect(!manager.items.contains(where: { $0.title == "1" }))
    }

    @Test
    @MainActor
    func resizableHUDPersistenceAndMaccySQLiteSync() throws {
        let (manager, defaults, suite, tempDir) = makeManager()
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: tempDir)
        }

        // Clamping & persistence
        manager.hudWidth = 1200
        manager.hudHeight = 100
        #expect(manager.hudWidth == 900)
        #expect(manager.hudHeight == 280)

        let reloaded = ClipboardManager(defaults: defaults, storageDirectory: tempDir, startMonitoring: false)
        #expect(reloaded.hudWidth == 900)
        #expect(reloaded.hudHeight == 280)

        // Create temporary Maccy SQLite DB
        let dbURL = tempDir.appendingPathComponent("MaccyStorage.sqlite")
        var db: OpaquePointer?
        #expect(sqlite3_open(dbURL.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }

        let schema = """
        CREATE TABLE ZHISTORYITEM (Z_PK INTEGER PRIMARY KEY, ZTITLE TEXT, ZLASTCOPIEDAT REAL, ZPIN TEXT, ZAPPLICATION TEXT);
        CREATE TABLE ZHISTORYITEMCONTENT (Z_PK INTEGER PRIMARY KEY, ZITEM INTEGER, ZTYPE TEXT, ZVALUE BLOB);
        INSERT INTO ZHISTORYITEM VALUES (1, 'https://github.com/khaphanspace/gonhanh.org', 785000000.0, '1', 'com.apple.Safari');
        INSERT INTO ZHISTORYITEMCONTENT VALUES (1, 1, 'public.utf8-plain-text', X'68747470733A2F2F6769746875622E636F6D2F6B68617068616E73706163652F676F6E68616E682E6F7267');
        """
        #expect(sqlite3_exec(db, schema, nil, nil, nil) == SQLITE_OK)

        let importedCount = reloaded.syncFromMaccy(databaseURL: dbURL)
        #expect(importedCount == 1)
        #expect(reloaded.items.first?.type == .url)
        #expect(reloaded.items.first?.isPinned == true)

        // Syncing again must be idempotent (0 new items, no duplicates)
        let secondSync = reloaded.syncFromMaccy(databaseURL: dbURL)
        #expect(secondSync == 0)
        #expect(reloaded.items.count == 1)

        // Duplicate images with same contentHash must deduplicate and move to top
        let img1 = ClipItem(type: .image, title: "Img", detail: "10x10", imageFileName: "a.png", contentHash: "abc123", isPinned: true)
        let img2 = ClipItem(type: .image, title: "Img", detail: "10x10", imageFileName: "a.png", contentHash: "abc123", isPinned: false)
        reloaded.addItem(img1)
        reloaded.addItem(img2)
        #expect(reloaded.items.filter { $0.type == .image }.count == 1)
        #expect(reloaded.items.first(where: { $0.type == .image })?.isPinned == true)
    }

    @Test
    func clipboardCarbonHotKeyAndRemoteDesktopPasteHelpers() {
        let mods = ClipboardPasteHelper.carbonModifiers(from: [.maskCommand, .maskShift])
        #expect(mods != 0)
        #expect(ClipboardPasteHelper.carbonModifiers(from: []) == 0)

        #expect(ClipboardPasteHelper.isRemoteDesktopApp("com.teamviewer.TeamViewer") == true)
        #expect(ClipboardPasteHelper.isRemoteDesktopApp("com.philandro.anydesk") == true)
        #expect(ClipboardPasteHelper.isRemoteDesktopApp("com.carriez.rustdesk") == true)
        #expect(ClipboardPasteHelper.isRemoteDesktopApp("com.apple.Safari") == false)

        #expect(ClipboardPasteHelper.pasteSettleDelay(forBundleID: "com.teamviewer.TeamViewer") >= 0.15)
        #expect(ClipboardPasteHelper.pasteSettleDelay(forBundleID: "com.apple.Safari") < 0.10)
    }
}
