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
        VStack(spacing: 0) {
            HeaderBar(caffeinate: .shared, language: language)
            TopTabBar(selectedTab: $displayManager.selectedMainTab)
            Divider().padding(.horizontal, 10)

            Group {
                switch displayManager.selectedMainTab {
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

            Divider().padding(.horizontal, 10)
            FooterView(isExpandedWindow: isExpandedWindow, onExpandWindow: onExpandWindow)
        }
        .id("\(language.currentLanguage.rawValue)_\(theme.colorTheme.rawValue)")
        .tint(theme.colorTheme.color)
        .preferredColorScheme(theme.appearanceMode.colorScheme)
        .modifier(MainContainerFrameModifier(isExpandedWindow: isExpandedWindow))
        .background(Color(nsColor: .windowBackgroundColor))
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
