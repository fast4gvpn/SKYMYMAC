import Testing
import Foundation
import CoreGraphics
@testable import SkyMacCore

struct ShortcutTests {
    @MainActor
    private func makeManager() -> (ShortcutManager, UserDefaults, String) {
        let suite = "SkyMac.ShortcutTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        return (ShortcutManager(defaults: defaults), defaults, suite)
    }

    @Test
    func defaultMatchingAndReverseSwitcher() {
        let config = ShortcutConfiguration()
        #expect(config.match(8, flags: [.maskCommand, .maskShift])?.action == .clipboard)
        #expect(config.match(49, flags: [.maskControl])?.action == .toggleVietnamese)
        #expect(config.match(48, flags: [.maskAlternate])?.action == .switchWindows)
        #expect(config.match(48, flags: [.maskAlternate, .maskShift])?.reversed == true)
        #expect(config.match(123, flags: [.maskControl, .maskAlternate])?.action == .leftHalf)
        #expect(config.match(8, flags: [.maskCommand]) == nil)
    }

    @Test
    @MainActor
    func conflictDetectionAndPersistence() {
        let (manager, defaults, suite) = makeManager()
        defer { defaults.removePersistentDomain(forName: suite) }

        // Conflict with clipboard default (Cmd+Shift+C = keyCode 8)
        let conflictErr = manager.set(.init(8, [.maskCommand, .maskShift]), action: .maximize, index: 0)
        #expect(conflictErr != nil)

        // Valid custom shortcut
        let custom = ShortcutBinding(17, [.maskCommand, .maskControl])
        #expect(manager.set(custom, action: .clipboard, index: 0) == nil)

        // Persists across reload
        let reloaded = ShortcutManager(defaults: defaults)
        #expect(reloaded.configuration.match(17, flags: [.maskCommand, .maskControl])?.action == .clipboard)

        reloaded.restoreAll()
        #expect(reloaded.configuration.match(8, flags: [.maskCommand, .maskShift])?.action == .clipboard)
    }

    @Test
    @MainActor
    func invalidShortcutValidation() {
        #expect(ShortcutConfiguration.invalidReason(.init(0, []), action: .clipboard) != nil)
        #expect(ShortcutConfiguration.invalidReason(.init(48, .maskShift), action: .switchWindows) != nil)
        #expect(ShortcutConfiguration.invalidReason(.init(122, []), action: .clipboard) == nil) // F1 allowed
    }
}
