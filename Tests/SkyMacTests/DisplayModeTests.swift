import Testing
import Foundation
import CoreGraphics
@testable import SkyMacCore

private let retina = DisplayResolution(width: 1470, height: 956, pixelWidth: 2940, pixelHeight: 1912)
private let large = DisplayResolution(width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160)

private func option(_ id: Int32, _ hz: Int, _ res: DisplayResolution = retina) -> DisplayModeOption {
    DisplayModeOption(id: id, resolution: res, milliHertz: hz)
}

private final class FakeDisplayModes: DisplayModeBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var snapshots: [CGDirectDisplayID: DisplayModeCatalog]
    private let failure: CGError

    init(failure: CGError = .success) {
        self.failure = failure
        let modes = [option(1, 60000), option(2, 120000), option(3, 60000, large)]
        self.snapshots = [
            1: DisplayModeCatalog(current: modes[0], modes: modes),
            2: DisplayModeCatalog(current: modes[1], modes: modes)
        ]
    }

    func catalog(for display: CGDirectDisplayID) -> DisplayModeCatalog? {
        lock.lock(); defer { lock.unlock() }
        return snapshots[display]
    }

    func apply(_ mode: DisplayModeOption, to display: CGDirectDisplayID) -> CGError {
        lock.lock(); defer { lock.unlock() }
        guard failure == .success else { return failure }
        guard let snap = snapshots[display], snap.modes.contains(mode) else { return .illegalArgument }
        snapshots[display] = DisplayModeCatalog(current: mode, modes: snap.modes)
        return .success
    }
}

struct DisplayModeTests {
    @Test
    func hiDPIAndRefreshRateFormatting() {
        let low = DisplayResolution(width: 1470, height: 956, pixelWidth: 1470, pixelHeight: 956)
        let current = option(7, 60000)
        let catalog = DisplayModeCatalog(current: current, modes: [option(1, 60000), option(2, 60000, low)])
        #expect(catalog.resolutions.count == 2)
        #expect(retina.isHiDPI)
        #expect(!low.isHiDPI)
        #expect(catalog.rates(for: retina) == [current])
    }

    @Test
    @MainActor
    func fractionalRefreshRates() {
        #expect(option(2, 59940).refreshTitle == "59.94 Hz")
        #expect(option(1, 60000).refreshTitle == "60 Hz")
    }

    @Test
    @MainActor
    func applyModeAndUndo() async throws {
        let manager = DisplayModeManager(backend: FakeDisplayModes())
        manager.refresh(displays: [1, 2])
        manager.selectResolution(large, for: 1)
        for _ in 0..<100 where manager.applyingDisplay != nil {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(manager.catalogs[1]?.current == option(3, 60000, large))
        #expect(manager.previous[1] == option(1, 60000))

        manager.undo(for: 1)
        for _ in 0..<100 where manager.applyingDisplay != nil {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(manager.catalogs[1]?.current == option(1, 60000))
        #expect(manager.previous[1] == nil)
    }

    @Test
    @MainActor
    func rejectedModeExposesError() async throws {
        let manager = DisplayModeManager(backend: FakeDisplayModes(failure: .failure))
        manager.refresh(displays: [1])
        manager.select(option(2, 120000), for: 1)
        for _ in 0..<100 where manager.applyingDisplay != nil {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(manager.catalogs[1]?.current == option(1, 60000))
        #expect(manager.errors[1] != nil)
    }
}
