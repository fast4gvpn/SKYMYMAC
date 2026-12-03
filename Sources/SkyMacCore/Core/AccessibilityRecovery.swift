import Foundation
import ApplicationServices

/// Automatically resets a stale TCC Accessibility entry once per app version
/// when running with ad-hoc signing so the user only has to toggle the switch once.
@MainActor
public enum AccessibilityRecovery {
    private static let lastResetVersionKey = "skymac_ax_recovery_version"

    public static func handleLaunch(defaults: UserDefaults = .standard) {
        if AXIsProcessTrusted() { return }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.4.0"
        guard defaults.string(forKey: lastResetVersionKey) != version else { return }

        // Only auto-reset TCC once per version if running an unsigned / ad-hoc signed bundle.
        // Self-signed ("SkyMac Self-Signed") or Developer ID signed bundles keep stable TCC identity across updates!
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2.0) {
            let isAdHoc = isBundleAdHocSigned()
            Task { @MainActor in
                // Re-check after 2s in case tccd was still validating the binary at launch
                if AXIsProcessTrusted() { return }
                guard isAdHoc else { return }
                guard UserDefaults.standard.string(forKey: lastResetVersionKey) != version else { return }

                resetAccessibilityPermission {
                    UserDefaults.standard.set(version, forKey: lastResetVersionKey)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                        _ = AXIsProcessTrustedWithOptions(options)
                    }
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
            let output = String(data: data, encoding: .utf8) ?? ""
            return output.contains("flags=0x2(adhoc)") || output.contains("Signature=adhoc")
        } catch {
            return false
        }
    }

    public static func forceResetAndPrompt() {
        KeyInterceptor.shared.stop()
        resetAccessibilityPermission {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                _ = AXIsProcessTrustedWithOptions(options)
                PermissionsManager.shared.openSettings(urlString: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
            }
        }
    }

    private static func resetAccessibilityPermission(completion: @escaping @MainActor () -> Void) {
        guard let bundleID = Bundle.main.bundleIdentifier, !bundleID.isEmpty else {
            completion()
            return
        }
        DispatchQueue.global(qos: .utility).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            process.arguments = ["reset", "Accessibility", bundleID]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
                process.waitUntilExit()
                SkyLogger.log("AccessibilityRecovery: reset TCC entry for \(bundleID) (status \(process.terminationStatus))")
            } catch {
                SkyLogger.log("AccessibilityRecovery: failed reset: \(error.localizedDescription)")
            }
            Task { @MainActor in
                completion()
            }
        }
    }
}
