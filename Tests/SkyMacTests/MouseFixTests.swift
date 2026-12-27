import Testing
import Foundation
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

    @Test
    func smoothScrollImpulseNormalizesNotchesDampsTimelineAndAcceleratesProgressively() {
        let gentle = MouseScrollTransform.computeSmoothPixelImpulse(
            rawNotchDelta: 1,
            reverse: false,
            multiplier: 1.0,
            secondsSincePreviousSameDirection: 0.5
        )
        // macOS HID pre-accelerated delta (e.g. 5) must normalize to 1 discrete notch (no double-accel explosion!)
        let hidPreAccelerated = MouseScrollTransform.computeSmoothPixelImpulse(
            rawNotchDelta: 5,
            reverse: false,
            multiplier: 1.0,
            secondsSincePreviousSameDirection: 0.5
        )
        let rapidSustained = MouseScrollTransform.computeSmoothPixelImpulse(
            rawNotchDelta: 1,
            reverse: false,
            multiplier: 1.0,
            secondsSincePreviousSameDirection: 0.025,
            consecutiveFastTicks: 4
        )
        let slowFine = MouseScrollTransform.computeSmoothPixelImpulse(
            rawNotchDelta: 1,
            reverse: false,
            multiplier: 0.2,
            secondsSincePreviousSameDirection: 0.5
        )
        let shiftTimeline = MouseScrollTransform.computeSmoothPixelImpulse(
            rawNotchDelta: 1,
            reverse: false,
            multiplier: 1.0,
            secondsSincePreviousSameDirection: 0.5,
            isHorizontalPrecision: true
        )
        let inverted = MouseScrollTransform.computeSmoothPixelImpulse(
            rawNotchDelta: 1,
            reverse: true,
            multiplier: 2.0,
            secondsSincePreviousSameDirection: 0.5
        )

        #expect(gentle == 32.0)
        #expect(hidPreAccelerated == gentle)
        #expect(slowFine > 5.0 && slowFine < 8.0)
        #expect(shiftTimeline == gentle * 0.5)
        #expect(rapidSustained > gentle * 2.0 && rapidSustained < gentle * 3.0)
        #expect(inverted == -gentle * 2.0)
    }

    @Test
    func criticallyDampedSpringScrollHasZeroOvershootAndSmoothConvergence() {
        var remaining = 32.0
        var velocity = remaining * MouseScrollSmoothness.standard.springOmega * 0.25
        var totalMoved = 0.0

        for _ in 0..<60 { // 500ms at 120Hz
            let res = MouseScrollTransform.stepCriticallyDampedSpring(
                remaining: remaining,
                velocity: velocity,
                omega: MouseScrollSmoothness.standard.springOmega,
                dt: 1.0 / 120.0
            )
            #expect(res.remaining >= -0.0001) // Strictly zero overshoot
            #expect(res.stepDelta >= 0.0)     // Monotonic smooth progression
            remaining = res.remaining
            velocity = res.velocity
            totalMoved += res.stepDelta
        }

        #expect(abs(totalMoved - 32.0) < 0.2)
        #expect(remaining < 0.2)
    }

    @Test
    func hardStopScrollPhasesPreventOverscrollGapByDefault() {
        let offBegan = MouseScrollTransform.resolvedScrollPhases(phase: 1, elasticBounceEnabled: false)
        let offChanged = MouseScrollTransform.resolvedScrollPhases(phase: 2, elasticBounceEnabled: false)
        let offEnded = MouseScrollTransform.resolvedScrollPhases(phase: 4, elasticBounceEnabled: false)
        #expect(offBegan.scrollPhase == 0 && offBegan.momentumPhase == 0)
        #expect(offChanged.scrollPhase == 0 && offChanged.momentumPhase == 0)
        #expect(offEnded.scrollPhase == 0 && offEnded.momentumPhase == 0)

        let onChanged = MouseScrollTransform.resolvedScrollPhases(phase: 2, elasticBounceEnabled: true)
        #expect(onChanged.scrollPhase == 2 && onChanged.momentumPhase == 0)

        let shifted = MouseScrollTransform.resolveAxes(deltaY: 2, deltaX: 0, shiftHeld: true, shiftHorizontalEnabled: true)
        #expect(shifted.deltaY == 0 && shifted.deltaX == 2 && shifted.consumedShift == true)

        let unshifted = MouseScrollTransform.resolveAxes(deltaY: 2, deltaX: 0, shiftHeld: false, shiftHorizontalEnabled: true)
        #expect(unshifted.deltaY == 2 && unshifted.deltaX == 0 && unshifted.consumedShift == false)
    }

    @Test
    func skyAISystemPromptInjectsLiveLocalClock() {
        let fixed = Date(timeIntervalSince1970: 1_797_600_000) // Dec 2026
        let tz = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        let prompt = SkyAIManager.buildSystemPrompt(allowToolActions: true, now: fixed, timeZone: tz)
        #expect(prompt.contains("2026"))
        #expect(prompt.contains("Thời gian thực hiện tại"))
        #expect(prompt.contains("Âm lịch"))
        #expect(prompt.contains("GMT+7"))
    }

    @Test
    func skyAIVoiceEngineCleaningWavAndSecMsGec() {
        let cleaned = SkyAIVoiceEngine.cleanForSpeech("**Xin chào** bạn! Xem [tại đây](https://example.com) 🚀 `code`")
        #expect(!cleaned.contains("**"))
        #expect(!cleaned.contains("https://"))
        #expect(!cleaned.contains("🚀"))
        #expect(cleaned.contains("Xin chào bạn!"))
        #expect(cleaned.contains("tại đây"))

        let wav = SkyAIVoiceEngine.wrapPCMAsWAV(pcmData: Data([1, 2, 3, 4]), sampleRate: 24_000)
        #expect(wav.count == 48)
        #expect(String(data: wav.prefix(4), encoding: .ascii) == "RIFF")
        #expect(String(data: wav.subdata(in: 8..<12), encoding: .ascii) == "WAVE")

        let gec = SkyAIVoiceEngine.generateEdgeSecMsGec(now: Date(timeIntervalSince1970: 1_797_600_000))
        #expect(gec.count == 64)
        #expect(gec == gec.uppercased())
    }

    @Test
    @MainActor
    func skyAIZeroKeyBrainWorksWithoutAnyAPIKey() {
        let fixed = Date(timeIntervalSince1970: 1_797_600_000)
        let tz = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current

        let greeting = SkyAIZeroKeyBrain.tryAnswerOffline(query: "Chào bạn", now: fixed, timeZone: tz)
        #expect(greeting != nil)
        #expect(greeting!.text.contains("SkyAI"))

        let lunar = SkyAIZeroKeyBrain.tryAnswerOffline(query: "Hôm nay ngày mấy âm lịch?", now: fixed, timeZone: tz)
        #expect(lunar != nil)
        #expect(lunar!.text.contains("Âm lịch"))

        let pct = SkyAIZeroKeyBrain.tryAnswerOffline(query: "15% của 2 triệu là bao nhiêu?", now: fixed, timeZone: tz)
        #expect(pct != nil)
        #expect(pct!.text.contains("300"))

        let temp = SkyAIZeroKeyBrain.tryAnswerOffline(query: "0 độ C sang độ F", now: fixed, timeZone: tz)
        #expect(temp != nil)
        #expect(temp!.text.contains("32"))

        #expect(SkyAIZeroKeyBrain.extractKnowledgeTopic(raw: "Steve Jobs là ai?", normalized: "steve jobs la ai?") == "Steve Jobs")

        let sampleRSS = "<item><title><![CDATA[Tin nổi bật 1]]></title><link>https://vnexpress.net/a</link></item>"
        let parsed = SkyAIZeroKeyBrain.parseRSSTitlesAndLinks(xml: sampleRSS, maxItems: 3)
        #expect(parsed.count == 1 && parsed[0].title == "Tin nổi bật 1")
    }

    @Test
    func skyAIAlarmAndCountdownIntentParsing() {
        #expect(SkyAIManager.parseAlarmOrCountdownIntent("Báo thức lúc 7 giờ 30 sáng") == .clockAlarm(hour: 7, minute: 30, label: ""))
        #expect(SkyAIManager.parseAlarmOrCountdownIntent("Đặt báo thức 8 giờ tối") == .clockAlarm(hour: 20, minute: 0, label: ""))
        #expect(SkyAIManager.parseAlarmOrCountdownIntent("Báo thức 14:15") == .clockAlarm(hour: 14, minute: 15, label: ""))
        #expect(SkyAIManager.parseAlarmOrCountdownIntent("Đếm ngược 30 giây") == .countdown(seconds: 30, isAlarm: false, label: ""))
        #expect(SkyAIManager.parseAlarmOrCountdownIntent("Hẹn giờ 1 phút 30 giây") == .countdown(seconds: 90, isAlarm: false, label: ""))
        #expect(SkyAIManager.parseAlarmOrCountdownIntent("Báo thức sau 10 phút nữa") == .countdown(seconds: 600, isAlarm: true, label: ""))
        #expect(SkyAIManager.parseAlarmOrCountdownIntent("Tắt báo thức") == .stop)
        #expect(SkyAIManager.parseAlarmOrCountdownIntent("Bạn có thể báo thức cho tôi được không") == .askCapability)
    }
}
