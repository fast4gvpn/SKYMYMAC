import Foundation
import ApplicationServices

/// Automatically resets a stale TCC Accessibility entry once per app version
/// when running with ad-hoc signing so the user only has to toggle the switch once.
@MainActor
public enum AccessibilityRecovery {
    private static let lastResetVersionKey = "skymac_ax_recovery_version"
    private static let lastSeenVersionKey = "skymac_ax_last_seen_version"

    public static func handleLaunch(defaults: UserDefaults = .standard) {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? SkyLogger.appVersion
        let previousVersion = defaults.string(forKey: lastSeenVersionKey)
        defaults.set(version, forKey: lastSeenVersionKey)

        if AXIsProcessTrusted() { return }
        // Only auto-reset TCC on an actual version upgrade (never wipe a fresh install while user is granting permission!)
        guard let previousVersion, previousVersion != version else { return }
        guard defaults.string(forKey: lastResetVersionKey) != version else { return }

        // Only auto-reset TCC once per upgraded version if running an unsigned / ad-hoc signed bundle.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            let isAdHoc = await Task.detached(priority: .utility) { isBundleAdHocSigned() }.value
            if AXIsProcessTrusted() { return }
            guard isAdHoc else { return }
            guard defaults.string(forKey: lastResetVersionKey) != version else { return }

            resetAccessibilityPermission { succeeded in
                if succeeded {
                    defaults.set(version, forKey: lastResetVersionKey)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                    _ = AXIsProcessTrustedWithOptions(options)
                }
            }
        }
    }

    private nonisolated static func isBundleAdHocSigned() -> Bool {
        let bundlePath = Bundle.main.bundleURL.path
        guard bundlePath.hasSuffix(".app") else { return false }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        proc.arguments = ["-dv", bundlePath]
        let errPipe = Pipe()
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = errPipe
        do {
            try proc.run()
            let data = errPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            if proc.terminationStatus != 0 { return true }
            let output = String(data: data, encoding: .utf8) ?? ""
            return output.contains("flags=0x2(adhoc)") || output.contains("Signature=adhoc") || output.contains("not signed at all")
        } catch {
            return false
        }
    }

    public static func forceResetAndPrompt() {
        KeyInterceptor.shared.stop()
        resetAccessibilityPermission { _ in
            PermissionsManager.shared.refreshStatus()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                _ = AXIsProcessTrustedWithOptions(options)
                PermissionsManager.shared.openSettings(urlString: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
            }
        }
    }

    private static func resetAccessibilityPermission(completion: @escaping @MainActor (Bool) -> Void) {
        guard let bundleID = Bundle.main.bundleIdentifier, !bundleID.isEmpty else {
            completion(false)
            return
        }
        DispatchQueue.global(qos: .utility).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            process.arguments = ["reset", "Accessibility", bundleID]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            var ok = false
            do {
                try process.run()
                process.waitUntilExit()
                ok = (process.terminationStatus == 0)
                SkyLogger.log("AccessibilityRecovery: reset TCC entry for \(bundleID) (status \(process.terminationStatus))")
            } catch {
                SkyLogger.log("AccessibilityRecovery: failed reset: \(error.localizedDescription)")
            }
            let succeeded = ok
            Task { @MainActor in
                completion(succeeded)
            }
        }
    }
}
