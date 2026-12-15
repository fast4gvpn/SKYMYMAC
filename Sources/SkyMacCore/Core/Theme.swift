import SwiftUI
import AppKit
import Combine

// MARK: - App Color Theme & Custom App Icon Manager

public enum AppColorTheme: String, CaseIterable, Identifiable, Sendable {
    case oceanBlue
    case cyberNeon
    case emeraldMint
    case sunsetAmber
    case roseQuartz
    case obsidianMono

    public var id: String { rawValue }

    @MainActor
    public var displayName: String {
        switch self {
        case .oceanBlue: return tr("Xanh Biển (Mặc định)", "Ocean Blue (Default)")
        case .cyberNeon: return "Cyber Neon (Tím Hồng)"
        case .emeraldMint: return tr("Ngọc Lục Bảo", "Emerald Mint")
        case .sunsetAmber: return tr("Hoàng Hôn Cam", "Sunset Amber")
        case .roseQuartz: return tr("Hồng Thạch Anh", "Rose Quartz")
        case .obsidianMono: return tr("Tối Giản Slate", "Obsidian Mono")
        }
    }

    public var color: Color {
        switch self {
        case .oceanBlue: return Color(red: 0.14, green: 0.52, blue: 1.0)
        case .cyberNeon: return Color(red: 0.68, green: 0.28, blue: 1.0)
        case .emeraldMint: return Color(red: 0.10, green: 0.76, blue: 0.56)
        case .sunsetAmber: return Color(red: 1.0, green: 0.48, blue: 0.16)
        case .roseQuartz: return Color(red: 0.96, green: 0.30, blue: 0.56)
        case .obsidianMono: return Color(red: 0.45, green: 0.50, blue: 0.60)
        }
    }

    public var gradientEnd: Color {
        switch self {
        case .oceanBlue: return Color.cyan
        case .cyberNeon: return Color(red: 1.0, green: 0.20, blue: 0.72)
        case .emeraldMint: return Color.teal
        case .sunsetAmber: return Color.pink
        case .roseQuartz: return Color.purple
        case .obsidianMono: return Color.gray
        }
    }
}

public enum AppAppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system
    case dark
    case light

    public var id: String { rawValue }

    @MainActor
    public var displayName: String {
        switch self {
        case .system: return tr("Tự động theo máy", "System")
        case .dark: return tr("Tối (Dark)", "Dark")
        case .light: return tr("Sáng (Light)", "Light")
        }
    }

    public var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}

public enum AppIconStyle: String, CaseIterable, Identifiable, Sendable {
    case classicBlue
    case neonCyber
    case darkObsidian
    case sunsetGold
    case emeraldPro
    case liquidGlass

    public var id: String { rawValue }

    @MainActor
    public var displayName: String {
        switch self {
        case .classicBlue: return "Classic Blue"
        case .neonCyber: return "Neon Cyber"
        case .darkObsidian: return "Dark Obsidian"
        case .sunsetGold: return "Sunset Gold"
        case .emeraldPro: return "Emerald Pro"
        case .liquidGlass: return "Liquid Glass"
        }
    }

    fileprivate var palette: (NSColor, NSColor, NSColor) {
        switch self {
        case .classicBlue:
            return (NSColor(srgbRed: 0.08, green: 0.40, blue: 0.98, alpha: 1), NSColor(srgbRed: 0.05, green: 0.78, blue: 0.98, alpha: 1), .white)
        case .neonCyber:
            return (NSColor(srgbRed: 0.46, green: 0.12, blue: 0.96, alpha: 1), NSColor(srgbRed: 0.98, green: 0.18, blue: 0.68, alpha: 1), NSColor(srgbRed: 0.72, green: 0.98, blue: 1.0, alpha: 1))
        case .darkObsidian:
            return (NSColor(srgbRed: 0.10, green: 0.11, blue: 0.16, alpha: 1), NSColor(srgbRed: 0.22, green: 0.24, blue: 0.34, alpha: 1), NSColor(srgbRed: 0.38, green: 0.88, blue: 1.0, alpha: 1))
        case .sunsetGold:
            return (NSColor(srgbRed: 0.98, green: 0.32, blue: 0.18, alpha: 1), NSColor(srgbRed: 1.0, green: 0.74, blue: 0.18, alpha: 1), .white)
        case .emeraldPro:
            return (NSColor(srgbRed: 0.04, green: 0.54, blue: 0.44, alpha: 1), NSColor(srgbRed: 0.18, green: 0.88, blue: 0.62, alpha: 1), .white)
        case .liquidGlass:
            return (NSColor(srgbRed: 0.18, green: 0.56, blue: 0.92, alpha: 0.92), NSColor(srgbRed: 0.72, green: 0.86, blue: 1.0, alpha: 0.95), .white)
        }
    }
}

@MainActor
public final class AppThemeManager: ObservableObject {
    public static let shared = AppThemeManager()

    @Published public var colorTheme: AppColorTheme {
        didSet {
            UserDefaults.standard.set(colorTheme.rawValue, forKey: "skymymac_app_color_theme")
            Tone.setAccent(colorTheme.color, gradientEnd: colorTheme.gradientEnd)
        }
    }

    @Published public var appearanceMode: AppAppearanceMode {
        didSet {
            UserDefaults.standard.set(appearanceMode.rawValue, forKey: "skymymac_app_appearance")
        }
    }

    @Published public var iconStyle: AppIconStyle {
        didSet {
            UserDefaults.standard.set(iconStyle.rawValue, forKey: "skymymac_app_icon_style")
            applyAppIcon()
        }
    }

    private init() {
        let rawColor = UserDefaults.standard.string(forKey: "skymymac_app_color_theme") ?? ""
        let parsedColor = AppColorTheme(rawValue: rawColor) ?? .oceanBlue
        self.colorTheme = parsedColor
        Tone.setAccent(parsedColor.color, gradientEnd: parsedColor.gradientEnd)

        let rawApp = UserDefaults.standard.string(forKey: "skymymac_app_appearance") ?? ""
        self.appearanceMode = AppAppearanceMode(rawValue: rawApp) ?? .system

        let rawIcon = UserDefaults.standard.string(forKey: "skymymac_app_icon_style") ?? ""
        self.iconStyle = AppIconStyle(rawValue: rawIcon) ?? .classicBlue
    }

    public func applyAppIcon() {
        guard NSApp != nil else { return }
        if let img = Self.renderIcon(style: iconStyle, size: 256) {
            NSApp.applicationIconImage = img
        }
    }

    public nonisolated static func renderIcon(style: AppIconStyle, size: CGFloat = 256) -> NSImage? {
        let img = NSImage(size: NSSize(width: size, height: size))
        img.lockFocus()
        defer { img.unlockFocus() }

        let pad = size * 0.08
        let rect = NSRect(x: pad, y: pad, width: size - pad * 2, height: size - pad * 2)
        let radius = rect.width * 0.225
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        let (c1, c2, fg) = style.palette

        if let grad = NSGradient(starting: c1, ending: c2) {
            grad.draw(in: path, angle: -45)
        }
        NSColor.white.withAlphaComponent(0.28).setStroke()
        path.lineWidth = size * 0.014
        path.stroke()

        // Draw crisp bolt / sparkles emblem
        if let sym = NSImage(systemSymbolName: "sparkles.rectangle.stack.fill", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: size * 0.38, weight: .semibold)
            let styled = sym.withSymbolConfiguration(cfg) ?? sym
            let symSize = styled.size
            let dst = NSRect(
                x: (size - symSize.width) / 2,
                y: (size - symSize.height) / 2,
                width: symSize.width,
                height: symSize.height
            )
            fg.set()
            styled.draw(in: dst, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
        return img
    }
}

/// Design tokens shared across the entire SkyMac UI.
public enum FS {
    public static let caption: CGFloat = 10
    public static let label: CGFloat = 11
    public static let body: CGFloat = 12
    public static let title: CGFloat = 13
    public static let subhead: CGFloat = 14
    public static let value: CGFloat = 16
    public static let display: CGFloat = 22
}

public enum Rad {
    public static let sm: CGFloat = 6
    public static let md: CGFloat = 10
    public static let lg: CGFloat = 14
}

public enum Tone {
    public private(set) static var accent: Color = Color(red: 0.14, green: 0.52, blue: 1.0)
    public private(set) static var gradientEnd: Color = Color.cyan
    public static func setAccent(_ color: Color, gradientEnd: Color = Color.cyan) {
        accent = color
        self.gradientEnd = gradientEnd
    }
    public static var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, gradientEnd], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    public static let good = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.40, green: 0.72, blue: 0.52, alpha: 1)
            : NSColor(srgbRed: 0.18, green: 0.50, blue: 0.34, alpha: 1)
    })
    public static let warn = Color.orange
    public static let bad = Color.red
    public static let muted = Color.secondary
}

public struct FlowLayout: Layout {
    public var spacing: CGFloat = 6

    public init(spacing: CGFloat = 6) {
        self.spacing = spacing
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, width: CGFloat = 0
        for sub in subviews {
            let sz = sub.sizeThatFits(.unspecified)
            if x > 0 && x + sz.width > maxW {
                x = 0
                y += rowH + spacing
                rowH = 0
            }
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
            width = max(width, x - spacing)
        }
        return CGSize(width: proposal.width ?? width, height: y + rowH)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for sub in subviews {
            let sz = sub.sizeThatFits(.unspecified)
            if x > 0 && x + sz.width > bounds.width {
                x = 0
                y += rowH + spacing
                rowH = 0
            }
            sub.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), anchor: .topLeading, proposal: .unspecified)
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
    }
}

/// Tactile spring micro-interaction button style for smooth hover lift & press feedback.
public struct TactileScaleButtonStyle: ButtonStyle {
    public var hoverGlow: Color = .clear
    public init(hoverGlow: Color = .clear) {
        self.hoverGlow = hoverGlow
    }

    public func makeBody(configuration: Configuration) -> some View {
        TactileBody(configuration: configuration, hoverGlow: hoverGlow)
    }

    private struct TactileBody: View {
        let configuration: Configuration
        let hoverGlow: Color
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.95 : (isHovered ? 1.02 : 1.0))
                .brightness(isHovered ? 0.04 : 0)
                .shadow(color: isHovered ? hoverGlow.opacity(0.32) : .clear, radius: isHovered ? 6 : 0, y: 1)
                .animation(.spring(response: 0.24, dampingFraction: 0.72), value: isHovered)
                .animation(.spring(response: 0.18, dampingFraction: 0.68), value: configuration.isPressed)
                .onHover { isHovered = $0 }
        }
    }
}

private struct InteractiveGlassCardModifier: ViewModifier {
    @State private var isHovered = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Rad.md + 2, style: .continuous)
        content
            .background(
                ZStack {
                    shape.fill(Color(nsColor: .controlBackgroundColor).opacity(0.84))
                    // Subtle top specular glass sheen
                    shape.fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.08), Color.clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
                }
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: isHovered
                                ? [Tone.accent.opacity(0.55), Tone.gradientEnd.opacity(0.35)]
                                : [Color.white.opacity(0.14), Color.primary.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: isHovered ? 1.15 : 0.85
                    )
                )
                .shadow(
                    color: isHovered ? Tone.accent.opacity(0.14) : Color.black.opacity(0.12),
                    radius: isHovered ? 8 : 3,
                    y: 2
                )
            )
            .animation(.easeOut(duration: 0.20), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

public extension View {
    func cardBackground() -> some View {
        modifier(InteractiveGlassCardModifier())
    }
}

public struct SelectableChipButton: View {
    public let title: String
    public let isSelected: Bool
    public var activeColor: Color = Tone.accent
    public let action: () -> Void

    public init(_ title: String, isSelected: Bool, activeColor: Color = Tone.accent, action: @escaping () -> Void) {
        self.title = title
        self.isSelected = isSelected
        self.activeColor = activeColor
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: FS.label, weight: isSelected ? .semibold : .medium))
                .lineLimit(1)
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .background(
                    RoundedRectangle(cornerRadius: Rad.sm + 1, style: .continuous)
                        .fill(
                            isSelected
                                ? AnyShapeStyle(LinearGradient(colors: [activeColor, activeColor == Tone.accent ? Tone.gradientEnd : activeColor.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                : AnyShapeStyle(Color.primary.opacity(0.08))
                        )
                )
                .shadow(color: isSelected ? activeColor.opacity(0.38) : .clear, radius: 5, y: 1)
                .foregroundColor(isSelected ? .white : .primary)
        }
        .buttonStyle(TactileScaleButtonStyle(hoverGlow: activeColor))
        .animation(.spring(response: 0.28, dampingFraction: 0.76), value: isSelected)
    }
}

/// Clean, equal-width segmented pill bar with liquid matchedGeometryEffect sliding indicator.
public struct UniformSegmentedBar<Value: Hashable>: View {
    public let items: [(value: Value, title: String)]
    @Binding public var selection: Value
    @Namespace private var segNS

    public init(items: [(value: Value, title: String)], selection: Binding<Value>) {
        self.items = items
        self._selection = selection
    }

    public var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                let isSelected = selection == item.value
                Button(action: {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) {
                        selection = item.value
                    }
                }) {
                    Text(item.title)
                        .font(.system(size: FS.label, weight: isSelected ? .bold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .foregroundColor(isSelected ? .white : Tone.muted)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: Rad.sm + 1, style: .continuous)
                                    .fill(Tone.accentGradient)
                                    .shadow(color: Tone.accent.opacity(0.42), radius: 5, y: 1)
                                    .matchedGeometryEffect(id: "segActivePill", in: segNS)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: Rad.sm + 3, style: .continuous)
                .fill(Color.primary.opacity(0.07))
                .overlay(
                    RoundedRectangle(cornerRadius: Rad.sm + 3, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 0.7)
                )
        )
    }
}

/// Equal-width single-line choice tile for 2/3/4/5-column option rows (never wraps awkwardly).
public struct UniformChoiceTile: View {
    public let title: String
    public var icon: String? = nil
    public let isSelected: Bool
    public var activeColor: Color = Tone.accent
    public let action: () -> Void

    public init(
        _ title: String,
        icon: String? = nil,
        isSelected: Bool,
        activeColor: Color = Tone.accent,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.icon = icon
        self.isSelected = isSelected
        self.activeColor = activeColor
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 10, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: FS.caption + 0.5, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 27)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: Rad.sm + 1, style: .continuous)
                    .fill(
                        isSelected
                            ? AnyShapeStyle(LinearGradient(colors: [activeColor, activeColor == Tone.accent ? Tone.gradientEnd : activeColor.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            : AnyShapeStyle(Color.primary.opacity(0.07))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: Rad.sm + 1, style: .continuous)
                    .stroke(isSelected ? Color.white.opacity(0.24) : Color.primary.opacity(0.07), lineWidth: 0.8)
            )
            .shadow(color: isSelected ? activeColor.opacity(0.35) : .clear, radius: 5, y: 1)
            .foregroundColor(isSelected ? .white : .primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileScaleButtonStyle(hoverGlow: activeColor))
        .animation(.spring(response: 0.28, dampingFraction: 0.76), value: isSelected)
    }
}

/// Uniform-height action button matching ChoiceTile geometry so rows never look lopsided.
public struct UniformActionButton: View {
    public let title: String
    public var icon: String? = nil
    public var isPrimary: Bool = false
    public var tint: Color = Tone.accent
    public var expandWidth: Bool = true
    public let action: () -> Void

    public init(
        _ title: String,
        icon: String? = nil,
        isPrimary: Bool = false,
        tint: Color = Tone.accent,
        expandWidth: Bool = true,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.icon = icon
        self.isPrimary = isPrimary
        self.tint = tint
        self.expandWidth = expandWidth
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 10.5, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: FS.caption + 0.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: expandWidth ? .infinity : nil)
            .frame(height: 27)
            .padding(.horizontal, expandWidth ? 6 : 10)
            .background(
                RoundedRectangle(cornerRadius: Rad.sm + 1, style: .continuous)
                    .fill(
                        isPrimary
                            ? AnyShapeStyle(LinearGradient(colors: [tint, tint == Tone.accent ? Tone.gradientEnd : tint.opacity(0.78)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            : AnyShapeStyle(tint.opacity(0.13))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: Rad.sm + 1, style: .continuous)
                    .stroke(isPrimary ? Color.white.opacity(0.24) : tint.opacity(0.24), lineWidth: 0.9)
            )
            .shadow(color: isPrimary ? tint.opacity(0.36) : .clear, radius: 5, y: 1)
            .foregroundColor(isPrimary ? .white : (tint == .primary ? .primary : tint))
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileScaleButtonStyle(hoverGlow: tint))
    }
}
