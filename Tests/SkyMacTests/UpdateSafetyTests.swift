import Foundation
import Testing
@testable import SkyMacCore

struct UpdateSafetyTests {
    // Inject OS copy/rename failures while running the real replacement script
    // against disposable bundles. No installed applications are touched.
    @Test(arguments: ["success", "copy", "swap", "restore", "existing"])
    func replacementPreservesRecoverableApp(failure: String) throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("SkyMacUpdate-\(UUID()) ' $()").resolvingSymlinksInPath()
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("new.app")
        let target = root.appendingPathComponent("installed.app")
        let backup = root.appendingPathComponent("backup.app")
        let incoming = root.appendingPathComponent("incoming.app")
        for (app, contents) in [(source, "new"), (target, "old")] {
            let executable = app.appendingPathComponent("Contents/MacOS/SkyMyMac")
            try fm.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: executable)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        }
        var script = AppUpdaterManager.replacementScript
        if failure == "copy" { script = script.replacingOccurrences(of: "/usr/bin/ditto", with: "/usr/bin/false") }
        if failure == "swap" || failure == "restore" {
            let mock = root.appendingPathComponent("mock-mv")
            var body = "#!/bin/bash\nif [ \"$1\" = \(AppUpdaterManager.shellQuote(incoming.path)) ]; then exit 1; fi\n"
            if failure == "restore" {
                body += "if [ \"$1\" = \(AppUpdaterManager.shellQuote(backup.path)) ]; then exit 1; fi\n"
            }
            body += "exec /bin/mv \"$@\"\n"
            try body.write(to: mock, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mock.path)
            script = script.replacingOccurrences(of: "/bin/mv", with: AppUpdaterManager.shellQuote(mock.path))
        }
        if failure == "existing" {
            try fm.createDirectory(at: incoming, withIntermediateDirectories: true)
            try Data("keep".utf8).write(to: incoming.appendingPathComponent("existing"))
        }
        let scriptURL = root.appendingPathComponent("replace.sh")
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [scriptURL.path, source.path, target.path, backup.path, incoming.path]
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        #expect((process.terminationStatus == 0) == (failure == "success"))
        let oldLocation = (failure == "success" || failure == "restore") ? backup : target
        #expect(try String(contentsOf: oldLocation.appendingPathComponent("Contents/MacOS/SkyMyMac")) == "old")
        #expect(try String(contentsOf: source.appendingPathComponent("Contents/MacOS/SkyMyMac")) == "new")
        if failure == "success" {
            #expect(try String(contentsOf: target.appendingPathComponent("Contents/MacOS/SkyMyMac")) == "new")
        }
        if failure == "existing" {
            #expect(fm.fileExists(atPath: incoming.appendingPathComponent("existing").path))
        } else {
            #expect(!fm.fileExists(atPath: incoming.path))
        }
    }
}
