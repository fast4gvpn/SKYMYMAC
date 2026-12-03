import Testing
import CoreGraphics
@testable import SkyMacCore

struct WindowSnapTests {
    @Test
    @MainActor
    func targetRectCalculations() {
        let screen = CGRect(x: 0, y: 25, width: 1440, height: 875)
        let current = CGRect(x: 100, y: 100, width: 600, height: 400)

        let left = WindowSnapManager.targetRect(for: .leftHalf, in: screen, currentFrame: current)
        #expect(left == CGRect(x: 0, y: 25, width: 720, height: 875))

        let topRight = WindowSnapManager.targetRect(for: .topRight, in: screen, currentFrame: current)
        #expect(topRight == CGRect(x: 720, y: 25, width: 720, height: 438))

        let center = WindowSnapManager.targetRect(for: .center, in: screen, currentFrame: current)
        #expect(center.size == current.size)
        #expect(center.origin.x == 420)
    }

    @Test
    func frameHistorySaveAndRestore() {
        var history = WindowFrameHistory<String>()
        let original = CGRect(x: 120, y: 120, width: 800, height: 600)
        let snapped = CGRect(x: 0, y: 25, width: 720, height: 875)

        history.recordBeforeSnap(key: "win1", currentFrame: original)
        history.recordAfterSnap(key: "win1", appliedFrame: snapped)

        // Snapping a second time shouldn't overwrite the pre-snap original frame
        history.recordBeforeSnap(key: "win1", currentFrame: snapped)
        let restored = history.popRestoreFrame(for: "win1")
        #expect(restored == original)
        #expect(history.popRestoreFrame(for: "win1") == nil)
    }

    @Test
    func proportionalMultiDisplayScaling() {
        let src = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let dst = CGRect(x: 1440, y: 0, width: 2880, height: 1800)
        let frame = CGRect(x: 0, y: 0, width: 720, height: 450)
        let scaled = WindowFrameHistory<String>.scaledFrame(frame, from: src, to: dst)
        #expect(scaled.width == 1440)
        #expect(scaled.height == 900)
        #expect(scaled.minX == 1440)
    }
}
