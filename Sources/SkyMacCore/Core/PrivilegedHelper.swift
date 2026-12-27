import Foundation

public enum PrivilegedHelper {
    public static let powerPath = "/Library/PrivilegedHelperTools/com.opensource.skymac.power"
    public static let smcPath = "/Library/PrivilegedHelperTools/com.opensource.skymac.smc"
    public static let sudoersPath = "/etc/sudoers.d/skymac_power"
    public static let requiredVersion = 17
    public static let ntfsMinVersion = 17
    public static let adBlockMinVersion = 13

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

    public static func runPowerCommand(_ arguments: [String], stdinData: Data? = nil) -> (exitCode: Int32, output: String) {
        guard isInstalled else { return (-1, "Helper not installed") }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        process.arguments = ["-n", powerPath] + arguments
        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = outPipe

        var inPipe: Pipe?
        if stdinData != nil {
            let p = Pipe()
            process.standardInput = p
            inPipe = p
        }

        do {
            try process.run()
            if let dataToWrite = stdinData, let writer = inPipe?.fileHandleForWriting {
                // Write stdin on a background thread so large payloads cannot deadlock stdout reading
                DispatchQueue.global(qos: .userInitiated).async {
                    try? writer.write(contentsOf: dataToWrite)
                    try? writer.close()
                }
            }
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let out = String(data: data, encoding: .utf8) ?? ""
            return (process.terminationStatus, out.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            return (-1, error.localizedDescription)
        }
    }

    private static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func appleScriptEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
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

        // Stage in a strict 0700 /private/tmp directory so other local users cannot tamper during UAC/auth prompt
        let stageDir = URL(fileURLWithPath: "/private/tmp/skymac-helper-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: stageDir) }

        do {
            try fm.createDirectory(at: stageDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let stagedSMC = stageDir.appendingPathComponent("smc")
            let stagedPower = stageDir.appendingPathComponent("skymac-power")
            let stagedScript = stageDir.appendingPathComponent("install-helper.sh")
            try fm.copyItem(at: smcSrc, to: stagedSMC)
            try fm.copyItem(at: powerSrc, to: stagedPower)
            try fm.copyItem(at: scriptSrc, to: stagedScript)

            let ntfsSrc = resURL.appendingPathComponent("ntfs/ntfs-3g-macfuse")
            var ntfsArg = ""
            if fm.fileExists(atPath: ntfsSrc.path) {
                let stagedNtfs = stageDir.appendingPathComponent("ntfs-3g-macfuse")
                try fm.copyItem(at: ntfsSrc, to: stagedNtfs)
                ntfsArg = " \(shellQuote(stagedNtfs.path))"
            }

            let user = NSUserName()
            let cmd = "/bin/bash \(shellQuote(stagedScript.path)) \(shellQuote(stagedSMC.path)) \(shellQuote(stagedPower.path)) \(shellQuote(user))\(ntfsArg)"
            let appleScript = "do shell script \"\(appleScriptEscape(cmd))\" with administrator privileges"

            let proc = Process()
            let pipe = Pipe()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", appleScript]
            proc.standardOutput = pipe
            proc.standardError = pipe
            try proc.run()
            let errData = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            if proc.terminationStatus != 0 {
                let errOut = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                SkyLogger.log("PrivilegedHelper install failed (exit \(proc.terminationStatus)): \(errOut)")
                return false
            }
            return isInstalled
        } catch {
            SkyLogger.log("PrivilegedHelper install error: \(error.localizedDescription)")
            return false
        }
    }
}
