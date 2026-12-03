import Foundation
import AppKit
import SwiftUI

@MainActor
public final class ScreenshotManager: ObservableObject, SkyModule {
    public static let shared = ScreenshotManager()
    public let moduleID = "screenshot"

    private var editorWindow: NSWindow?

    private init() {}
    public func start() {}
    public func stop() {
        editorWindow?.close()
        editorWindow = nil
    }

    public func captureInteractiveToClipboard() {
        let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("skymymac_shot_\(UUID().uuidString).png")
        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            proc.arguments = ["-i", tmpURL.path]
            try? proc.run()
            proc.waitUntilExit()
            guard FileManager.default.fileExists(atPath: tmpURL.path),
                  let image = NSImage(contentsOf: tmpURL) else {
                try? FileManager.default.removeItem(at: tmpURL)
                return
            }
            try? FileManager.default.removeItem(at: tmpURL)
            Task { @MainActor [weak self] in
                self?.openAnnotationEditor(for: image)
            }
        }
    }

    public func openAnnotationEditor(for image: NSImage) {
        editorWindow?.close()
        let winSize = NSSize(
            width: min(920, max(600, image.size.width * 0.7)),
            height: min(680, max(440, image.size.height * 0.7 + 48))
        )
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: winSize),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = tr("Chú thích ảnh chụp — SkyMyMac", "Screenshot Annotator — SkyMyMac")
        let view = ScreenshotAnnotationView(
            image: image,
            onCopy: { [weak self] strokes in
                let rendered = Self.renderAnnotated(image: image, strokes: strokes)
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.writeObjects([rendered])
                ClipboardManager.shared.checkPasteboard()
                self?.editorWindow?.close()
                self?.editorWindow = nil
            },
            onSave: { [weak self] strokes in
                let rendered = Self.renderAnnotated(image: image, strokes: strokes)
                Self.saveToDownloads(rendered)
                self?.editorWindow?.close()
                self?.editorWindow = nil
            },
            onClose: { [weak self] in
                self?.editorWindow?.close()
                self?.editorWindow = nil
            }
        )
        window.contentViewController = NSHostingController(rootView: view)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        editorWindow = window
    }

    public static func renderAnnotated(image: NSImage, strokes: [AnnotationStroke]) -> NSImage {
        let size = image.size
        let result = NSImage(size: size)
        result.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: size))

        for stroke in strokes {
            guard let first = stroke.points.first else { continue }
            // Convert normalized top-left SwiftUI coords to AppKit bottom-left coords
            let p1 = CGPoint(x: first.x * size.width, y: (1 - first.y) * size.height)
            let last = stroke.points.last ?? first
            let p2 = CGPoint(x: last.x * size.width, y: (1 - last.y) * size.height)

            switch stroke.tool {
            case .pen, .highlighter:
                let path = NSBezierPath()
                path.lineWidth = stroke.lineWidth
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.move(to: p1)
                for pt in stroke.points.dropFirst() {
                    path.line(to: CGPoint(x: pt.x * size.width, y: (1 - pt.y) * size.height))
                }
                (stroke.tool == .highlighter ? stroke.color.withAlphaComponent(0.38) : stroke.color).setStroke()
                path.stroke()
            case .rect:
                let rect = NSRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
                let path = NSBezierPath(rect: rect)
                path.lineWidth = stroke.lineWidth
                stroke.color.setStroke()
                path.stroke()
            case .blur:
                let rect = NSRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
                NSColor.black.withAlphaComponent(0.88).setFill()
                rect.fill()
            case .arrow:
                let path = NSBezierPath()
                path.lineWidth = stroke.lineWidth
                path.lineCapStyle = .round
                path.move(to: p1)
                path.line(to: p2)
                let angle = atan2(p2.y - p1.y, p2.x - p1.x)
                let headLen: CGFloat = 14
                path.move(to: p2)
                path.line(to: CGPoint(x: p2.x - headLen * cos(angle - .pi / 6), y: p2.y - headLen * sin(angle - .pi / 6)))
                path.move(to: p2)
                path.line(to: CGPoint(x: p2.x - headLen * cos(angle + .pi / 6), y: p2.y - headLen * sin(angle + .pi / 6)))
                stroke.color.setStroke()
                path.stroke()
            }
        }

        result.unlockFocus()
        return result
    }

    private static func saveToDownloads(_ image: NSImage) {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]),
              let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return }
        let name = "SkyMyMac-\(Int(Date().timeIntervalSince1970)).png"
        try? png.write(to: downloads.appendingPathComponent(name), options: .atomic)
    }
}
