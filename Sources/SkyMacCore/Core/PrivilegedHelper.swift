import Foundation

public enum PrivilegedHelper {
    public static let powerPath = "/Library/PrivilegedHelperTools/com.opensource.skymac.power"
    public static let smcPath = "/Library/PrivilegedHelperTools/com.opensource.skymac.smc"
    public static let sudoersPath = "/etc/sudoers.d/skymac_power"
    public static let requiredVersion = 10
    public static let ntfsMinVersion = 12
    public static let adBlockMinVersion = 11

    public static var isInstalled: Bool {
        let fm = FileManager.default
        return fm.isExecutableFile(atPath: powerPath)
            && fm.isExecutableFile(atPath: smcPath)
            && fm.fileExists(atPath: sudoersPath)
    }

    public static func installedVersion() -> Int {
        guard isInstalled else { return 0 }
        let res = runPowerCommand(["version"])
        guard res.exitCode == 0 else { return 0 }
        if let raw = res.output.split(separator: ":").last,
           let ver = Int(raw.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return ver
        }
        return 0
    }

    public static func runPowerCommand(_ arguments: [String]) -> (exitCode: Int32, output: String) {
        guard isInstalled else { return (-1, "Helper not installed") }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        process.arguments = ["-n", powerPath] + arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let out = String(data: data, encoding: .utf8) ?? ""
            return (process.terminationStatus, out.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            return (-1, error.localizedDescription)
        }
    }

    public static func install() -> Bool {
        guard let resURL = Bundle.main.resourceURL else { return false }
        let smcSrc = resURL.appendingPathComponent("smc")
        let powerSrc = resURL.appendingPathComponent("skymac-power")
        let scriptSrc = resURL.appendingPathComponent("install-helper.sh")

        let fm = FileManager.default
        guard fm.fileExists(atPath: smcSrc.path),
              fm.fileExists(atPath: powerSrc.path),
              fm.fileExists(atPath: scriptSrc.path) else {
            SkyLogger.log("PrivilegedHelper: Missing resource files in bundle.")
            return false
        }

        // Stage in /private/tmp so root isn't blocked by TCC on ~/Documents
        let stageDir = URL(fileURLWithPath: "/private/tmp/skymac-helper-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: stageDir) }

        do {
            try fm.createDirectory(at: stageDir, withIntermediateDirectories: true)
            let stagedSMC = stageDir.appendingPathComponent("smc")
            let stagedPower = stageDir.appendingPathComponent("skymac-power")
            let stagedScript = stageDir.appendingPathComponent("install-helper.sh")
            try fm.copyItem(at: smcSrc, to: stagedSMC)
            try fm.copyItem(at: powerSrc, to: stagedPower)
            try fm.copyItem(at: scriptSrc, to: stagedScript)

            let user = NSUserName()
            let cmd = "bash '\(stagedScript.path)' '\(stagedSMC.path)' '\(stagedPower.path)' '\(user)'"
            let appleScript = "do shell script \"\(cmd)\" with administrator privileges"

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", appleScript]
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0 && isInstalled
        } catch {
            SkyLogger.log("PrivilegedHelper install error: \(error.localizedDescription)")
            return false
        }
    }
}
