import SwiftUI

public struct MainView: View {
    @ObservedObject var displayManager: DisplayManager = .shared
    @ObservedObject var language: LanguageManager = .shared
    @ObservedObject var theme: AppThemeManager = .shared
    @State private var mountedTabs: Set<Int> = [0]
    public let isExpandedWindow: Bool
    public let onExpandWindow: (() -> Void)?

    public init(isExpandedWindow: Bool = false, onExpandWindow: (() -> Void)? = nil) {
        self.isExpandedWindow = isExpandedWindow
        self.onExpandWindow = onExpandWindow
    }

    public var body: some View {
        let activeTab = displayManager.selectedMainTab
        ZStack {
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()

            if !theme.reduceEffectsMode {
                VStack(spacing: 0) {
                    ZStack {
                        RadialGradient(
                            colors: [theme.colorTheme.color.opacity(0.20), .clear],
                            center: .topLeading,
                            startRadius: 10,
                            endRadius: 220
                        )
                        RadialGradient(
                            colors: [theme.colorTheme.gradientEnd.opacity(0.14), .clear],
                            center: .topTrailing,
                            startRadius: 10,
                            endRadius: 200
                        )
                    }
                    .frame(height: 150)
                    Spacer()
                }
                .allowsHitTesting(false)
            }

            VStack(spacing: 0) {
                HeaderBar(caffeinate: .shared, language: language)
                TopTabBar(selectedTab: $displayManager.selectedMainTab)
                Divider().opacity(0.55).padding(.horizontal, 10)

                // Lazily-mounted cached tabs: instant 0ms switching after first visit without recreating view trees
                ZStack {
                    if mountedTabs.contains(0) || activeTab == 0 {
                        DisplaysTabView(displayManager: displayManager, modeManager: .shared, permissions: .shared)
                            .opacity(activeTab == 0 ? 1 : 0)
                            .allowsHitTesting(activeTab == 0)
                            .zIndex(activeTab == 0 ? 1 : 0)
                    }
                    if mountedTabs.contains(1) || activeTab == 1 {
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
                        .opacity(activeTab == 1 ? 1 : 0)
                        .allowsHitTesting(activeTab == 1)
                        .zIndex(activeTab == 1 ? 1 : 0)
                    }
                    if mountedTabs.contains(2) || activeTab == 2 {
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
                        .opacity(activeTab == 2 ? 1 : 0)
                        .allowsHitTesting(activeTab == 2)
                        .zIndex(activeTab == 2 ? 1 : 0)
                    }
                    if mountedTabs.contains(3) || activeTab == 3 {
                        StartupTabView(startup: .shared, launchAtLogin: .shared)
                            .opacity(activeTab == 3 ? 1 : 0)
                            .allowsHitTesting(activeTab == 3)
                            .zIndex(activeTab == 3 ? 1 : 0)
                    }
                    if mountedTabs.contains(4) || activeTab == 4 {
                        CleanerTabView(cleaner: .shared)
                            .opacity(activeTab == 4 ? 1 : 0)
                            .allowsHitTesting(activeTab == 4)
                            .zIndex(activeTab == 4 ? 1 : 0)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .onAppear {
                    mountedTabs.insert(activeTab)
                }
                .onChange(of: displayManager.selectedMainTab) { _, newTab in
                    mountedTabs.insert(newTab)
                    ProcessMonitorManager.shared.setTaskViewActive(newTab == 1 && displayManager.selectedSystemSection == 3)
                }

                Divider().opacity(0.55).padding(.horizontal, 10)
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
