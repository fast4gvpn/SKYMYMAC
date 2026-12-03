import Testing
import CoreGraphics
@testable import SkyMacCore

struct MouseFixTests {
    @Test
    func invertOnlyDiscreteMouseScrollAndKeepTrackpadUntouched() {
        #expect(MouseScrollTransform.shouldInvert(isContinuousTrackpad: false, reverseMouseEnabled: true) == true)
        #expect(MouseScrollTransform.shouldInvert(isContinuousTrackpad: true, reverseMouseEnabled: true) == false)
        #expect(MouseScrollTransform.shouldInvert(isContinuousTrackpad: false, reverseMouseEnabled: false) == false)

        if let mouseScroll = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: 3, wheel2: -2, wheel3: 0) {
            mouseScroll.setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)
            MouseScrollTransform.apply(to: mouseScroll, reverseVertical: true, reverseHorizontal: true, multiplier: 2.0)
            #expect(mouseScroll.getIntegerValueField(.scrollWheelEventDeltaAxis1) == -6)
            #expect(mouseScroll.getIntegerValueField(.scrollWheelEventDeltaAxis2) == 2)
        }

        if let trackpadScroll = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 5, wheel2: 0, wheel3: 0) {
            trackpadScroll.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            let beforeDelta = trackpadScroll.getIntegerValueField(.scrollWheelEventDeltaAxis1)
            let beforePoint = trackpadScroll.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
            MouseScrollTransform.apply(to: trackpadScroll, reverseVertical: true, reverseHorizontal: true, multiplier: 2.0)
            #expect(trackpadScroll.getIntegerValueField(.scrollWheelEventDeltaAxis1) == beforeDelta)
            #expect(trackpadScroll.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == beforePoint)
        }
    }
}
