import Testing
import Foundation
@testable import SkyMacCore

struct StartupTests {
    @Test
    func readLaunchAgentPlists() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("SkyMyMacStartupTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: dir) }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let enabledPlist: [String: Any] = ["Label": "com.example.enabled", "Program": "/Applications/Utilities/Example.app/Contents/MacOS/helper"]
        let disabledPlist: [String: Any] = ["Label": "com.google.keystone.agent", "ProgramArguments": ["/usr/bin/false"], "Disabled": true]

        let d1 = try PropertyListSerialization.data(fromPropertyList: enabledPlist, format: .xml, options: 0)
        let d2 = try PropertyListSerialization.data(fromPropertyList: disabledPlist, format: .xml, options: 0)
        try d1.write(to: dir.appendingPathComponent("a.plist"))
        try d2.write(to: dir.appendingPathComponent("b.plist"))

        let agents = StartupManager.readAgents(in: dir, isUser: true).sorted { $0.label < $1.label }
        #expect(agents.count == 2)
        #expect(agents[0].label == "com.example.enabled")
        #expect(agents[0].isEnabled == true)
        #expect(agents[0].appName == "Example")
        #expect(agents[1].label == "com.google.keystone.agent")
        #expect(agents[1].isEnabled == false)
        #expect(agents[1].appName == "Google Chrome")
    }
}
