import SwiftUI

public struct MainView: View {
    @ObservedObject var displayManager: DisplayManager = .shared
    @ObservedObject var language: LanguageManager = .shared
    @ObservedObject var theme: AppThemeManager = .shared
    public let isExpandedWindow: Bool
    public let onExpandWindow: (() -> Void)?

    public init(isExpandedWindow: Bool = false, onExpandWindow: (() -> Void)? = nil) {
        self.isExpandedWindow = isExpandedWindow
        self.onExpandWindow = onExpandWindow
    }

    public var body: some View {
        ZStack {
            // Layered ambient theme aurora backdrop (subtle, rich, smooth on theme change)
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                ZStack {
                    RadialGradient(
                        colors: [theme.colorTheme.color.opacity(0.22), .clear],
                        center: .topLeading,
                        startRadius: 10,
                        endRadius: 230
                    )
                    RadialGradient(
                        colors: [theme.colorTheme.gradientEnd.opacity(0.16), .clear],
                        center: .topTrailing,
                        startRadius: 10,
                        endRadius: 210
                    )
                }
                .frame(height: 170)
                Spacer()
            }
            .allowsHitTesting(false)
            .animation(.easeInOut(duration: 0.45), value: theme.colorTheme)

            VStack(spacing: 0) {
                HeaderBar(caffeinate: .shared, language: language)
                TopTabBar(selectedTab: $displayManager.selectedMainTab)
                Divider().opacity(0.55).padding(.horizontal, 10)

                ZStack {
                    switch displayManager.selectedMainTab {
                    case 0:
                        DisplaysTabView(displayManager: displayManager, modeManager: .shared, permissions: .shared)
                            .transition(.opacity.combined(with: .scale(scale: 0.985)))
                    case 1:
                        SystemTabView(
                            monitor: .shared,
                            battery: .shared,
                            fan: .shared,
                            diskSpeed: .shared,
                            network: .shared,
                            caffeinate: .shared,
                            processMonitor: .shared,
                            eyeCare: .shared,
                            airpods: .shared
                        )
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                    case 2:
                        ProductivityTabView(
                            clipboard: .shared,
                            snap: .shared,
                            switcher: .shared,
                            finderCutPaste: .shared,
                            vietnameseInput: .shared,
                            mouseFix: .shared,
                            menuBarHider: .shared,
                            quickActions: .shared,
                            launchAtLogin: .shared,
                            shortcuts: .shared
                        )
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                    case 3:
                        StartupTabView(startup: .shared, launchAtLogin: .shared)
                            .transition(.opacity.combined(with: .scale(scale: 0.985)))
                    default:
                        CleanerTabView(cleaner: .shared)
                            .transition(.opacity.combined(with: .scale(scale: 0.985)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.spring(response: 0.30, dampingFraction: 0.84), value: displayManager.selectedMainTab)

                Divider().opacity(0.55).padding(.horizontal, 10)
                FooterView(isExpandedWindow: isExpandedWindow, onExpandWindow: onExpandWindow)
            }
        }
        .id("\(language.currentLanguage.rawValue)_\(theme.colorTheme.rawValue)")
        .tint(theme.colorTheme.color)
        .preferredColorScheme(theme.appearanceMode.colorScheme)
        .modifier(MainContainerFrameModifier(isExpandedWindow: isExpandedWindow))
    }
}

private struct MainContainerFrameModifier: ViewModifier {
    let isExpandedWindow: Bool

    func body(content: Content) -> some View {
        if isExpandedWindow {
            content
                .padding(.top, 4)
                .frame(minWidth: 560, maxWidth: .infinity, minHeight: 560, maxHeight: .infinity)
        } else {
            content
                .frame(width: 380, height: 570)
        }
    }
}
