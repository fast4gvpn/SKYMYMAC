import Foundation
import SwiftUI
import AppKit

// MARK: - Liquid Glass 2.0 Optical Model (Inspired by QWEA0/Liquid-Glass-Android & NotchNeik glass.hlsl)

/// Pure optical math helpers for Liquid Glass 2.0 (SDF bevel slope, dual-lobe directional specular,
/// and chromatic dispersion fringe offsets). Unit-tested and shared by the SwiftUI optical shell.
public enum LiquidGlassOptics {
    /// Inverse-power gravitational-lens bevel slope from `GlassLensRenderer.kt`:
    /// `t = 0` at outer edge -> `slope = 1.0`; `t = 1` at inner flat interior -> `slope = 0.0`.
    public static func bevelSlope(normalizedDepth t: Double, falloff: Double = 2.0) -> Double {
        let clamped = max(0.0, min(1.0, t))
        if falloff > 0.001 {
            let gB = pow(5.0, -falloff)
            return max(0.0, min(1.0, (pow(1.0 + 4.0 * clamped, -falloff) - gB) / (1.0 - gB)))
        }
        let edge = 1.0 - clamped
        return edge * edge
    }

    /// Dual-lobe rim specular intensity from `GlassLensRenderer.kt` & `NotchNeik/glass.hlsl`:
    /// captures both direct light-facing rim (`max(dl, 0)^2`) and opposite back-wall internal reflection (`0.85 * max(-dl, 0)^2`).
    public static func dualLobeSpecular(normalDotLight dl: Double) -> Double {
        let clamped = max(-1.0, min(1.0, dl))
        let front = max(clamped, 0.0)
        let back = max(-clamped, 0.0)
        return front * front + 0.85 * back * back
    }

    /// Converts a normalized pointer position in `[0, 1] x [0, 1]` into a unit 2D light direction vector
    /// and angle in degrees for directional specular rim sweeps.
    public static func lightAngleDegrees(from pointerUnit: CGPoint) -> Double {
        let dx = Double(pointerUnit.x - 0.5)
        let dy = Double(pointerUnit.y - 0.5)
        if abs(dx) < 0.005 && abs(dy) < 0.005 {
            return -48.0 // Default top-left studio rim light
        }
        return atan2(dy, dx) * 180.0 / .pi
    }
}

/// GPU-accelerated Liquid Glass 2.0 optical lens overlay combining:
/// 1. Curved glass bevel thickness compression ring
/// 2. Physical RGB chromatic dispersion fringes along the edge normal (cyan/blue + rose/amber split)
/// 3. Dual-lobe directional specular rim following real-time cursor position
/// 4. Localized liquid specular caustic bloom under the cursor
public struct LiquidGlassOpticalOverlay: View {
    public let cornerRadius: CGFloat
    public let accentColor: Color
    public let secondaryColor: Color
    public let pointerUnit: CGPoint
    public let isExpanded: Bool
    public let energy: Double
    public let intensity: Double

    public init(
        cornerRadius: CGFloat,
        accentColor: Color,
        secondaryColor: Color,
        pointerUnit: CGPoint = CGPoint(x: 0.28, y: 0.18),
        isExpanded: Bool = false,
        energy: Double = 0.25,
        intensity: Double = 1.0
    ) {
        self.cornerRadius = cornerRadius
        self.accentColor = accentColor
        self.secondaryColor = secondaryColor
        self.pointerUnit = pointerUnit
        self.isExpanded = isExpanded
        self.energy = energy
        self.intensity = intensity
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let lightAngle = LiquidGlassOptics.lightAngleDegrees(from: pointerUnit)
        let px = max(0.05, min(0.95, pointerUnit.x))
        let py = max(0.05, min(0.95, pointerUnit.y))
        let strength = max(0.25, min(1.3, intensity))

        ZStack {
            // 1. Curved optical bevel compression ring (simulated SDF inner lens meniscus)
            shape
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.22 * strength),
                            accentColor.opacity(0.10 * strength),
                            Color.black.opacity(0.18 * strength),
                            Color.white.opacity(0.14 * strength)
                        ],
                        startPoint: UnitPoint(x: px, y: max(0.0, py - 0.15)),
                        endPoint: UnitPoint(x: 1.0 - px, y: min(1.0, 1.0 - py + 0.15))
                    ),
                    lineWidth: isExpanded ? 5.5 : 4.0
                )
                .blur(radius: 1.4)

            // 2. Localized liquid lens caustic glow following cursor
            RadialGradient(
                colors: [
                    Color.white.opacity((0.18 + energy * 0.08) * strength),
                    accentColor.opacity(0.10 * strength),
                    Color.clear
                ],
                center: UnitPoint(x: px, y: py),
                startRadius: 2,
                endRadius: isExpanded ? 155 : 78
            )
            .blendMode(.plusLighter)

            // 3. Physical RGB Chromatic Dispersion Fringes (outer cyan/blue + opposing rose/amber)
            shape
                .inset(by: 0.4)
                .strokeBorder(
                    AngularGradient(
                        gradient: Gradient(stops: [
                            .init(color: Color(red: 0.20, green: 0.90, blue: 1.0).opacity(0.62 * strength), location: 0.00),
                            .init(color: Color.white.opacity(0.08 * strength), location: 0.18),
                            .init(color: Color(red: 1.0, green: 0.34, blue: 0.68).opacity(0.52 * strength), location: 0.48),
                            .init(color: Color.white.opacity(0.06 * strength), location: 0.72),
                            .init(color: Color(red: 0.46, green: 0.64, blue: 1.0).opacity(0.55 * strength), location: 0.88),
                            .init(color: Color(red: 0.20, green: 0.90, blue: 1.0).opacity(0.62 * strength), location: 1.00)
                        ]),
                        center: .center,
                        angle: .degrees(lightAngle)
                    ),
                    lineWidth: isExpanded ? 1.5 : 1.25
                )
                .blur(radius: 0.45)

            // 4. Dual-lobe directional specular highlight (direct facing lobe + 85% back-wall internal reflection)
            shape
                .strokeBorder(
                    AngularGradient(
                        gradient: Gradient(stops: [
                            .init(color: Color.white.opacity(0.88 * strength), location: 0.00),
                            .init(color: Color.white.opacity(0.24 * strength), location: 0.12),
                            .init(color: Color.white.opacity(0.03 * strength), location: 0.26),
                            .init(color: Color.white.opacity(0.20 * strength), location: 0.40),
                            .init(color: Color.white.opacity(0.72 * strength), location: 0.50),
                            .init(color: Color.white.opacity(0.18 * strength), location: 0.62),
                            .init(color: Color.white.opacity(0.03 * strength), location: 0.76),
                            .init(color: Color.white.opacity(0.26 * strength), location: 0.89),
                            .init(color: Color.white.opacity(0.88 * strength), location: 1.00)
                        ]),
                        center: .center,
                        angle: .degrees(lightAngle)
                    ),
                    lineWidth: isExpanded ? 1.35 : 1.1
                )

            // 5. Inner hairline crystal meniscus bevel
            shape
                .inset(by: 2.2)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.18 * strength),
                            Color.clear,
                            secondaryColor.opacity(0.14 * strength)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.7
                )
        }
        .clipShape(shape)
        .allowsHitTesting(false)
    }
}

// MARK: - Vietnamese Lunar Calendar Engine (GMT+7, Ho Ngoc Duc Astronomical Algorithm)

public struct VietnameseLunarDate: Equatable, Sendable {
    public let day: Int
    public let month: Int
    public let year: Int
    public let isLeapMonth: Bool
    public let canChiYear: String
    public let canChiDay: String
    public let specialDayLabel: String?

    public var shortLabel: String {
        let leap = isLeapMonth ? "N" : ""
        return "\(day)/\(month)\(leap) ÂL"
    }

    public var fullLabel: String {
        let leap = isLeapMonth ? " nhuận" : ""
        return "Ngày \(day) tháng \(month)\(leap) (\(canChiYear))"
    }
}

public enum VietnameseLunarCalendar {
    private static let can = ["Giáp", "Ất", "Bính", "Đinh", "Mậu", "Kỷ", "Canh", "Tân", "Nhâm", "Quý"]
    private static let chi = ["Tý", "Sửu", "Dần", "Mão", "Thìn", "Tỵ", "Ngọ", "Mùi", "Thân", "Dậu", "Tuất", "Hợi"]

    /// Converts a Gregorian calendar date to exact Vietnamese Lunar date (UTC+7 by default).
    public static func fromSolar(day: Int, month: Int, year: Int, timeZoneHours: Double = 7.0) -> VietnameseLunarDate {
        let dayNumber = jdFromDate(dd: day, mm: month, yy: year)
        let k = Int(floor((Double(dayNumber) - 2415021.076998695) / 29.530588853))
        var monthStart = getNewMoonDay(k: k + 1, timeZone: timeZoneHours)
        if monthStart > dayNumber {
            monthStart = getNewMoonDay(k: k, timeZone: timeZoneHours)
        }
        var a11 = getLunarMonth11(yy: year, timeZone: timeZoneHours)
        var b11 = a11
        var lunarYear: Int
        if a11 >= monthStart {
            lunarYear = year
            a11 = getLunarMonth11(yy: year - 1, timeZone: timeZoneHours)
        } else {
            lunarYear = year + 1
            b11 = getLunarMonth11(yy: year + 1, timeZone: timeZoneHours)
        }
        let lunarDay = dayNumber - monthStart + 1
        let diff = Int(floor(Double(monthStart - a11) / 29.0))
        var lunarLeap = false
        var lunarMonth = diff + 11
        if b11 - a11 > 365 {
            let leapMonthDiff = getLeapMonthOffset(a11: a11, timeZone: timeZoneHours)
            if diff >= leapMonthDiff {
                lunarMonth = diff + 10
                if diff == leapMonthDiff {
                    lunarLeap = true
                }
            }
        }
        if lunarMonth > 12 {
            lunarMonth -= 12
        }
        if lunarMonth >= 11 && diff < 4 {
            lunarYear -= 1
        }

        let yearCan = can[(lunarYear + 6) % 10]
        let yearChi = chi[(lunarYear + 8) % 12]
        let dayCan = can[(dayNumber + 9) % 10]
        let dayChi = chi[(dayNumber + 1) % 12]
        let special = specialLabel(lunarDay: lunarDay, lunarMonth: lunarMonth, isLeap: lunarLeap)

        return VietnameseLunarDate(
            day: lunarDay,
            month: lunarMonth,
            year: lunarYear,
            isLeapMonth: lunarLeap,
            canChiYear: "\(yearCan) \(yearChi)",
            canChiDay: "\(dayCan) \(dayChi)",
            specialDayLabel: special
        )
    }

    public static func fromDate(_ date: Date = Date(), timeZoneHours: Double = 7.0) -> VietnameseLunarDate {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: Int(timeZoneHours * 3600)) ?? .current
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        return fromSolar(
            day: comps.day ?? 1,
            month: comps.month ?? 1,
            year: comps.year ?? 2026,
            timeZoneHours: timeZoneHours
        )
    }

    private static func specialLabel(lunarDay: Int, lunarMonth: Int, isLeap: Bool) -> String? {
        if !isLeap {
            switch (lunarMonth, lunarDay) {
            case (1, 1): return "Mùng 1 Tết"
            case (1, 2): return "Mùng 2 Tết"
            case (1, 3): return "Mùng 3 Tết"
            case (1, 15): return "Rằm Tháng Giêng"
            case (3, 10): return "Giỗ Tổ Hùng Vương"
            case (4, 15): return "Lễ Phật Đản"
            case (5, 5): return "Tết Đoan Ngọ"
            case (7, 15): return "Lễ Vu Lan"
            case (8, 15): return "Tết Trung Thu"
            case (12, 23): return "Ông Công Ông Táo"
            default: break
            }
        }
        if lunarDay == 1 { return "Mùng 1" }
        if lunarDay == 15 { return "Ngày Rằm" }
        return nil
    }

    private static func jdFromDate(dd: Int, mm: Int, yy: Int) -> Int {
        let a = (14 - mm) / 12
        let y = yy + 4800 - a
        let m = mm + 12 * a - 3
        var jd = dd + (153 * m + 2) / 5 + 365 * y + y / 4 - y / 100 + y / 400 - 32045
        if jd < 2299161 {
            jd = dd + (153 * m + 2) / 5 + 365 * y + y / 4 - 32083
        }
        return jd
    }

    private static func newMoon(k: Int) -> Double {
        let T = Double(k) / 1236.85
        let T2 = T * T
        let T3 = T2 * T
        let dr = Double.pi / 180.0
        var jd1 = 2415020.75933 + 29.53058868 * Double(k) + 0.0001178 * T2 - 0.000000155 * T3
        jd1 += 0.00033 * sin((166.56 + 132.87 * T - 0.009173 * T2) * dr)
        let M = 359.2242 + 29.10535608 * Double(k) - 0.0000333 * T2 - 0.00000347 * T3
        let Mpr = 306.0253 + 385.81691806 * Double(k) + 0.0107306 * T2 + 0.00001236 * T3
        let F = 21.2964 + 390.67050646 * Double(k) - 0.0016528 * T2 - 0.00000239 * T3
        var c1 = (0.1734 - 0.000393 * T) * sin(M * dr) + 0.0021 * sin(2 * dr * M)
        c1 -= 0.4068 * sin(Mpr * dr) + 0.0161 * sin(dr * 2 * Mpr)
        c1 -= 0.0004 * sin(dr * 3 * Mpr)
        c1 += 0.0104 * sin(dr * 2 * F) - 0.0051 * sin(dr * (M + Mpr))
        c1 -= 0.0074 * sin(dr * (M - Mpr)) + 0.0004 * sin(dr * (2 * F + M))
        c1 -= 0.0004 * sin(dr * (2 * F - M)) - 0.0006 * sin(dr * (2 * F + Mpr))
        c1 += 0.0010 * sin(dr * (2 * F - Mpr)) + 0.0005 * sin(dr * (2 * Mpr + M))
        let deltaT: Double
        if T < -11 {
            deltaT = 0.001 + 0.000839 * T + 0.0002261 * T2 - 0.00000845 * T3 - 0.000000081 * T * T3
        } else {
            deltaT = -0.000278 + 0.000265 * T + 0.000262 * T2
        }
        return jd1 + c1 - deltaT
    }

    private static func getNewMoonDay(k: Int, timeZone: Double) -> Int {
        Int(floor(newMoon(k: k) + 0.5 + timeZone / 24.0))
    }

    private static func sunLongitude(jdn: Double) -> Double {
        let T = (jdn - 2451545.0) / 36525.0
        let T2 = T * T
        let dr = Double.pi / 180.0
        let M = 357.52910 + 35999.05030 * T - 0.0001559 * T2 - 0.00000048 * T * T2
        let L0 = 280.46645 + 36000.76983 * T + 0.0003032 * T2
        var dl = (1.914600 - 0.004817 * T - 0.000014 * T2) * sin(dr * M)
        dl += (0.019993 - 0.000101 * T) * sin(dr * 2 * M) + 0.000290 * sin(dr * 3 * M)
        var L = (L0 + dl) * dr
        L -= Double.pi * 2.0 * floor(L / (Double.pi * 2.0))
        return L
    }

    private static func getSunLongitude(dayNumber: Int, timeZone: Double) -> Int {
        Int(floor(sunLongitude(jdn: Double(dayNumber) - 0.5 - timeZone / 24.0) / Double.pi * 6.0))
    }

    private static func getLunarMonth11(yy: Int, timeZone: Double) -> Int {
        let off = jdFromDate(dd: 31, mm: 12, yy: yy) - 2415021
        let k = Int(floor(Double(off) / 29.530588853))
        var nm = getNewMoonDay(k: k, timeZone: timeZone)
        let sunLong = getSunLongitude(dayNumber: nm, timeZone: timeZone)
        if sunLong >= 9 {
            nm = getNewMoonDay(k: k - 1, timeZone: timeZone)
        }
        return nm
    }

    private static func getLeapMonthOffset(a11: Int, timeZone: Double) -> Int {
        let k = Int(floor((Double(a11) - 2415021.076998695) / 29.530588853 + 0.5))
        var last = 0
        var i = 1
        var arc = getSunLongitude(dayNumber: getNewMoonDay(k: k + i, timeZone: timeZone), timeZone: timeZone)
        repeat {
            last = arc
            i += 1
            arc = getSunLongitude(dayNumber: getNewMoonDay(k: k + i, timeZone: timeZone), timeZone: timeZone)
        } while arc != last && i < 14
        return i - 1
    }
}

// MARK: - 5 Interactive Notch Mascots (Inspired by NotchNeik: Bolitas, Neko, Pixel, Kitsune, Mochi)

public enum NotchMascotKind: String, CaseIterable, Identifiable, Sendable {
    case off
    case bolitas
    case neko
    case pixel
    case kitsune
    case mochi

    public var id: String { rawValue }

    @MainActor
    public var displayName: String {
        switch self {
        case .off: return tr("Tắt", "Off")
        case .bolitas: return "Bolitas"
        case .neko: return "Neko"
        case .pixel: return "Pixel"
        case .kitsune: return "Kitsune"
        case .mochi: return "Mochi"
        }
    }

    public var accentTint: Color {
        switch self {
        case .off: return .gray
        case .bolitas: return Color(red: 0.45, green: 0.85, blue: 1.0)
        case .neko: return Color(red: 1.0, green: 0.68, blue: 0.84)
        case .pixel: return Color(red: 0.35, green: 0.96, blue: 0.65)
        case .kitsune: return Color(red: 1.0, green: 0.56, blue: 0.28)
        case .mochi: return Color(red: 0.96, green: 0.82, blue: 1.0)
        }
    }
}

/// Interactive vector Notch Mascot rendered via SwiftUI Canvas:
/// tracks cursor gaze, blinks naturally, bounces with music energy, and smiles/blushes when petted.
public struct NotchMascotView: View {
    public let kind: NotchMascotKind
    public var pointerUnit: CGPoint = CGPoint(x: 0.5, y: 0.5)
    public var beatEnergy: Double = 0
    public var isPetted: Bool = false
    public var isPlaying: Bool = false
    public var scale: CGFloat = 1.0

    @State private var blinkPhase: Double = 1.0
    @State private var blinkTimer: Timer? = nil

    public init(
        kind: NotchMascotKind,
        pointerUnit: CGPoint = CGPoint(x: 0.5, y: 0.5),
        beatEnergy: Double = 0,
        isPetted: Bool = false,
        isPlaying: Bool = false,
        scale: CGFloat = 1.0
    ) {
        self.kind = kind
        self.pointerUnit = pointerUnit
        self.beatEnergy = beatEnergy
        self.isPetted = isPetted
        self.isPlaying = isPlaying
        self.scale = scale
    }

    public var body: some View {
        Canvas { ctx, size in
            guard kind != .off else { return }
            let cx = size.width / 2
            let cy = size.height / 2 - CGFloat(isPlaying ? beatEnergy * 1.8 : 0) - (isPetted ? 1.5 : 0)
            let lookX = (pointerUnit.x - 0.5) * 3.0 * scale
            let lookY = (pointerUnit.y - 0.5) * 2.0 * scale
            let eyeDX: CGFloat = 9.0 * scale
            let cheekDX: CGFloat = 15.5 * scale
            let cheekColor = Color(red: 1.0, green: 0.42, blue: 0.62).opacity(isPetted ? 0.92 : 0.45)

            // Optional character ears / silhouette top
            switch kind {
            case .neko:
                drawEar(ctx: &ctx, base: CGPoint(x: cx - 10 * scale, y: cy - 5 * scale), tip: CGPoint(x: cx - 14 * scale, y: cy - 11.5 * scale), inner: CGPoint(x: cx - 4 * scale, y: cy - 6.5 * scale), color: Color.white.opacity(0.92))
                drawEar(ctx: &ctx, base: CGPoint(x: cx + 10 * scale, y: cy - 5 * scale), tip: CGPoint(x: cx + 14 * scale, y: cy - 11.5 * scale), inner: CGPoint(x: cx + 4 * scale, y: cy - 6.5 * scale), color: Color.white.opacity(0.92))
            case .kitsune:
                let foxOrange = Color(red: 1.0, green: 0.60, blue: 0.28)
                drawEar(ctx: &ctx, base: CGPoint(x: cx - 9 * scale, y: cy - 4 * scale), tip: CGPoint(x: cx - 15 * scale, y: cy - 12.5 * scale), inner: CGPoint(x: cx - 3 * scale, y: cy - 6 * scale), color: foxOrange)
                drawEar(ctx: &ctx, base: CGPoint(x: cx + 9 * scale, y: cy - 4 * scale), tip: CGPoint(x: cx + 15 * scale, y: cy - 12.5 * scale), inner: CGPoint(x: cx + 3 * scale, y: cy - 6 * scale), color: foxOrange)
            case .mochi:
                let bodyRect = CGRect(x: cx - 18 * scale, y: cy - 8.5 * scale, width: 36 * scale, height: 17 * scale)
                ctx.fill(Path(roundedRect: bodyRect, cornerRadius: 8.5 * scale), with: .color(Color.white.opacity(0.18)))
                ctx.stroke(Path(roundedRect: bodyRect, cornerRadius: 8.5 * scale), with: .color(Color.white.opacity(0.45)), lineWidth: 0.9)
            case .pixel, .bolitas, .off:
                break
            }

            // Eyes
            for side in [-1.0, 1.0] {
                let ex = cx + CGFloat(side) * eyeDX
                let ey = cy

                if isPetted {
                    // Happy curved arc eyes ^ ^
                    var arc = Path()
                    arc.addArc(center: CGPoint(x: ex, y: ey + 2.5 * scale), radius: 4.0 * scale, startAngle: .degrees(205), endAngle: .degrees(335), clockwise: false)
                    ctx.stroke(arc, with: .color(.white), style: StrokeStyle(lineWidth: 1.7 * scale, lineCap: .round))
                } else if blinkPhase < 0.2 {
                    var line = Path()
                    line.move(to: CGPoint(x: ex - 3.5 * scale, y: ey))
                    line.addLine(to: CGPoint(x: ex + 3.5 * scale, y: ey))
                    ctx.stroke(line, with: .color(.white), style: StrokeStyle(lineWidth: 1.6 * scale, lineCap: .round))
                } else if kind == .pixel {
                    let sz = 5.4 * scale
                    let rect = CGRect(x: ex - sz / 2, y: ey - sz / 2, width: sz, height: sz * CGFloat(blinkPhase))
                    ctx.fill(Path(rect), with: .color(kind.accentTint))
                    let pupil = CGRect(x: ex - 1.3 * scale + lookX * 0.5, y: ey - 1.3 * scale + lookY * 0.5, width: 2.6 * scale, height: 2.6 * scale)
                    ctx.fill(Path(pupil), with: .color(.black))
                } else {
                    let r = (kind == .bolitas ? 4.4 : 3.9) * scale
                    let h = max(1.6, 2.0 * r * CGFloat(blinkPhase))
                    let eyeRect = CGRect(x: ex - r, y: ey - h / 2, width: 2 * r, height: h)
                    ctx.fill(Path(roundedRect: eyeRect, cornerRadius: min(r, h / 2)), with: .color(.white.opacity(0.96)))
                    let pr = 1.9 * scale
                    let pupilRect = CGRect(x: ex - pr + lookX, y: ey - pr + lookY, width: 2 * pr, height: 2 * pr)
                    ctx.fill(Path(ellipseIn: pupilRect), with: .color(.black))
                    let glint = CGRect(x: ex - pr * 0.35 + lookX * 0.7, y: ey - pr * 0.85 + lookY * 0.7, width: 1.3 * scale, height: 1.3 * scale)
                    ctx.fill(Path(ellipseIn: glint), with: .color(.white.opacity(0.9)))
                }

                // Rosy cheeks
                let cw = 4.4 * scale
                let ch = 2.4 * scale
                let cheekRect = CGRect(x: cx + CGFloat(side) * cheekDX - cw / 2, y: ey + 3.8 * scale - ch / 2, width: cw, height: ch)
                ctx.fill(Path(roundedRect: cheekRect, cornerRadius: ch / 2), with: .color(cheekColor))
            }

            // Tiny mouth for Neko / Kitsune / Mochi
            if kind == .neko || kind == .kitsune || kind == .mochi {
                var mouth = Path()
                mouth.move(to: CGPoint(x: cx - 2.6 * scale, y: cy + 3.8 * scale))
                mouth.addQuadCurve(to: CGPoint(x: cx, y: cy + 3.5 * scale), control: CGPoint(x: cx - 1.3 * scale, y: cy + 5.6 * scale))
                mouth.addQuadCurve(to: CGPoint(x: cx + 2.6 * scale, y: cy + 3.8 * scale), control: CGPoint(x: cx + 1.3 * scale, y: cy + 5.6 * scale))
                ctx.stroke(mouth, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 1.1 * scale, lineCap: .round))
            }
        }
        .frame(width: 44 * scale, height: 22 * scale)
        .onAppear { startBlinkLoop() }
        .onDisappear {
            blinkTimer?.invalidate()
            blinkTimer = nil
        }
    }

    private func drawEar(ctx: inout GraphicsContext, base: CGPoint, tip: CGPoint, inner: CGPoint, color: Color) {
        var p = Path()
        p.move(to: base)
        p.addLine(to: tip)
        p.addLine(to: inner)
        p.closeSubpath()
        ctx.fill(p, with: .color(color))
    }

    private func startBlinkLoop() {
        blinkTimer?.invalidate()
        blinkTimer = nil
        guard kind != .off else { return }
        blinkTimer = Timer.scheduledTimer(withTimeInterval: 4.2, repeats: true) { _ in
            Task { @MainActor in
                withAnimation(.easeInOut(duration: 0.09)) { blinkPhase = 0.08 }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    withAnimation(.easeInOut(duration: 0.11)) { blinkPhase = 1.0 }
                }
            }
        }
    }
}

// MARK: - Interactive Hydration / Water Tracker (NotchNeik-style Daily Cup Goal)

@MainActor
public final class NotchWaterTracker: ObservableObject {
    public static let shared = NotchWaterTracker()

    private let dateKey = "skymymac_water_date"
    private let consumedKey = "skymymac_water_consumed_ml"
    private let goalKey = "skymymac_water_goal_ml"
    private let cupSizeMl = 250

    @Published public var consumedMl: Int = 0
    @Published public var goalMl: Int = 2000
    @Published public var lastDrinkDate: Date? = nil

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    public init() {
        let savedGoal = UserDefaults.standard.integer(forKey: goalKey)
        self.goalMl = savedGoal >= 1000 ? min(5000, savedGoal) : 2000
        resetIfNewDay(now: Date())
    }

    public var progress: Double {
        guard goalMl > 0 else { return 0 }
        return max(0.0, min(1.0, Double(consumedMl) / Double(goalMl)))
    }

    public var cupsConsumed: Int { consumedMl / cupSizeMl }
    public var cupsGoal: Int { max(1, goalMl / cupSizeMl) }

    public func resetIfNewDay(now: Date = Date()) {
        let today = Self.dayFormatter.string(from: now)
        let savedDay = UserDefaults.standard.string(forKey: dateKey)
        if savedDay == today {
            consumedMl = max(0, UserDefaults.standard.integer(forKey: consumedKey))
        } else {
            consumedMl = 0
            UserDefaults.standard.set(today, forKey: dateKey)
            UserDefaults.standard.set(0, forKey: consumedKey)
        }
    }

    public func addCup(amountMl: Int = 250) {
        resetIfNewDay()
        consumedMl = min(6000, consumedMl + max(50, amountMl))
        lastDrinkDate = Date()
        persist()
    }

    public func removeCup(amountMl: Int = 250) {
        resetIfNewDay()
        consumedMl = max(0, consumedMl - max(50, amountMl))
        persist()
    }

    public func setGoal(ml: Int) {
        goalMl = max(1000, min(5000, ml))
        UserDefaults.standard.set(goalMl, forKey: goalKey)
    }

    private func persist() {
        let today = Self.dayFormatter.string(from: Date())
        UserDefaults.standard.set(today, forKey: dateKey)
        UserDefaults.standard.set(consumedMl, forKey: consumedKey)
    }
}

// MARK: - Live Weather Service (Zero-API-Key Open-Meteo + Auto IP / Custom City)

public struct NotchWeatherSnapshot: Equatable, Sendable {
    public let city: String
    public let tempC: Double
    public let feelsLikeC: Double
    public let minC: Double
    public let maxC: Double
    public let humidity: Int
    public let windKmh: Double
    public let weatherCode: Int
    public let isDay: Bool
    public let updatedAt: Date

    public var conditionText: String {
        Self.describeWMO(code: weatherCode)
    }

    public var sfSymbol: String {
        Self.symbolForWMO(code: weatherCode, isDay: isDay)
    }

    public static func describeWMO(code: Int) -> String {
        switch code {
        case 0: return "Trời quang"
        case 1, 2: return "Ít mây"
        case 3: return "Nhiều mây"
        case 45, 48: return "Sương mù"
        case 51, 53, 55: return "Mưa phùn"
        case 61, 63, 65: return "Mưa rào"
        case 71, 73, 75, 77: return "Tuyết rơi"
        case 80, 81, 82: return "Mưa lớn"
        case 95, 96, 99: return "Dông sét"
        default: return "Ổn định"
        }
    }

    public static func symbolForWMO(code: Int, isDay: Bool) -> String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55: return "cloud.drizzle.fill"
        case 61, 63, 65, 80, 81, 82: return "cloud.rain.fill"
        case 71, 73, 75, 77: return "cloud.snow.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.sun.fill"
        }
    }
}

@MainActor
public final class NotchWeatherManager: ObservableObject {
    public static let shared = NotchWeatherManager()

    @Published public var snapshot: NotchWeatherSnapshot? = nil
    @Published public var isLoading: Bool = false
    @Published public var customCity: String {
        didSet {
            UserDefaults.standard.set(customCity, forKey: "skymymac_weather_city")
        }
    }

    private var lastFetchDate: Date? = nil

    private init() {
        self.customCity = UserDefaults.standard.string(forKey: "skymymac_weather_city") ?? ""
    }

    public func refreshIfStale(force: Bool = false) {
        if isLoading { return }
        if !force, let last = lastFetchDate, Date().timeIntervalSince(last) < 25 * 60, snapshot != nil {
            return
        }
        isLoading = true
        let cityPref = customCity.trimmingCharacters(in: .whitespacesAndNewlines)

        Task {
            let result = await Self.fetchWeather(preferredCity: cityPref)
            await MainActor.run {
                self.isLoading = false
                if let result {
                    self.snapshot = result
                    self.lastFetchDate = Date()
                }
            }
        }
    }

    private nonisolated static func fetchWeather(preferredCity: String) async -> NotchWeatherSnapshot? {
        let session = URLSession.shared
        var lat = 21.0285
        var lon = 105.8542
        var resolvedCity = "Hà Nội"

        if !preferredCity.isEmpty {
            if let q = preferredCity.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let geoURL = URL(string: "https://geocoding-api.open-meteo.com/v1/search?name=\(q)&count=1&language=vi&format=json"),
               let (data, _) = try? await session.data(from: geoURL),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let results = json["results"] as? [[String: Any]],
               let first = results.first,
               let rLat = first["latitude"] as? Double,
               let rLon = first["longitude"] as? Double {
                lat = rLat
                lon = rLon
                resolvedCity = (first["name"] as? String) ?? preferredCity
            }
        } else {
            // Auto IP geolocation via ipwho.is (HTTPS, zero API key)
            if let ipURL = URL(string: "https://ipwho.is/"),
               let (data, _) = try? await session.data(from: ipURL),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let rLat = json["latitude"] as? Double,
               let rLon = json["longitude"] as? Double {
                lat = rLat
                lon = rLon
                if let c = json["city"] as? String, !c.isEmpty {
                    resolvedCity = c
                }
            }
        }

        let urlStr = "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,relative_humidity_2m,apparent_temperature,is_day,weather_code,wind_speed_10m&daily=temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=1"
        guard let url = URL(string: urlStr),
              let (data, _) = try? await session.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cur = json["current"] as? [String: Any] else {
            return nil
        }

        let temp = (cur["temperature_2m"] as? Double) ?? 26.0
        let feels = (cur["apparent_temperature"] as? Double) ?? temp
        let hum = (cur["relative_humidity_2m"] as? Int) ?? Int((cur["relative_humidity_2m"] as? Double) ?? 65)
        let wind = (cur["wind_speed_10m"] as? Double) ?? 5.0
        let wmo = (cur["weather_code"] as? Int) ?? 1
        let isDay = ((cur["is_day"] as? Int) ?? 1) == 1

        var minT = temp - 3
        var maxT = temp + 3
        if let daily = json["daily"] as? [String: Any] {
            if let mins = daily["temperature_2m_min"] as? [Double], let firstMin = mins.first { minT = firstMin }
            if let maxs = daily["temperature_2m_max"] as? [Double], let firstMax = maxs.first { maxT = firstMax }
        }

        return NotchWeatherSnapshot(
            city: resolvedCity,
            tempC: temp,
            feelsLikeC: feels,
            minC: minT,
            maxC: maxT,
            humidity: hum,
            windKmh: wind,
            weatherCode: wmo,
            isDay: isDay,
            updatedAt: Date()
        )
    }
}

// MARK: - NotchNeik 2-Column Dashboard Panel View (Weather, Lunar Calendar, Water Tracker, 5 Mascots)

struct NotchDashboardPanelView: View {
    let theme: IslandVisualTheme
    @ObservedObject var manager: DynamicIslandManager
    var pointerUnit: CGPoint = CGPoint(x: 0.5, y: 0.5)
    @ObservedObject var weather: NotchWeatherManager = .shared
    @ObservedObject var water: NotchWaterTracker = .shared
    @State private var isEditingCity = false
    @State private var cityDraft = ""
    @State private var pettedNow = false

    var body: some View {
        let lunar = VietnameseLunarCalendar.fromDate(Date())
        let solarFormatter: DateFormatter = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "vi_VN")
            f.dateFormat = "EEE, dd/MM"
            return f
        }()

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 10))
                    .foregroundColor(theme.accentColor)
                Text(tr("Tổng quan Notch • Lịch Âm & Tiện ích", "Notch Dashboard • Lunar & Widgets"))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
                Button(action: { weather.refreshIfStale(force: true) }) {
                    Image(systemName: weather.isLoading ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(.white.opacity(0.72))
                }
                .buttonStyle(.plain)
                .help(tr("Làm mới thời tiết", "Refresh Weather"))
                Button("×") {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) {
                        manager.showDashboard = false
                    }
                }
                .buttonStyle(.plain)
                .foregroundColor(.white.opacity(0.75))
            }

            // 2-Column Liquid Glass Widget Grid
            HStack(spacing: 6) {
                // Tile 1: Live Weather
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Image(systemName: weather.snapshot?.sfSymbol ?? "cloud.sun.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(LinearGradient(colors: [.yellow, theme.accentColor], startPoint: .top, endPoint: .bottom))
                        if let snap = weather.snapshot {
                            Text("\(Int(snap.tempC.rounded()))°C")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                        } else {
                            Text(weather.isLoading ? "..." : "--°C")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(.white.opacity(0.7))
                        }
                        Spacer()
                        Button(action: {
                            cityDraft = weather.customCity
                            isEditingCity.toggle()
                        }) {
                            Image(systemName: "location.fill")
                                .font(.system(size: 8.5))
                                .foregroundColor(theme.accentColor)
                        }
                        .buttonStyle(.plain)
                        .help(tr("Đổi thành phố", "Set city"))
                    }

                    if isEditingCity {
                        HStack(spacing: 3) {
                            TextField(tr("Tên thành phố...", "City name..."), text: $cityDraft)
                                .textFieldStyle(.plain)
                                .font(.system(size: 9.5))
                                .foregroundColor(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.14)))
                                .onSubmit {
                                    weather.customCity = cityDraft
                                    isEditingCity = false
                                    weather.refreshIfStale(force: true)
                                }
                            Button("OK") {
                                weather.customCity = cityDraft
                                isEditingCity = false
                                weather.refreshIfStale(force: true)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(theme.accentColor)
                        }
                    } else if let snap = weather.snapshot {
                        Text("\(snap.city) • \(snap.conditionText)")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(.white.opacity(0.88))
                            .lineLimit(1)
                        Text("💧\(snap.humidity)%  ↓\(Int(snap.minC.rounded()))° ↑\(Int(snap.maxC.rounded()))°")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundColor(.white.opacity(0.65))
                    } else {
                        Text(tr("Đang lấy thời tiết...", "Loading weather..."))
                            .font(.system(size: 9.5))
                            .foregroundColor(.white.opacity(0.65))
                    }
                }
                .padding(7)
                .frame(maxWidth: .infinity, minHeight: 62, alignment: .topLeading)
                .background(widgetCardBg(tint: theme.accentColor))

                // Tile 2: Vietnamese Lunar Calendar (Lịch Âm)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Image(systemName: "moon.stars.fill")
                            .font(.system(size: 11))
                            .foregroundColor(.orange)
                        Text(lunar.shortLabel)
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                        Spacer()
                        if let badge = lunar.specialDayLabel {
                            Text(badge)
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundColor(.orange)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.orange.opacity(0.22)))
                                .lineLimit(1)
                        }
                    }
                    Text("\(solarFormatter.string(from: Date())) • Năm \(lunar.canChiYear)")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.84))
                        .lineLimit(1)
                    Text("Ngày \(lunar.canChiDay)")
                        .font(.system(size: 9))
                        .foregroundColor(.white.opacity(0.62))
                        .lineLimit(1)
                }
                .padding(7)
                .frame(maxWidth: .infinity, minHeight: 62, alignment: .topLeading)
                .background(widgetCardBg(tint: .orange))
            }

            HStack(spacing: 6) {
                // Tile 3: Hydration / Water Tracker
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Image(systemName: "drop.fill")
                            .font(.system(size: 10.5))
                            .foregroundColor(.cyan)
                        Text("\(water.consumedMl)/\(water.goalMl) ml")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundColor(.white)
                        Spacer()
                        Button(action: { water.removeCup() }) {
                            Text("−")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white.opacity(0.82))
                                .frame(width: 17, height: 17)
                                .background(Circle().fill(Color.white.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                        Button(action: {
                            water.addCup()
                            manager.showBanner(IslandBannerEvent(
                                icon: "drop.fill",
                                title: tr("Đã uống +250ml • \(water.consumedMl)/\(water.goalMl)ml", "Drank +250ml • \(water.consumedMl)/\(water.goalMl)ml"),
                                tintName: "cyan"
                            ))
                        }) {
                            Text("+")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 17, height: 17)
                                .background(Circle().fill(LinearGradient(colors: [.cyan, .blue], startPoint: .top, endPoint: .bottom)))
                        }
                        .buttonStyle(.plain)
                    }

                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.16))
                            Capsule()
                                .fill(LinearGradient(colors: [.cyan, .blue], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(4, g.size.width * water.progress))
                                .animation(.spring(response: 0.35, dampingFraction: 0.72), value: water.progress)
                        }
                    }
                    .frame(height: 5.5)

                    Text("\(water.cupsConsumed)/\(water.cupsGoal) " + tr("cốc nước hôm nay", "cups today"))
                        .font(.system(size: 9))
                        .foregroundColor(.white.opacity(0.68))
                }
                .padding(7)
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
                .background(widgetCardBg(tint: .cyan))

                // Tile 4: Interactive Notch Mascot Picker & Petting Zone
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text(tr("Linh vật:", "Mascot:"))
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(.white.opacity(0.85))
                        Text(manager.mascotKind.displayName)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(manager.mascotKind.accentTint)
                        Spacer()
                        if manager.mascotKind != .off {
                            NotchMascotView(
                                kind: manager.mascotKind,
                                pointerUnit: pointerUnit,
                                beatEnergy: manager.beatEnergy,
                                isPetted: pettedNow,
                                isPlaying: manager.nowPlaying.isPlaying,
                                scale: 0.78
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) { pettedNow = true }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
                                    withAnimation(.easeOut(duration: 0.25)) { pettedNow = false }
                                }
                            }
                            .help(tr("Bấm để vuốt ve linh vật!", "Click to pet mascot!"))
                        }
                    }
                    HStack(spacing: 3) {
                        ForEach(NotchMascotKind.allCases) { kind in
                            let sel = manager.mascotKind == kind
                            Button(action: {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.72)) {
                                    manager.mascotKind = kind
                                }
                            }) {
                                Text(kind == .off ? "Off" : String(kind.displayName.prefix(3)))
                                    .font(.system(size: 8.5, weight: sel ? .bold : .medium))
                                    .foregroundColor(sel ? .white : .white.opacity(0.72))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 3)
                                    .background(
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .fill(sel ? kind.accentTint.opacity(0.42) : Color.white.opacity(0.10))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(7)
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
                .background(widgetCardBg(tint: manager.mascotKind.accentTint))
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.07))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.white.opacity(0.16), lineWidth: 0.7)
                )
        )
        .onAppear {
            water.resetIfNewDay()
            weather.refreshIfStale()
        }
    }

    private func widgetCardBg(tint: Color) -> some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(Color.black.opacity(0.24))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.22), tint.opacity(0.32), Color.white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
            )
    }
}
