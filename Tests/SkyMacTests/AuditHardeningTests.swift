import Testing
import Foundation
import AppKit
@testable import SkyMacCore

struct AuditHardeningTests {
    @Test
    func updaterRejectsPreReleasesAndUntrustedHosts() {
        #expect(AppUpdaterManager.isRemoteNewer(remote: "v2.3.0-beta.1", local: "2.2.1") == false)
        #expect(AppUpdaterManager.isRemoteNewer(remote: "v2.3.0-rc1", local: "2.2.1") == false)
        #expect(AppUpdaterManager.isRemoteNewer(remote: "v2.3.0", local: "2.2.1") == true)

        #expect(AppUpdaterManager.isTrustedReleaseURL(URL(string: "https://github.com/fast4gvpn/SKYMYMAC/releases/download/v2.3.0/SkyMyMac.zip")!) == true)
        #expect(AppUpdaterManager.isTrustedReleaseURL(URL(string: "https://objects.githubusercontent.com/abc/SkyMyMac.zip")!) == true)
        #expect(AppUpdaterManager.isTrustedReleaseURL(URL(string: "http://github.com/fast4gvpn/SKYMYMAC/SkyMyMac.zip")!) == false)
        #expect(AppUpdaterManager.isTrustedReleaseURL(URL(string: "https://evil.github.com.attacker.test/SkyMyMac.zip")!) == false)

        #expect(AppUpdaterManager.resolveTargetAppPath(forBundlePath: "/private/var/folders/xx/AppTranslocation/ABC/d/SkyMyMac.app") == "/Applications/SkyMyMac.app")
        #expect(AppUpdaterManager.resolveTargetAppPath(forBundlePath: "/Volumes/SkyMyMac/SkyMyMac.app") == "/Applications/SkyMyMac.app")
        #expect(AppUpdaterManager.resolveTargetAppPath(forBundlePath: "/Applications/SkyMyMac.app") == "/Applications/SkyMyMac.app")
    }

    @Test
    func skyLinkEnvelopeAuthenticatesMetadataWithAAD() throws {
        let payload = SkyLinkPayload(kind: "text", text: "Hello", dataB64: nil, hash: "abc")
        let raw = try SkyLinkManager.encryptPayload(payload, pin: "654321", fromID: "device-a", fromName: "MacBook")

        // Tampering with unencrypted sender metadata (`name` or `from`) must fail AES-GCM AAD verification
        var json = try JSONSerialization.jsonObject(with: raw) as! [String: Any]
        json["name"] = "SpoofedMac"
        let tampered = try JSONSerialization.data(withJSONObject: json)
        #expect(throws: Error.self) {
            _ = try SkyLinkManager.decryptEnvelope(tampered, pin: "654321")
        }

        // Safe handoff URL validation
        #expect(SkyLinkManager.isSafeHandoffURL("https://apple.com/mac") != nil)
        #expect(SkyLinkManager.isSafeHandoffURL("http://192.168.1.5:8080/test") != nil)
        #expect(SkyLinkManager.isSafeHandoffURL("file:///etc/passwd") == nil)
        #expect(SkyLinkManager.isSafeHandoffURL("javascript:alert(1)") == nil)
        #expect(SkyLinkManager.isSafeHandoffURL("smb://attacker/share") == nil)
        #expect(SkyLinkManager.isSafeHandoffURL("https://user:pass@example.com") == nil)
    }

    @Test
    func webDropSanitizesControlCharsAndEscapesHTML() {
        let dirty = "../../etc/\0passwd\r\n<script>alert(1)</script>.txt"
        let clean = SkyLinkWebPortal.sanitizeFilename(dirty)
        #expect(!clean.contains("\0"))
        #expect(!clean.contains("/"))
        #expect(!clean.contains("\r"))
        #expect(!clean.contains("\n"))

        let escaped = SkyLinkWebPortal.escapeHTML(#"<img src="x" onerror='alert(1)'> & "#)
        #expect(!escaped.contains("<"))
        #expect(!escaped.contains(">"))
        #expect(escaped.contains("&lt;"))
        #expect(escaped.contains("&quot;"))
        #expect(escaped.contains("&#39;"))
        #expect(escaped.contains("&amp;"))
    }

    @Test
    func skyAISafeMathEvaluatorNeverCrashes() {
        #expect(SkyAIManager.evaluateSimpleMath("2 + 3 * 4") == "14")
        #expect(SkyAIManager.evaluateSimpleMath("(2 + 3) * 4") == "20")
        #expect(SkyAIManager.evaluateSimpleMath("-5 + 12 / 3") == "-1")
        #expect(SkyAIManager.evaluateSimpleMath("10 / 0") == nil)
        #expect(SkyAIManager.evaluateSimpleMath("((1 + 2)") == nil)
        #expect(SkyAIManager.evaluateSimpleMath("FUNCTION(1, 2)") == nil)
        #expect(SkyAIManager.evaluateSimpleMath("1 + +") == nil)
    }

    @Test
    func cleanerProtectsCriticalPathsAndSkipsHardlinks() throws {
        let fm = FileManager.default
        let fakeHome = fm.temporaryDirectory.appendingPathComponent("skymac_home_\(UUID().uuidString)")
        try fm.createDirectory(at: fakeHome.appendingPathComponent("Downloads/sub"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: fakeHome) }

        #expect(SystemCleanerManager.isProtectedPath(URL(fileURLWithPath: "/"), homeDirectory: fakeHome) == true)
        #expect(SystemCleanerManager.isProtectedPath(URL(fileURLWithPath: "/System"), homeDirectory: fakeHome) == true)
        #expect(SystemCleanerManager.isProtectedPath(URL(fileURLWithPath: "/Applications"), homeDirectory: fakeHome) == true)
        #expect(SystemCleanerManager.isProtectedPath(fakeHome, homeDirectory: fakeHome) == true)
        #expect(SystemCleanerManager.isProtectedPath(fakeHome.appendingPathComponent("Library"), homeDirectory: fakeHome) == true)
        #expect(SystemCleanerManager.isProtectedPath(fakeHome.appendingPathComponent("Downloads"), homeDirectory: fakeHome) == true)
        #expect(SystemCleanerManager.isProtectedPath(fakeHome.appendingPathComponent("Downloads/sub"), homeDirectory: fakeHome) == false)

        // Hardlinks share the same inode and must NOT be flagged as duplicate files
        let dir = fakeHome.appendingPathComponent("Downloads/sub")
        let original = dir.appendingPathComponent("photo.bin")
        let hardlink = dir.appendingPathComponent("photo_hardlink.bin")
        let realCopy = dir.appendingPathComponent("photo_copy.bin")
        let data = Data(repeating: 0xAB, count: 4096)
        try data.write(to: original)
        try fm.linkItem(at: original, to: hardlink)
        try data.write(to: realCopy)

        let groups = SystemCleanerManager.findDuplicateGroups(in: dir, minBytes: 1024)
        #expect(groups.count == 1)
        #expect(groups[0].files.count == 2)
    }

    @Test
    func mouseBoostBatchRenameBlocksTraversalPrefix() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("skymac_rename_\(UUID().uuidString)")
        let sub = root.appendingPathComponent("inner")
        try fm.createDirectory(at: sub, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let f = sub.appendingPathComponent("a.txt")
        try Data("hi".utf8).write(to: f)

        let renamed = MouseBoostManager.batchRenameFiles(urls: [f], prefix: "../escape/", startIndex: 1)
        #expect(renamed == 1)
        let children = try fm.contentsOfDirectory(atPath: sub.path)
        #expect(children.count == 1)
        #expect(!children[0].contains(".."))
        let parentChildren = try fm.contentsOfDirectory(atPath: root.path)
        #expect(parentChildren == ["inner"])
    }

    @Test
    func bluetoothClassifiesLogitechMXKeysAsKeyboard() {
        #expect(BluetoothBatteryManager.classifyDeviceKind(name: "Logitech MX Keys") == .keyboard)
        #expect(BluetoothBatteryManager.classifyDeviceKind(name: "Logi MX Keys Mini") == .keyboard)
        #expect(BluetoothBatteryManager.classifyDeviceKind(name: "Logitech MX Master 3S") == .mouse)
        #expect(BluetoothBatteryManager.classifyDeviceKind(name: "Magic Trackpad") == .trackpad)
        #expect(BluetoothBatteryManager.classifyDeviceKind(name: "AirPods Pro") == .headphones)
    }

    @Test
    func vietnameseEngineLongTokenDoesNotEmitDestructiveBackspaces() {
        let engine = VietnameseInputEngine(method: .telex)
        let longToken = "abcdefghijklmnopqrstuvwxyzabcdef"
        for ch in longToken {
            if let result = engine.process(character: ch) {
                #expect(result.backspaceCount < 10)
            }
        }
    }

    @Test
    func clipboardPrivacyCoversApplePasswords() {
        #expect(ClipboardPrivacy.isSensitive(bundleID: "com.apple.Passwords", pasteboardTypes: []) == true)
        #expect(ClipboardPrivacy.isSensitive(bundleID: "com.apple.TextEdit", pasteboardTypes: [NSPasteboard.PasteboardType("com.agilebits.onepassword")]) == true)
        #expect(ClipboardPrivacy.isSensitive(bundleID: "com.apple.TextEdit", pasteboardTypes: [.string]) == false)
    }

    @Test
    func privilegedHelperScriptMeetsV13SecurityInvariants() throws {
        let helperURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/skymac-power")
        let script = try String(contentsOf: helperURL, encoding: .utf8)

        #expect(script.contains("HELPER_VERSION:17"))
        #expect(script.contains("nosyncwrites,nosynconclose,auto_xattr"))
        #expect(script.contains("big_writes"))
        #expect(script.contains("iosize=1048576"))
        #expect(!script.contains(",noapplexattr"))
        #expect(script.contains("noatime"))
        #expect(script.contains("daemon_timeout=600"))
        #expect(!script.contains("recover,sync,windows_names"))
        #expect(script.contains("verify_external_physical_partition()"))
        #expect(script.contains("trusted_file()"))
        #expect(script.contains("NTFS_UNMOUNT_BUSY:"))
        #expect(!script.contains("umount -f"))
        #expect(!script.contains("\"$NTFSFIX_BIN\" -d"))
        #expect(script.contains("/usr/bin/head -c 20971520 > \"$STAGE_TMP\""))
    }
}
