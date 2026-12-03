import SwiftUI
import AppKit
import Combine

@MainActor
public final class HUDToastModel: ObservableObject {
    @Published public var icon: String = "sparkles"
    @Published public var title: String = ""
    @Published public var subtitle: String? = nil
    @Published public var tint: Color = Tone.accent
    @Published public var swatchColor: Color? = nil
    @Published public var isPresented: Bool = false

    public init() {}
}

/// Minimalist non-activating, click-through floating pill HUD toast (macOS Sonoma/Sequoia style).
@MainActor
public final class HUDToastManager: ObservableObject, SkyModule {
    public static let shared = HUDToastManager()
    public let moduleID = "hud_toast"

    @Published public var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "skymymac_hud_toast_enabled")
        }
    }

    private let model = HUDToastModel()
    private var panel: NonActivatingToastPanel?
    private var hideWorkItem: DispatchWorkItem?

    private init() {
        if UserDefaults.standard.object(forKey: "skymymac_hud_toast_enabled") != nil {
            self.isEnabled = UserDefaults.standard.bool(forKey: "skymymac_hud_toast_enabled")
        } else {
            self.isEnabled = true
        }
    }

    public func start() {}

    public func stop() {
        hideWorkItem?.cancel()
        panel?.orderOut(nil)
    }

    public func show(
        icon: String,
        title: String,
        subtitle: String? = nil,
        tint: Color = Tone.accent,
        swatchColor: Color? = nil,
        duration: TimeInterval = 1.15
    ) {
        guard isEnabled else { return }

        hideWorkItem?.cancel()
        model.icon = icon
        model.title = title
        model.subtitle = subtitle
        model.tint = tint
        model.swatchColor = swatchColor

        let width: CGFloat = 290
        let height: CGFloat = subtitle == nil ? 44 : 56

        if panel == nil {
            let p = NonActivatingToastPanel(
                contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                styleMask: [.nonactivatingPanel, .borderless],
                backing: .buffered,
                defer: false
            )
            p.isFloatingPanel = true
            p.level = .statusBar
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true
            p.hidesOnDeactivate = false
            p.ignoresMouseEvents = true

            let hosting = NSHostingController(rootView: HUDToastPillView(model: model))
            hosting.sizingOptions = []
            p.contentViewController = hosting
            panel = p
        }

        guard let panel else { return }
        panel.setContentSize(NSSize(width: width, height: height))

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            let x = vf.midX - width / 2
            let y = vf.maxY - height - 18
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }

        panel.alphaValue = 1.0
        panel.orderFrontRegardless()
        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
            model.isPresented = true
        }

        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, let panel = self.panel else { return }
                withAnimation(.easeOut(duration: 0.18)) {
                    self.model.isPresented = false
                }
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.18
                    panel.animator().alphaValue = 0.0
                }, completionHandler: {
                    Task { @MainActor [weak self] in
                        if self?.model.isPresented == false {
                            self?.panel?.orderOut(nil)
                        }
                    }
                })
            }
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }
}

private final class NonActivatingToastPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct HUDToastPillView: View {
    @ObservedObject var model: HUDToastModel

    var body: some View {
        HStack(spacing: 9) {
            if let swatch = model.swatchColor {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(swatch)
                    .frame(width: 22, height: 22)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color.primary.opacity(0.25), lineWidth: 1)
                    )
            } else {
                Image(systemName: model.icon)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(model.tint)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(model.tint.opacity(0.16)))
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(model.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                if let sub = model.subtitle, !sub.isEmpty {
                    Text(sub)
                        .font(.system(size: 10))
                        .foregroundColor(Tone.muted)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThickMaterial)
        .clipShape(Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .stroke(Color.primary.opacity(0.14), lineWidth: 0.8)
        )
        .scaleEffect(model.isPresented ? 1.0 : 0.94)
    }
}
