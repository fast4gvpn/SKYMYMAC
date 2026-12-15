import Foundation
import SwiftUI
import AppKit
import EventKit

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
        case .liquidGlass: return Color.cyan
        case .neonPulse: return Color(red: 1.0, green: 0.18, blue: 0.78)
        case .auroraWave: return Color(red: 0.20, green: 0.96, blue: 0.68)
        case .cyberBass: return Color(red: 0.56, green: 0.34, blue: 1.0)
        case .sunsetGlow: return Color(red: 1.0, green: 0.54, blue: 0.24)
        case .oceanDeep: return Color(red: 0.16, green: 0.78, blue: 0.98)
        case .sakuraNight: return Color(red: 1.0, green: 0.58, blue: 0.78)
        case .starlight: return Color(red: 0.72, green: 0.80, blue: 1.0)
        case .matrixGlow: return Color(red: 0.14, green: 0.96, blue: 0.42)
        case .fireBeat: return Color(red: 1.0, green: 0.30, blue: 0.18)
        case .afterDark: return Color(red: 0.62, green: 0.72, blue: 1.0)
        case .monochrome: return Color.white
        }
    }

    public var secondaryGlow: Color {
        switch self {
        case .liquidGlass: return Color.blue
        case .neonPulse: return Color.cyan
        case .auroraWave: return Color.purple
        case .cyberBass: return Color.cyan
        case .sunsetGlow: return Color.pink
        case .oceanDeep: return Color.indigo
        case .sakuraNight: return Color.purple
        case .starlight: return Color.indigo
        case .matrixGlow: return Color.teal
        case .fireBeat: return Color.yellow
        case .afterDark: return Color(red: 0.26, green: 0.20, blue: 0.52)
        case .monochrome: return Color.gray
        }
    }

    public var backgroundTint: [Color] {
        switch self {
        case .liquidGlass:
            return [Color.black.opacity(0.45), Color.blue.opacity(0.14)]
        case .neonPulse:
            return [Color(red: 0.12, green: 0.03, blue: 0.18).opacity(0.75), Color(red: 0.02, green: 0.16, blue: 0.22).opacity(0.70)]
        case .auroraWave:
            return [Color(red: 0.03, green: 0.16, blue: 0.14).opacity(0.76), Color(red: 0.10, green: 0.05, blue: 0.22).opacity(0.74)]
        case .cyberBass:
            return [Color(red: 0.10, green: 0.04, blue: 0.24).opacity(0.80), Color(red: 0.03, green: 0.10, blue: 0.24).opacity(0.76)]
        case .sunsetGlow:
            return [Color(red: 0.24, green: 0.08, blue: 0.06).opacity(0.78), Color(red: 0.18, green: 0.04, blue: 0.16).opacity(0.75)]
        case .oceanDeep:
            return [Color(red: 0.02, green: 0.10, blue: 0.22).opacity(0.80), Color(red: 0.02, green: 0.18, blue: 0.24).opacity(0.74)]
        case .sakuraNight:
            return [Color(red: 0.20, green: 0.06, blue: 0.16).opacity(0.78), Color(red: 0.09, green: 0.05, blue: 0.18).opacity(0.78)]
        case .starlight:
            return [Color(red: 0.05, green: 0.06, blue: 0.16).opacity(0.84), Color(red: 0.02, green: 0.03, blue: 0.08).opacity(0.86)]
        case .matrixGlow:
            return [Color(red: 0.01, green: 0.12, blue: 0.05).opacity(0.82), Color(red: 0.01, green: 0.06, blue: 0.04).opacity(0.84)]
        case .fireBeat:
            return [Color(red: 0.24, green: 0.05, blue: 0.03).opacity(0.80), Color(red: 0.14, green: 0.03, blue: 0.04).opacity(0.82)]
        case .afterDark:
            return [Color(red: 0.06, green: 0.07, blue: 0.18).opacity(0.88), Color(red: 0.14, green: 0.08, blue: 0.24).opacity(0.84)]
        case .monochrome:
            return [Color.black.opacity(0.82), Color(white: 0.12).opacity(0.80)]
        }
    }

    public var hasLandscapeSkin: Bool {
        self == .afterDark || self == .starlight || self == .sunsetGlow
    }
}

/// Decorative landscape / After Dark / Starlight silhouette backdrop inside Dynamic Island.
struct IslandLandscapeBackdrop: View {
    let theme: IslandVisualTheme
    let beatEnergy: Double

    var body: some View {
        GeometryReader { g in
            ZStack {
                // Subtle glowing moon / sun orb
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                theme.accentColor.opacity(0.55 + beatEnergy * 0.25),
                                theme.secondaryGlow.opacity(0.15),
                                .clear
                            ],
                            center: .center,
                            startRadius: 2,
                            endRadius: 28
                        )
                    )
                    .frame(width: 48, height: 48)
                    .position(x: g.size.width * 0.82, y: g.size.height * 0.28)

                // Twinkling stars
                ForEach(0..<10, id: \.self) { i in
                    let sx = CGFloat((i * 73 + 17) % 100) / 100.0 * g.size.width
                    let sy = CGFloat((i * 41 + 11) % 55) / 100.0 * g.size.height
                    Circle()
                        .fill(Color.white.opacity(0.35 + (i % 3 == 0 ? beatEnergy * 0.4 : 0.15)))
                        .frame(width: i % 3 == 0 ? 2.2 : 1.4, height: i % 3 == 0 ? 2.2 : 1.4)
                        .position(x: sx, y: sy)
                }

                // Mountain ridge silhouette
                Path { p in
                    let w = g.size.width
                    let h = g.size.height
                    p.move(to: CGPoint(x: 0, y: h))
                    p.addLine(to: CGPoint(x: 0, y: h * 0.78))
                    p.addLine(to: CGPoint(x: w * 0.18, y: h * 0.56))
                    p.addLine(to: CGPoint(x: w * 0.34, y: h * 0.74))
                    p.addLine(to: CGPoint(x: w * 0.56, y: h * 0.48))
                    p.addLine(to: CGPoint(x: w * 0.74, y: h * 0.72))
                    p.addLine(to: CGPoint(x: w * 0.90, y: h * 0.60))
                    p.addLine(to: CGPoint(x: w, y: h * 0.76))
                    p.addLine(to: CGPoint(x: w, y: h))
                    p.closeSubpath()
                }
                .fill(Color.black.opacity(0.36))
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
}
