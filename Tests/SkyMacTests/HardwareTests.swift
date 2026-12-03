import Foundation
import Testing
@testable import SkyMacCore

struct HardwareTests {
    @Test
    func chargeDecisionAlDenteLogic() {
        // Reached limit while plugged in -> block charging
        #expect(
            ChargeDecision.evaluate(
                level: 80, limit: 80, isLimitEnabled: true, isTopUp: false, isPluggedIn: true, currentlyBlocked: false
            ) == .blockCharging(limit: 80)
        )

        // Already blocked and NOT charging -> no redundant helper call
        #expect(
            ChargeDecision.evaluate(
                level: 80, limit: 80, isLimitEnabled: true, isTopUp: false, isPluggedIn: true, isCharging: false, currentlyBlocked: true
            ) == .noAction
        )

        // Already marked blocked, yet macOS resumed charging at >= limit -> force re-block!
        #expect(
            ChargeDecision.evaluate(
                level: 95, limit: 80, isLimitEnabled: true, isTopUp: false, isPluggedIn: true, isCharging: true, currentlyBlocked: true
            ) == .blockCharging(limit: 80)
        )

        // Discharge to limit enabled while plugged in above limit (95 > 80) -> startDischarge
        #expect(
            ChargeDecision.evaluate(
                level: 95, limit: 80, isLimitEnabled: true, isTopUp: false, allowDischarge: true, isDischarging: false, isPluggedIn: true, currentlyBlocked: true
            ) == .startDischarge(limit: 80)
        )

        // Finished discharging down to limit (even while isPluggedIn=false due to CHIE) -> stopDischargeAndBlock
        #expect(
            ChargeDecision.evaluate(
                level: 80, limit: 80, isLimitEnabled: true, isTopUp: false, allowDischarge: true, isDischarging: true, isPluggedIn: false, currentlyBlocked: true
            ) == .stopDischargeAndBlock(limit: 80)
        )

        // While actively discharging above limit, macOS reports isPluggedIn=false; must hold .noAction (no oscillation!)
        #expect(
            ChargeDecision.evaluate(
                level: 95, limit: 80, isLimitEnabled: true, isTopUp: false, allowDischarge: true, isDischarging: true, isPluggedIn: false, currentlyBlocked: true
            ) == .noAction
        )

        // User turns off Discharge while still above limit (90 >= 80) -> stop discharge cleanly WITHOUT enabling charging
        #expect(
            ChargeDecision.evaluate(
                level: 90, limit: 80, isLimitEnabled: true, isTopUp: false, allowDischarge: false, isDischarging: true, isPluggedIn: false, currentlyBlocked: true
            ) == .stopDischargeAndBlock(limit: 80)
        )

        // Dropped below hysteresis (limit - 3 = 77) -> allow charging
        #expect(
            ChargeDecision.evaluate(
                level: 77, limit: 80, isLimitEnabled: true, isTopUp: false, isPluggedIn: true, currentlyBlocked: true
            ) == .allowCharging
        )

        // Top-Up 100% overrides active block
        #expect(
            ChargeDecision.evaluate(
                level: 80, limit: 80, isLimitEnabled: true, isTopUp: true, isPluggedIn: true, currentlyBlocked: true
            ) == .allowCharging
        )

        // Background margin = 1 ignores 1% sensor noise (81% vs 80%) without needless CHIE bounce,
        // while wake at 82%-100% triggers .startDischarge automatically!
        #expect(
            ChargeDecision.evaluate(
                level: 81, limit: 80, isLimitEnabled: true, isTopUp: false, allowDischarge: true, isDischarging: false, isPluggedIn: true, currentlyBlocked: true, dischargeMargin: 1
            ) == .noAction
        )
        #expect(
            ChargeDecision.evaluate(
                level: 100, limit: 80, isLimitEnabled: true, isTopUp: false, allowDischarge: true, isDischarging: false, isPluggedIn: true, currentlyBlocked: true, dischargeMargin: 1
            ) == .startDischarge(limit: 80)
        )

        // Unplugged -> noAction
        #expect(
            ChargeDecision.evaluate(
                level: 80, limit: 80, isLimitEnabled: true, isTopUp: false, isPluggedIn: false, currentlyBlocked: false
            ) == .noAction
        )
    }

    @Test
    func diskMountDeviceParsing() {
        #expect(DiskSpeedManager.extractWholeDiskBSD(from: "/dev/disk3s3s1") == "disk3")
        // Tuxera NTFS uses double leading slash
        #expect(DiskSpeedManager.extractWholeDiskBSD(from: "//dev/disk5s1") == "disk5")
        // macOS FSKit ExFAT uses leading '@'
        #expect(DiskSpeedManager.extractWholeDiskBSD(from: "@/dev/disk4s1") == "disk4")
        #expect(DiskSpeedManager.extractWholeDiskBSD(from: "/dev/disk12s2") == "disk12")
        #expect(DiskSpeedManager.extractWholeDiskBSD(from: "devfs") == nil)
        #expect(DiskSpeedManager.extractWholeDiskBSD(from: "map auto_home") == nil)
    }

    @Test
    func ntfsInstallerScriptSyntaxAndFlow() throws {
        let script = NTFSManager.openSourceInstallerScriptContents()
        #expect(script.contains("/opt/homebrew/bin/brew"))
        #expect(script.contains("Homebrew/install/HEAD/install.sh"))
        #expect(script.contains("brew install --cask fuse-t"))
        #expect(script.contains("https://github.com/macos-fuse-t/ntfs-3g"))
        #expect(script.contains("--disable-mount-helper"))
        #expect(!script.contains("gromgit/fuse"))
        #expect(!script.contains("ntfs-3g-mac"))

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("test_skymymac_ntfs_\(UUID().uuidString).sh")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try script.write(to: tmp, atomically: true, encoding: .utf8)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/bash")
        proc.arguments = ["-n", tmp.path]
        try proc.run()
        proc.waitUntilExit()
        #expect(proc.terminationStatus == 0)
    }
}
