import Foundation
import AppKit
import os

public enum SkyLogger {
    public static let appVersion = "1.7.6"
    private static let logger = os.Logger(subsystem: "com.opensource.skymac", category: "app")
    private static let queue = DispatchQueue(label: "com.opensource.skymac.log", qos: .utility)
    private static let logURL = FileManager.default.temporaryDirectory.appendingPathComponent("skymac.log")

    public static func log(_ message: String) {
        logger.info("\(message, privacy: .public)")
        let line = "[\(ISO8601DateFormatter().string(from: Date()))] \(message)\n"
        queue.async {
            guard let data = line.data(using: .utf8) else { return }
            if FileManager.default.fileExists(atPath: logURL.path) {
                if let handle = try? FileHandle(forWritingTo: logURL) {
                    _ = try? handle.seekToEnd()
                    try? handle.write(contentsOf: data)
                    try? handle.close()
                }
            } else {
                try? data.write(to: logURL, options: .atomic)
            }
        }
    }

    /// Generates a privacy-safe diagnostic bug report (no personal paths or clipboard data),
    /// copies it to the Clipboard, and opens Zalo support chat.
    @MainActor
    public static func copyBugReportAndOpenZalo() {
        let osVer = ProcessInfo.processInfo.operatingSystemVersionString
        let ramGB = Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0).rounded())
        var arch = "Apple Silicon"
        #if arch(x86_64)
        arch = "Intel x86_64"
        #endif

        var tailLines: [String] = []
        if let raw = try? String(contentsOf: logURL, encoding: .utf8) {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            tailLines = raw
                .components(separatedBy: .newlines)
                .filter { !$0.isEmpty }
                .suffix(6)
                .map { $0.replacingOccurrences(of: home, with: "~") }
        }

        var report = """
        [Báo lỗi / Góp ý SkyMyMac v\(appVersion)]
        • macOS: \(osVer) (\(arch) • RAM \(ramGB)GB)
        • Quyền: AX=\(AXIsProcessTrusted() ? "OK" : "Thiếu"), Helper=v\(PrivilegedHelper.installedVersion())
        • Mô tả vấn đề gặp phải: 
        """
        if !tailLines.isEmpty {
            report += "\n--- Log gần nhất ---\n" + tailLines.joined(separator: "\n")
        }

        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(report, forType: .string)

        if let url = URL(string: "https://zalo.me/0868326832") {
            NSWorkspace.shared.open(url)
        }
    }
}
