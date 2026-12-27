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
        let activeTab = displayManager.selectedMainTab
        ZStack {
            if theme.reduceEffectsMode {
                Color(nsColor: .windowBackgroundColor)
                    .ignoresSafeArea()
            } else {
                // True macOS 26 Native Liquid Glass (NSGlassEffectView) / macOS 14-15 HUD vibrancy
                NativeLiquidGlassView(
                    cornerRadius: isExpandedWindow ? 0 : 12,
                    style: .regular,
                    tintColor: NSColor(theme.colorTheme.color).withAlphaComponent(0.05)
                )
                .ignoresSafeArea()

                VStack(spacing: 0) {
                    ZStack {
                        RadialGradient(
                            colors: [theme.colorTheme.color.opacity(0.18), .clear],
                            center: .topLeading,
                            startRadius: 10,
                            endRadius: 210
                        )
                        RadialGradient(
                            colors: [theme.colorTheme.gradientEnd.opacity(0.12), .clear],
                            center: .topTrailing,
                            startRadius: 10,
                            endRadius: 190
                        )
                    }
                    .frame(height: 140)
                    Spacer()
                }
                .allowsHitTesting(false)
            }

            VStack(spacing: 0) {
                HeaderBar(caffeinate: .shared, language: language)
                TopTabBar(selectedTab: $displayManager.selectedMainTab)
                Divider().opacity(0.45).padding(.horizontal, 10)

                // Render ONLY the active tab so inactive 2000-line view hierarchies are freed from RAM
                Group {
                    switch activeTab {
                    case 0:
                        DisplaysTabView(displayManager: displayManager, modeManager: .shared, permissions: .shared)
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
                    case 3:
                        StartupTabView(startup: .shared, launchAtLogin: .shared)
                    default:
                        CleanerTabView(cleaner: .shared)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .onChange(of: displayManager.selectedMainTab) { _, newTab in
                    ProcessMonitorManager.shared.setTaskViewActive(newTab == 1 && displayManager.selectedSystemSection == 3)
                }

                Divider().opacity(0.45).padding(.horizontal, 10)
                FooterView(isExpandedWindow: isExpandedWindow, onExpandWindow: onExpandWindow)
            }
            .frame(
                minWidth: isExpandedWindow ? 560 : 380,
                idealWidth: isExpandedWindow ? 680 : 380,
                maxWidth: isExpandedWindow ? .infinity : 380,
                minHeight: isExpandedWindow ? 560 : 570,
                idealHeight: isExpandedWindow ? 680 : 570,
                maxHeight: isExpandedWindow ? .infinity : 570
            )
            .clipped()
        }
        .id("\(language.currentLanguage.rawValue)_\(theme.colorTheme.rawValue)_\(theme.reduceEffectsMode)")
        .tint(theme.colorTheme.color)
        .preferredColorScheme(theme.appearanceMode.colorScheme)
        .modifier(MainContainerFrameModifier(isExpandedWindow: isExpandedWindow))
        .clipped()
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
