import Testing
import Foundation
import CoreGraphics
@testable import SkyMacCore

struct NotchNeikLiquidGlassTests {

    @Test
    func vietnameseLunarCalendarMatchesKnownDates() {
        let tet2024 = VietnameseLunarCalendar.fromSolar(day: 10, month: 2, year: 2024)
        #expect(tet2024.day == 1)
        #expect(tet2024.month == 1)
        #expect(tet2024.year == 2024)
        #expect(tet2024.isLeapMonth == false)
        #expect(tet2024.canChiYear == "Giáp Thìn")
        #expect(tet2024.specialDayLabel == "Mùng 1 Tết")

        let tet2025 = VietnameseLunarCalendar.fromSolar(day: 29, month: 1, year: 2025)
        #expect(tet2025.day == 1)
        #expect(tet2025.month == 1)
        #expect(tet2025.year == 2025)
        #expect(tet2025.canChiYear == "Ất Tỵ")

        let tet2026 = VietnameseLunarCalendar.fromSolar(day: 17, month: 2, year: 2026)
        #expect(tet2026.day == 1)
        #expect(tet2026.month == 1)
        #expect(tet2026.year == 2026)
        #expect(tet2026.canChiYear == "Bính Ngọ")
        #expect(tet2026.shortLabel == "1/1 ÂL")

        let trungThu2025 = VietnameseLunarCalendar.fromSolar(day: 6, month: 10, year: 2025)
        #expect(trungThu2025.day == 15)
        #expect(trungThu2025.month == 8)
        #expect(trungThu2025.specialDayLabel == "Tết Trung Thu")
    }

    @Test
    func liquidGlassBevelSlopeAndDualLobeSpecular() {
        let outer = LiquidGlassOptics.bevelSlope(normalizedDepth: 0.0, falloff: 2.0)
        let mid = LiquidGlassOptics.bevelSlope(normalizedDepth: 0.25, falloff: 2.0)
        let inner = LiquidGlassOptics.bevelSlope(normalizedDepth: 1.0, falloff: 2.0)
        #expect(abs(outer - 1.0) < 0.0001)
        #expect(abs(inner - 0.0) < 0.0001)
        #expect(outer > mid && mid > inner)
        #expect(mid < 0.25)

        let direct = LiquidGlassOptics.dualLobeSpecular(normalDotLight: 1.0)
        let grazing = LiquidGlassOptics.dualLobeSpecular(normalDotLight: 0.0)
        let opposing = LiquidGlassOptics.dualLobeSpecular(normalDotLight: -1.0)
        #expect(abs(direct - 1.0) < 0.0001)
        #expect(abs(grazing - 0.0) < 0.0001)
        #expect(abs(opposing - 0.85) < 0.0001)

        #expect(abs(LiquidGlassOptics.lightAngleDegrees(from: CGPoint(x: 0.5, y: 0.5)) - (-48.0)) < 0.001)
        #expect(abs(LiquidGlassOptics.lightAngleDegrees(from: CGPoint(x: 1.0, y: 0.5)) - 0.0) < 0.001)
        #expect(abs(LiquidGlassOptics.lightAngleDegrees(from: CGPoint(x: 0.5, y: 1.0)) - 90.0) < 0.001)
    }

    @Test @MainActor
    func waterTrackerAddRemoveAndWeatherModels() {
        let tracker = NotchWaterTracker()
        tracker.setGoal(ml: 2000)
        let start = tracker.consumedMl
        tracker.addCup(amountMl: 250)
        #expect(tracker.consumedMl == min(6000, start + 250))
        tracker.removeCup(amountMl: 250)
        #expect(tracker.consumedMl == start)
        #expect(tracker.progress >= 0.0 && tracker.progress <= 1.0)

        #expect(NotchWeatherSnapshot.describeWMO(code: 0) == "Trời quang")
        #expect(NotchWeatherSnapshot.symbolForWMO(code: 0, isDay: true) == "sun.max.fill")
        #expect(NotchWeatherSnapshot.symbolForWMO(code: 0, isDay: false) == "moon.stars.fill")
        #expect(NotchWeatherSnapshot.symbolForWMO(code: 95, isDay: true) == "cloud.bolt.rain.fill")
        #expect(IslandBorderEffect.allCases.contains(.liquidPrism))
        #expect(NotchMascotKind.allCases.count == 6)
    }
}
