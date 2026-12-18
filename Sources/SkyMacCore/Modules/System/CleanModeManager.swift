import Foundation
import AppKit
import SwiftUI
import ApplicationServices
import Combine

/// Locks keyboard & mouse/trackpad clicks temporarily so user can safely wipe MacBook keys & screen.
@MainActor
public final class CleanModeManager: ObservableObject, SkyModule {
    public static let shared = CleanModeManager()
    public let moduleID = "clean_mode"

    @Published public private(set) var isLocked: Bool = false
    @Published public private(set) var remainingSeconds: Int = 0
    @Published public var durationSeconds: Int {
        didSet {
            UserDefaults.standard.set(durationSeconds, forKey: "skymymac_clean_duration")
        }
    }

    private var timer: Timer?
    private var overlayWindows: [NSWindow] = []

    private init() {
        let saved = UserDefaults.standard.integer(forKey: "skymymac_clean_duration")
        self.durationSeconds = saved > 0 ? saved : 30
    }

    public func start() {}

    public func stop() {
        unlock()
    }

    public func toggleLock() {
        if isLocked {
            unlock()
        } else {
            startCleaning()
        }
    }

    public func startCleaning(seconds: Int? = nil) {
        guard !isLocked else { return }
        if !AXIsProcessTrusted() {
            PermissionsManager.shared.requestAccessibilityPrompt()
            return
        }

        remainingSeconds = max(10, seconds ?? durationSeconds)
        isLocked = true
        KeyInterceptor.shared.isCleanModeLocked = true
        if !KeyInterceptor.shared.isRunning {
            KeyInterceptor.shared.start()
        }

        presentOverlays()

        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isLocked else { return }
                if self.remainingSeconds > 1 {
                    self.remainingSeconds -= 1
                } else {
                    self.unlock()
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    public func unlock() {
        timer?.invalidate()
        timer = nil
        isLocked = false
        remainingSeconds = 0
        KeyInterceptor.shared.isCleanModeLocked = false
        for win in overlayWindows {
            win.orderOut(nil)
        }
        overlayWindows.removeAll()
    }

    private func presentOverlays() {
        for win in overlayWindows { win.orderOut(nil) }
        overlayWindows.removeAll()

        for screen in NSScreen.screens {
            let win = NSWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            win.isReleasedWhenClosed = false
            win.level = .screenSaver
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            win.backgroundColor = NSColor.black.withAlphaComponent(0.84)
            win.isOpaque = false
            win.hasShadow = false
            win.ignoresMouseEvents = false
            win.contentViewController = NSHostingController(rootView: CleanModeOverlayView(manager: self))
            win.setFrame(screen.frame, display: true)
            win.orderFrontRegardless()
            overlayWindows.append(win)
        }
    }
}

private struct CleanModeOverlayView: View {
    @ObservedObject var manager: CleanModeManager

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "sparkles")
                .font(.system(size: 52, weight: .semibold))
                .foregroundColor(.cyan)

            Text(tr("Chế độ Vệ sinh Bàn phím & Trackpad", "Keyboard & Trackpad Clean Mode"))
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(.white)

            Text(String(format: "%02d:%02d", manager.remainingSeconds / 60, manager.remainingSeconds % 60))
                .font(.system(size: 54, weight: .bold, design: .monospaced))
                .foregroundColor(.cyan)

            Text(tr(
                "Toàn bộ phím bấm và chuột đã được khóa tạm thời để bạn lau máy an toàn.",
                "All keys and mouse clicks are temporarily locked so you can safely wipe your Mac."
            ))
            .font(.system(size: 15))
            .foregroundColor(.white.opacity(0.8))

            HStack(spacing: 6) {
                Image(systemName: "lock.open.fill")
                Text(tr("Nhấn tổ hợp  ⌘ + ⌥ + U  để mở khóa ngay lập tức", "Press  ⌘ + ⌥ + U  to unlock immediately"))
                    .font(.system(size: 14, weight: .semibold))
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(Capsule().fill(Color.white.opacity(0.14)))
            .foregroundColor(.white)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
