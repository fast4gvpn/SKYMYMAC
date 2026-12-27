import Foundation
import SwiftUI
import AppKit
import EventKit

// MARK: - Dynamic Island Border & Glow Effect Modes

public enum IslandBorderEffect: String, CaseIterable, Identifiable, Sendable {
    case liquidPrism
    case neonOrbit
    case bassPulse
    case auroraFlow
    case liquidMinimal

    public var id: String { rawValue }

    @MainActor
    public var displayName: String {
        switch self {
        case .liquidPrism: return tr("Kính Lỏng 2.0", "Liquid Glass 2.0")
        case .neonOrbit: return tr("Viền Neon Xoay", "Neon Orbit")
        case .bassPulse: return tr("Nhịp Bass", "Bass Pulse")
        case .auroraFlow: return tr("Cực Quang", "Aurora Flow")
        case .liquidMinimal: return tr("Kính Lỏng", "Liquid Minimal")
        }
    }

    public var icon: String {
        switch self {
        case .liquidPrism: return "camera.filters"
        case .neonOrbit: return "rays"
        case .bassPulse: return "waveform.path.ecg"
        case .auroraFlow: return "aqi.medium"
        case .liquidMinimal: return "drop.fill"
        }
    }
}

// MARK: - 12 Dynamic Island Visual Themes & Skins

public enum IslandVisualTheme: String, CaseIterable, Identifiable, Sendable {
    case liquidGlass
    case neonPulse
    case auroraWave
    case cyberBass
    case sunsetGlow
    case oceanDeep
    case sakuraNight
    case starlight
    case matrixGlow
    case fireBeat
    case afterDark
    case monochrome

    public var id: String { rawValue }

    @MainActor
    public var displayName: String {
        switch self {
        case .liquidGlass: return "Liquid Glass"
        case .neonPulse: return "Neon Pulse"
        case .auroraWave: return "Aurora Wave"
        case .cyberBass: return "Cyber Bass"
        case .sunsetGlow: return "Sunset Glow"
        case .oceanDeep: return "Ocean Deep"
        case .sakuraNight: return "Sakura Night"
        case .starlight: return "Starlight"
        case .matrixGlow: return "Matrix Glow"
        case .fireBeat: return "Fire Beat"
        case .afterDark: return "After Dark Skin"
        case .monochrome: return "Monochrome Pro"
        }
    }

    public var accentColor: Color {
        switch self {
        case .liquidGlass: return Color(red: 0.25, green: 0.85, blue: 1.0)
        case .neonPulse: return Color(red: 1.0, green: 0.16, blue: 0.78)
        case .auroraWave: return Color(red: 0.18, green: 0.96, blue: 0.68)
        case .cyberBass: return Color(red: 0.62, green: 0.34, blue: 1.0)
        case .sunsetGlow: return Color(red: 1.0, green: 0.52, blue: 0.20)
        case .oceanDeep: return Color(red: 0.12, green: 0.78, blue: 1.0)
        case .sakuraNight: return Color(red: 1.0, green: 0.54, blue: 0.78)
        case .starlight: return Color(red: 0.74, green: 0.82, blue: 1.0)
        case .matrixGlow: return Color(red: 0.16, green: 0.98, blue: 0.44)
        case .fireBeat: return Color(red: 1.0, green: 0.30, blue: 0.16)
        case .afterDark: return Color(red: 0.56, green: 0.66, blue: 1.0)
        case .monochrome: return Color.white
        }
    }

    public var secondaryGlow: Color {
        switch self {
        case .liquidGlass: return Color(red: 0.28, green: 0.52, blue: 1.0)
        case .neonPulse: return Color(red: 0.08, green: 0.92, blue: 1.0)
        case .auroraWave: return Color(red: 0.52, green: 0.36, blue: 1.0)
        case .cyberBass: return Color(red: 0.06, green: 0.94, blue: 0.98)
        case .sunsetGlow: return Color(red: 1.0, green: 0.24, blue: 0.58)
        case .oceanDeep: return Color(red: 0.32, green: 0.38, blue: 1.0)
        case .sakuraNight: return Color(red: 0.76, green: 0.36, blue: 1.0)
        case .starlight: return Color(red: 0.44, green: 0.46, blue: 1.0)
        case .matrixGlow: return Color(red: 0.06, green: 0.82, blue: 0.74)
        case .fireBeat: return Color(red: 1.0, green: 0.80, blue: 0.12)
        case .afterDark: return Color(red: 0.78, green: 0.42, blue: 1.0)
        case .monochrome: return Color(white: 0.62)
        }
    }

    /// Multi-stop spectrum for spinning neon borders and visual swatches.
    public var borderSpectrum: [Color] {
        switch self {
        case .liquidGlass:
            return [Color.cyan, Color.white.opacity(0.85), Color.blue, Color.indigo.opacity(0.85), Color.cyan]
        case .neonPulse:
            return [Color(red: 1.0, green: 0.14, blue: 0.76), Color(red: 0.08, green: 0.94, blue: 1.0), Color(red: 0.64, green: 0.24, blue: 1.0), Color(red: 1.0, green: 0.14, blue: 0.76)]
        case .auroraWave:
            return [Color(red: 0.14, green: 0.98, blue: 0.68), Color(red: 0.12, green: 0.82, blue: 1.0), Color(red: 0.66, green: 0.34, blue: 1.0), Color(red: 0.14, green: 0.98, blue: 0.68)]
        case .cyberBass:
            return [Color(red: 0.62, green: 0.24, blue: 1.0), Color(red: 1.0, green: 0.20, blue: 0.64), Color(red: 0.04, green: 0.96, blue: 0.98), Color(red: 0.62, green: 0.24, blue: 1.0)]
        case .sunsetGlow:
            return [Color(red: 1.0, green: 0.46, blue: 0.14), Color(red: 1.0, green: 0.82, blue: 0.22), Color(red: 1.0, green: 0.24, blue: 0.56), Color(red: 1.0, green: 0.46, blue: 0.14)]
        case .oceanDeep:
            return [Color(red: 0.08, green: 0.82, blue: 1.0), Color(red: 0.16, green: 0.96, blue: 0.82), Color(red: 0.24, green: 0.42, blue: 1.0), Color(red: 0.08, green: 0.82, blue: 1.0)]
        case .sakuraNight:
            return [Color(red: 1.0, green: 0.52, blue: 0.78), Color(red: 1.0, green: 0.84, blue: 0.92), Color(red: 0.72, green: 0.34, blue: 1.0), Color(red: 1.0, green: 0.52, blue: 0.78)]
        case .starlight:
            return [Color(red: 0.76, green: 0.84, blue: 1.0), Color.white, Color(red: 0.48, green: 0.52, blue: 1.0), Color(red: 0.76, green: 0.84, blue: 1.0)]
        case .matrixGlow:
            return [Color(red: 0.14, green: 0.98, blue: 0.44), Color(red: 0.56, green: 1.0, blue: 0.72), Color(red: 0.04, green: 0.76, blue: 0.58), Color(red: 0.14, green: 0.98, blue: 0.44)]
        case .fireBeat:
            return [Color(red: 1.0, green: 0.24, blue: 0.14), Color(red: 1.0, green: 0.78, blue: 0.14), Color(red: 1.0, green: 0.42, blue: 0.10), Color(red: 1.0, green: 0.24, blue: 0.14)]
        case .afterDark:
            return [Color(red: 0.48, green: 0.58, blue: 1.0), Color(red: 0.82, green: 0.46, blue: 1.0), Color(red: 0.22, green: 0.78, blue: 1.0), Color(red: 0.48, green: 0.58, blue: 1.0)]
        case .monochrome:
            return [Color.white.opacity(0.90), Color.white.opacity(0.25), Color.white.opacity(0.75), Color.white.opacity(0.90)]
        }
    }

    public var backgroundTint: [Color] {
        switch self {
        case .liquidGlass:
            return [Color(red: 0.05, green: 0.08, blue: 0.14).opacity(0.68), Color(red: 0.04, green: 0.14, blue: 0.26).opacity(0.56)]
        case .neonPulse:
            return [Color(red: 0.14, green: 0.03, blue: 0.20).opacity(0.82), Color(red: 0.02, green: 0.14, blue: 0.22).opacity(0.76)]
        case .auroraWave:
            return [Color(red: 0.02, green: 0.16, blue: 0.14).opacity(0.80), Color(red: 0.11, green: 0.05, blue: 0.24).opacity(0.78)]
        case .cyberBass:
            return [Color(red: 0.12, green: 0.04, blue: 0.26).opacity(0.84), Color(red: 0.03, green: 0.10, blue: 0.26).opacity(0.80)]
        case .sunsetGlow:
            return [Color(red: 0.24, green: 0.08, blue: 0.06).opacity(0.82), Color(red: 0.20, green: 0.04, blue: 0.18).opacity(0.78)]
        case .oceanDeep:
            return [Color(red: 0.02, green: 0.10, blue: 0.22).opacity(0.84), Color(red: 0.02, green: 0.20, blue: 0.26).opacity(0.78)]
        case .sakuraNight:
            return [Color(red: 0.22, green: 0.06, blue: 0.17).opacity(0.82), Color(red: 0.10, green: 0.05, blue: 0.20).opacity(0.80)]
        case .starlight:
            return [Color(red: 0.05, green: 0.06, blue: 0.18).opacity(0.86), Color(red: 0.02, green: 0.03, blue: 0.09).opacity(0.88)]
        case .matrixGlow:
            return [Color(red: 0.01, green: 0.13, blue: 0.06).opacity(0.84), Color(red: 0.01, green: 0.06, blue: 0.04).opacity(0.86)]
        case .fireBeat:
            return [Color(red: 0.24, green: 0.05, blue: 0.03).opacity(0.84), Color(red: 0.16, green: 0.03, blue: 0.05).opacity(0.84)]
        case .afterDark:
            return [Color(red: 0.06, green: 0.07, blue: 0.20).opacity(0.90), Color(red: 0.15, green: 0.08, blue: 0.26).opacity(0.86)]
        case .monochrome:
            return [Color(white: 0.05).opacity(0.86), Color(white: 0.13).opacity(0.82)]
        }
    }

    public var hasLandscapeSkin: Bool {
        self == .afterDark || self == .starlight || self == .sunsetGlow
    }
}

/// Animated 30fps neon rim + ambient glass orbs + specular caustic sheen for SkyIsland.
/// Automatically drops to zero-overhead static glass when Reduce Effects Mode is enabled.
struct IslandAnimatedVisualShell: View {
    let theme: IslandVisualTheme
    let effect: IslandBorderEffect
    let radius: CGFloat
    let glassOpacity: Double
    let isPlaying: Bool
    let isExpanded: Bool
    var isVisible: Bool = true
    let beatEnergy: Double
    var pointerUnit: CGPoint = CGPoint(x: 0.28, y: 0.18)
    @ObservedObject private var appTheme: AppThemeManager = .shared

    var body: some View {
        if appTheme.reduceEffectsMode {
            staticClassicGlassShell
        } else if effect == .liquidPrism || effect == .liquidMinimal {
            // Native macOS 26 NSGlassEffectView / crystal GPU path: ZERO 30fps TimelineView CPU burn!
            // WindowServer composites true SDF refraction & dispersion at 120Hz ProMotion natively.
            liquidCrystalShell
        } else {
            let shouldAnimate = isVisible && (isPlaying || isExpanded) && (effect == .neonOrbit || effect == .auroraFlow || isPlaying)
            TimelineView(.animation(minimumInterval: shouldAnimate ? (1.0 / 30.0) : 1.0, paused: !shouldAnimate)) { timeline in
                shellContent(at: timeline.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    /// True crystal-clear Liquid Glass 2.0 shell (uses native Apple `NSGlassEffectView` on macOS 26+).
    private var liquidCrystalShell: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let isPrism = effect == .liquidPrism
        let energy = isPlaying ? max(0.32, beatEnergy) : 0.20
        // Keep tint crystal-clear so real background refraction & optical lensing shine through!
        let tintAlpha = isPrism ? max(0.07, min(0.24, glassOpacity * 0.42)) : max(0.14, min(0.38, glassOpacity * 0.62))

        return NativeLiquidGlassView(
            cornerRadius: radius,
            style: isPrism ? .clear : .regular,
            tintColor: NSColor(theme.accentColor).withAlphaComponent(isPrism ? 0.06 : 0.10)
        )
        .overlay(
            shape
                .fill(LinearGradient(colors: theme.backgroundTint, startPoint: .topLeading, endPoint: .bottomTrailing))
                .opacity(tintAlpha)
                .allowsHitTesting(false)
        )
        .overlay(
            LiquidGlassOpticalOverlay(
                cornerRadius: radius,
                accentColor: theme.accentColor,
                secondaryColor: theme.secondaryGlow,
                pointerUnit: pointerUnit,
                isExpanded: isExpanded,
                energy: energy,
                intensity: isPrism ? 1.0 : 0.58
            )
            .drawingGroup(opaque: false)
        )
        .clipShape(shape)
    }

    private var staticClassicGlassShell: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return NativeLiquidGlassView(cornerRadius: radius, style: .regular)
            .overlay(baseTintLayer(shape: shape))
            .overlay(specularSheenLayer(shape: shape))
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.24), theme.accentColor.opacity(0.28)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
            )
    }

    @ViewBuilder
    private func shellContent(at t: TimeInterval) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let spinDeg = (t * (isPlaying ? 92.0 : 42.0)).truncatingRemainder(dividingBy: 360.0)
        let breath = 0.5 + 0.5 * sin(t * (isPlaying ? 3.6 : 1.6))
        let energy = isPlaying ? max(0.32, beatEnergy) : (0.18 + breath * 0.14)

        ZStack {
            outerNeonHalo(shape: shape, spinDeg: spinDeg, energy: energy)

            NativeLiquidGlassView(cornerRadius: radius, style: .regular)
                .overlay(baseTintLayer(shape: shape))
                .overlay(ambientOrbsLayer(shape: shape, phase: t, energy: energy))
                .overlay(landscapeLayer(shape: shape, phase: t))
                .overlay(sideFlaresLayer(shape: shape, energy: energy))
                .overlay(specularSheenLayer(shape: shape))
                .clipShape(shape)
                .overlay(neonBorderOverlay(shape: shape, spinDeg: spinDeg, breath: breath, energy: energy))
        }
    }

    private func outerNeonHalo(shape: RoundedRectangle, spinDeg: Double, energy: Double) -> some View {
        let haloAngle = effect == .neonOrbit ? spinDeg : spinDeg * 0.35
        let haloBlur = isExpanded ? (7.5 + energy * 5.0) : (4.5 + energy * 3.0)
        let haloOpacity = isPlaying ? (0.55 + energy * 0.35) : (isExpanded ? 0.45 : 0.26)
        return shape
            .stroke(
                AngularGradient(gradient: Gradient(colors: theme.borderSpectrum), center: .center, angle: .degrees(haloAngle)),
                lineWidth: isExpanded ? 3.2 : 2.2
            )
            .blur(radius: haloBlur)
            .opacity(haloOpacity)
            .allowsHitTesting(false)
    }

    private func baseTintLayer(shape: RoundedRectangle) -> some View {
        shape
            .fill(LinearGradient(colors: theme.backgroundTint, startPoint: .topLeading, endPoint: .bottomTrailing))
            .opacity(max(0.24, glassOpacity + 0.24))
            .allowsHitTesting(false)
    }

    private func ambientOrbsLayer(shape: RoundedRectangle, phase t: TimeInterval, energy: Double) -> some View {
        let orb1Alpha = (effect == .auroraFlow ? 0.36 : 0.22) + energy * 0.18
        let orb2Alpha = (effect == .auroraFlow ? 0.34 : 0.20) + energy * 0.16
        return GeometryReader { g in
            let w = g.size.width
            let h = g.size.height
            let driftX = CGFloat(sin(t * 0.85)) * w * 0.14
            let driftY = CGFloat(cos(t * 0.65)) * h * 0.12
            let d1 = max(w * 0.72, 100)
            let d2 = max(w * 0.68, 96)
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [theme.accentColor.opacity(orb1Alpha), .clear], center: .center, startRadius: 2, endRadius: max(w * 0.42, 60)))
                    .frame(width: d1, height: d1)
                    .position(x: w * 0.22 + driftX, y: h * 0.32 + driftY)
                Circle()
                    .fill(RadialGradient(colors: [theme.secondaryGlow.opacity(orb2Alpha), .clear], center: .center, startRadius: 2, endRadius: max(w * 0.40, 56)))
                    .frame(width: d2, height: d2)
                    .position(x: w * 0.78 - driftX, y: h * 0.72 - driftY)
            }
        }
        .clipShape(shape)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func landscapeLayer(shape: RoundedRectangle, phase t: TimeInterval) -> some View {
        if theme.hasLandscapeSkin {
            IslandLandscapeBackdrop(theme: theme, beatEnergy: beatEnergy, phase: t)
                .clipShape(shape)
        }
    }

    @ViewBuilder
    private func sideFlaresLayer(shape: RoundedRectangle, energy: Double) -> some View {
        if isPlaying || effect == .bassPulse {
            let flareW: CGFloat = isExpanded ? 76 : 42
            HStack(spacing: 0) {
                LinearGradient(colors: [theme.accentColor.opacity(energy * 0.46), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: flareW)
                Spacer(minLength: 0)
                LinearGradient(colors: [.clear, theme.secondaryGlow.opacity(energy * 0.46)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: flareW)
            }
            .clipShape(shape)
            .allowsHitTesting(false)
        }
    }

    private func specularSheenLayer(shape: RoundedRectangle) -> some View {
        shape.fill(
            LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(0.24), location: 0.0),
                    .init(color: Color.white.opacity(0.06), location: 0.22),
                    .init(color: Color.clear, location: 0.58)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .allowsHitTesting(false)
    }

    private func neonBorderOverlay(shape: RoundedRectangle, spinDeg: Double, breath: Double, energy: Double) -> some View {
        ZStack {
            shape.strokeBorder(
                LinearGradient(colors: [Color.white.opacity(0.32), Color.white.opacity(0.06), Color.white.opacity(0.14)], startPoint: .top, endPoint: .bottom),
                lineWidth: 0.8
            )
            if effect == .neonOrbit {
                shape.strokeBorder(
                    AngularGradient(gradient: Gradient(colors: theme.borderSpectrum), center: .center, angle: .degrees(spinDeg)),
                    lineWidth: isExpanded ? 1.65 : 1.35
                )
                .opacity(isPlaying ? 0.92 : (isExpanded ? 0.78 : 0.56))
            } else if effect == .bassPulse {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [theme.accentColor.opacity(0.35 + energy * 0.60), Color.white.opacity(0.22), theme.secondaryGlow.opacity(0.35 + energy * 0.60)],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    lineWidth: 1.2 + energy * 0.85
                )
            } else if effect == .auroraFlow {
                shape.strokeBorder(
                    AngularGradient(gradient: Gradient(colors: theme.borderSpectrum), center: .center, angle: .degrees(sin(spinDeg * .pi / 180.0) * 90.0)),
                    lineWidth: 1.35
                )
                .opacity(0.50 + breath * 0.35)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Decorative animated landscape / After Dark / Starlight silhouette backdrop inside Dynamic Island.
struct IslandLandscapeBackdrop: View {
    let theme: IslandVisualTheme
    let beatEnergy: Double
    var phase: Double = 0

    var body: some View {
        GeometryReader { g in
            ZStack {
                // Subtle glowing moon / sun orb
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                theme.accentColor.opacity(0.62 + beatEnergy * 0.25),
                                theme.secondaryGlow.opacity(0.20),
                                .clear
                            ],
                            center: .center,
                            startRadius: 2,
                            endRadius: 32
                        )
                    )
                    .frame(width: 56, height: 56)
                    .position(x: g.size.width * 0.82, y: g.size.height * 0.28)

                // Twinkling animated stars
                ForEach(0..<14, id: \.self) { i in
                    let sx = CGFloat((i * 73 + 17) % 100) / 100.0 * g.size.width
                    let sy = CGFloat((i * 41 + 11) % 58) / 100.0 * g.size.height
                    let twinkle = 0.28 + 0.55 * (0.5 + 0.5 * sin(phase * 2.2 + Double(i) * 1.1))
                    Circle()
                        .fill(Color.white.opacity(twinkle))
                        .frame(width: i % 3 == 0 ? 2.4 : 1.4, height: i % 3 == 0 ? 2.4 : 1.4)
                        .position(x: sx, y: sy)
                }

                // Back mountain ridge silhouette
                Path { p in
                    let w = g.size.width
                    let h = g.size.height
                    p.move(to: CGPoint(x: 0, y: h))
                    p.addLine(to: CGPoint(x: 0, y: h * 0.74))
                    p.addLine(to: CGPoint(x: w * 0.22, y: h * 0.50))
                    p.addLine(to: CGPoint(x: w * 0.42, y: h * 0.68))
                    p.addLine(to: CGPoint(x: w * 0.66, y: h * 0.44))
                    p.addLine(to: CGPoint(x: w * 0.86, y: h * 0.62))
                    p.addLine(to: CGPoint(x: w, y: h * 0.72))
                    p.addLine(to: CGPoint(x: w, y: h))
                    p.closeSubpath()
                }
                .fill(theme.secondaryGlow.opacity(0.16))

                // Foreground mountain ridge silhouette
                Path { p in
                    let w = g.size.width
                    let h = g.size.height
                    p.move(to: CGPoint(x: 0, y: h))
                    p.addLine(to: CGPoint(x: 0, y: h * 0.80))
                    p.addLine(to: CGPoint(x: w * 0.18, y: h * 0.58))
                    p.addLine(to: CGPoint(x: w * 0.34, y: h * 0.76))
                    p.addLine(to: CGPoint(x: w * 0.56, y: h * 0.52))
                    p.addLine(to: CGPoint(x: w * 0.74, y: h * 0.74))
                    p.addLine(to: CGPoint(x: w * 0.90, y: h * 0.62))
                    p.addLine(to: CGPoint(x: w, y: h * 0.78))
                    p.addLine(to: CGPoint(x: w, y: h))
                    p.closeSubpath()
                }
                .fill(Color.black.opacity(0.42))
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Quick Notes & To-Do Models

public struct IslandTodoItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var text: String
    public var isDone: Bool

    public init(id: UUID = UUID(), text: String, isDone: Bool = false) {
        self.id = id
        self.text = text
        self.isDone = isDone
    }
}

// MARK: - Live Activity Banner (AirPods / Charging / Hydration / Calendar)

public struct IslandBannerEvent: Equatable, Sendable {
    public let id: UUID
    public let icon: String
    public let title: String
    public let subtitle: String?
    public let tintName: String // "cyan", "green", "orange", "pink", "purple"
    public let actionTitle: String?

    public init(
        id: UUID = UUID(),
        icon: String,
        title: String,
        subtitle: String? = nil,
        tintName: String = "cyan",
        actionTitle: String? = nil
    ) {
        self.id = id
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.tintName = tintName
        self.actionTitle = actionTitle
    }

    public var tintColor: Color {
        switch tintName {
        case "green": return .green
        case "orange": return .orange
        case "pink": return .pink
        case "purple": return .purple
        default: return .cyan
        }
    }
}

// MARK: - Calendar Upcoming Meeting Reader (Apple Calendar / Synced Google Calendar)

public struct UpcomingMeetingInfo: Equatable, Sendable {
    public let title: String
    public let startDate: Date
    public let location: String?

    public func countdownLabel(from now: Date = Date()) -> String {
        let mins = max(0, Int(ceil(startDate.timeIntervalSince(now) / 60.0)))
        if mins <= 1 { return "sắp bắt đầu" }
        if mins < 60 { return "sau \(mins)p" }
        let h = mins / 60
        let m = mins % 60
        return m > 0 ? "sau \(h)g\(m)p" : "sau \(h)g"
    }
}

public enum CalendarMeetingReader {
    private static let store = EKEventStore()

    public static func hasAccess() -> Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14.0, *) {
            return status == .fullAccess
        }
        return status.rawValue == 3
    }

    public static func requestAccessIfNeeded(completion: @escaping @Sendable (Bool) -> Void) {
        if hasAccess() {
            completion(true)
            return
        }
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents { granted, _ in
                completion(granted)
            }
        } else {
            store.requestAccess(to: .event) { granted, _ in
                completion(granted)
            }
        }
    }

    public static func nextMeetingWithinHours(_ hours: Double = 8.0) -> UpcomingMeetingInfo? {
        guard hasAccess() else { return nil }
        let now = Date()
        let end = now.addingTimeInterval(hours * 3600)
        let pred = store.predicateForEvents(withStart: now.addingTimeInterval(-300), end: end, calendars: nil)
        let events = store.events(matching: pred)
            .filter { !$0.isAllDay && $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
        guard let first = events.first else { return nil }
        return UpcomingMeetingInfo(
            title: first.title ?? "Meeting",
            startDate: first.startDate,
            location: first.location
        )
    }

    /// Returns calendar events scheduled for a specific day offset (`0` = today, `1` = tomorrow).
    public static func meetings(forDayOffset dayOffset: Int) -> [UpcomingMeetingInfo] {
        guard hasAccess() else { return [] }
        let cal = Calendar.current
        let startOfToday = cal.startOfDay(for: Date())
        guard let dayStart = cal.date(byAdding: .day, value: dayOffset, to: startOfToday),
              let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart) else { return [] }
        let pred = store.predicateForEvents(withStart: dayStart, end: dayEnd, calendars: nil)
        return store.events(matching: pred)
            .sorted { $0.startDate < $1.startDate }
            .prefix(8)
            .map {
                UpcomingMeetingInfo(
                    title: $0.title ?? "Sự kiện",
                    startDate: $0.startDate,
                    location: $0.location
                )
            }
    }
}
