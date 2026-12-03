import Foundation
import AppKit
import SwiftUI
import Combine

/// Always-on-top floating reference image overlay (Pin Screenshot / Color Reference for Premiere & Design).
@MainActor
public final class PinScreenshotManager: ObservableObject, SkyModule {
    public static let shared = PinScreenshotManager()
    public let moduleID = "pin_screenshot"

    public final class PinnedEntry: Identifiable, ObservableObject {
        public let id = UUID()
        public let image: NSImage
        public let title: String
        @Published public var opacity: Double = 1.0
        @Published public var isClickThrough: Bool = false
        weak var panel: NSPanel?

        init(image: NSImage, title: String) {
            self.image = image
            self.title = title
        }
    }

    @Published public private(set) var pinnedEntries: [PinnedEntry] = []
    private var panels: [UUID: NSPanel] = [:]

    private init() {}
    public func start() {}
    public func stop() {
        closeAll()
    }

    /// Called by `KeyInterceptor.onFlagsChanged` so holding `⌥ Option` temporarily lets user grab/un-ghost click-through pins.
    public func handleModifierFlagsChanged(_ flags: CGEventFlags) {
        let optionHeld = flags.contains(.maskAlternate)
        for entry in pinnedEntries where entry.isClickThrough {
            panels[entry.id]?.ignoresMouseEvents = !optionHeld
        }
    }

    public func captureAndPin() {
        let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("skymymac_pin_\(UUID().uuidString).png")
        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            proc.arguments = ["-i", "-x", tmpURL.path]
            try? proc.run()
            proc.waitUntilExit()
            guard FileManager.default.fileExists(atPath: tmpURL.path),
                  let img = NSImage(contentsOf: tmpURL) else {
                try? FileManager.default.removeItem(at: tmpURL)
                return
            }
            try? FileManager.default.removeItem(at: tmpURL)
            Task { @MainActor [weak self] in
                self?.pinImage(img, title: "Pin")
            }
        }
    }

    @discardableResult
    public func pinFromClipboard() -> Bool {
        let pb = NSPasteboard.general
        if let images = pb.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage],
           let first = images.first {
            pinImage(first, title: "Clipboard")
            return true
        }
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let firstURL = urls.first,
           let img = NSImage(contentsOf: firstURL) {
            pinImage(img, title: firstURL.lastPathComponent)
            return true
        }
        return false
    }

    public func pinImage(_ image: NSImage, title: String = "Pin") {
        let entry = PinnedEntry(image: image, title: title)
        let rawSize = image.size
        let maxDim: CGFloat = 520
        let minDim: CGFloat = 160
        var w = max(minDim, rawSize.width)
        var h = max(minDim, rawSize.height)
        if w > maxDim || h > maxDim {
            let ratio = min(maxDim / w, maxDim / h)
            w = max(minDim, w * ratio)
            h = max(minDim, h * ratio)
        }

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: w, height: h + 30),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.minSize = NSSize(width: 140, height: 120)

        entry.panel = panel
        panel.contentViewController = NSHostingController(
            rootView: PinnedOverlayView(
                entry: entry,
                onToggleGhost: { [weak self] in
                    self?.toggleGhost(for: entry.id)
                },
                onCopy: {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.writeObjects([image])
                },
                onClose: { [weak self] in
                    self?.closePin(id: entry.id)
                }
            )
        )

        if let screen = NSScreen.main {
            let vf = screen.visibleFrame
            let offset = CGFloat(pinnedEntries.count % 5) * 24
            let x = vf.maxX - w - 36 - offset
            let y = vf.maxY - h - 66 - offset
            panel.setFrameOrigin(NSPoint(x: max(vf.minX + 16, x), y: max(vf.minY + 16, y)))
        } else {
            panel.center()
        }

        panels[entry.id] = panel
        pinnedEntries.append(entry)
        panel.orderFrontRegardless()
    }

    public func toggleGhost(for id: UUID) {
        guard let entry = pinnedEntries.first(where: { $0.id == id }),
              let panel = panels[id] else { return }
        entry.isClickThrough.toggle()
        panel.ignoresMouseEvents = entry.isClickThrough
    }

    public func closePin(id: UUID) {
        panels[id]?.orderOut(nil)
        panels.removeValue(forKey: id)
        pinnedEntries.removeAll { $0.id == id }
    }

    public func closeAll() {
        for (_, p) in panels {
            p.orderOut(nil)
        }
        panels.removeAll()
        pinnedEntries.removeAll()
    }
}

private struct PinnedOverlayView: View {
    @ObservedObject var entry: PinScreenshotManager.PinnedEntry
    let onToggleGhost: () -> Void
    let onCopy: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Compact floating control bar
            HStack(spacing: 6) {
                Image(systemName: "pin.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(Tone.warn)
                Slider(value: $entry.opacity, in: 0.25...1.0)
                    .controlSize(.mini)
                    .frame(width: 68)
                    .help(tr("Độ mờ ảnh ghim", "Overlay opacity"))
                Text("\(Int(entry.opacity * 100))%")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundColor(.white.opacity(0.85))

                Spacer()

                Button(action: onToggleGhost) {
                    HStack(spacing: 2) {
                        Image(systemName: entry.isClickThrough ? "hand.point.up.braille.fill" : "cursorarrow.click")
                            .font(.system(size: 10))
                        if entry.isClickThrough {
                            Text("Giữ ⌥")
                                .font(.system(size: 9, weight: .semibold))
                        }
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(entry.isClickThrough ? Color.orange.opacity(0.85) : Color.white.opacity(0.14)))
                    .foregroundColor(.white)
                }
                .buttonStyle(.plain)
                .help(tr("Chế độ xuyên chuột (Giữ phím ⌥ để bấm lại)", "Click-through mode (Hold ⌥ to interact)"))

                Button(action: onCopy) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10))
                        .foregroundColor(.white.opacity(0.9))
                }
                .buttonStyle(.plain)
                .help(tr("Sao chép ảnh", "Copy image"))

                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.9))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(Color.black.opacity(0.76))

            Image(nsImage: entry.image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.12))
                .opacity(entry.opacity)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(entry.isClickThrough ? Color.orange.opacity(0.8) : Color.white.opacity(0.28), lineWidth: 1.2)
        )
    }
}
