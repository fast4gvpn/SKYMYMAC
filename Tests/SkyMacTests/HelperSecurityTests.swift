import Foundation
import Testing

struct HelperSecurityTests {
    @Test
    func helperRejectsUserControlledExecutables() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("SkyMacHelperTest-\(UUID())")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let helper = try String(contentsOf: repository.appendingPathComponent("Resources/skymac-power"))
        let region = try #require(helper.range(of: "# BEGIN trusted_executable"))
        let end = try #require(helper.range(of: "# END trusted_executable"))
        let validation = String(helper[region.upperBound..<end.lowerBound])
        let untrusted = root.appendingPathComponent("user-tool")
        try "#!/bin/bash\nexit 0\n".write(to: untrusted, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: untrusted.path)
        let link = root.appendingPathComponent("link-to-user-tool")
        try fm.createSymbolicLink(at: link, withDestinationURL: untrusted)

        for (candidate, shouldPass) in [("/usr/bin/true", true), (untrusted.path, false), (link.path, false)] {
            let script = root.appendingPathComponent("validate.sh")
            try (validation + "\ntrusted_executable \"$1\"\n").write(to: script, atomically: true, encoding: .utf8)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [script.path, candidate]
            let pipe = Pipe()
            process.standardOutput = pipe
            try process.run()
            let output = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            #expect((process.terminationStatus == 0) == shouldPass)
            if shouldPass {
                #expect(String(data: output, encoding: .utf8) == "/usr/bin/true")
            }
        }
        #expect(!helper.contains("/opt/homebrew/"))
    }
}
