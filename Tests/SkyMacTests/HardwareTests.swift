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

        // Force enforcement (e.g. wake from sleep): holds AC bypass at 79% (sailing), re-asserts block at 80%, and unblocks at <= 77%
        #expect(
            ChargeDecision.evaluate(
                level: 79, limit: 80, isLimitEnabled: true, isTopUp: false, isPluggedIn: true, currentlyBlocked: true, force: true
            ) == .noAction
        )
        #expect(
            ChargeDecision.evaluate(
                level: 80, limit: 80, isLimitEnabled: true, isTopUp: false, isPluggedIn: true, currentlyBlocked: true, force: true
            ) == .blockCharging(limit: 80)
        )
        #expect(
            ChargeDecision.evaluate(
                level: 75, limit: 80, isLimitEnabled: true, isTopUp: false, isPluggedIn: true, currentlyBlocked: true, force: true
            ) == .allowCharging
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
    func ntfsDirectInstallCommandAndBundledBinaries() {
        let cmdMacFuse = NTFSManager.buildDirectInstallCommand(
            mode: .macFUSE,
            packagePath: "/tmp/macfuse.dmg",
            binaryPath: "/Applications/SkyMyMac.app/Contents/Resources/ntfs/ntfs-3g-macfuse",
            ntfsfixPath: "/Applications/SkyMyMac.app/Contents/Resources/ntfs/ntfsfix"
        )
        #expect(cmdMacFuse.contains("/usr/bin/hdiutil attach '/tmp/macfuse.dmg'"))
        #expect(cmdMacFuse.contains("ln -sf /usr/local/bin/ntfs-3g-macfuse /usr/local/bin/ntfs-3g"))
        #expect(!cmdMacFuse.contains("brew"))

        let cmdFuseT = NTFSManager.buildDirectInstallCommand(
            mode: .fuseT,
            packagePath: "/tmp/fuse-t.pkg",
            binaryPath: "/Applications/SkyMyMac.app/Contents/Resources/ntfs/ntfs-3g",
            ntfsfixPath: "/Applications/SkyMyMac.app/Contents/Resources/ntfs/ntfsfix"
        )
        #expect(cmdFuseT.contains("/usr/sbin/installer -pkg '/tmp/fuse-t.pkg' -target /"))
        #expect(cmdFuseT.contains("ln -sf /usr/local/bin/ntfs-3g-fuset /usr/local/bin/ntfs-3g"))
        #expect(!cmdFuseT.contains("brew"))

        // Bundled universal binaries (both FUSE-T & macFUSE variants + ntfsfix) must exist
        let bins = NTFSManager.bundledNTFSBinaries()
        #expect(bins != nil)
    }

    @Test
    func ntfsInstallerStopsWhenPackageInstallationFails() throws {
        for mode in [NTFSManager.NTFSInstallMode.macFUSE, .fuseT] {
            let command = NTFSManager.buildDirectInstallCommand(mode: mode, packagePath: "/tmp/test package", binaryPath: "/tmp/ntfs", ntfsfixPath: "/tmp/fix")
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = ["-n", "-c", command]
            try process.run()
            process.waitUntilExit()
            #expect(process.terminationStatus == 0)
            #expect(command.hasPrefix("set -e\n"))
            #expect(!command.contains("-noverify"))
            if mode == .macFUSE { #expect(command.contains("mktemp -d")) }
        }
    }
}
