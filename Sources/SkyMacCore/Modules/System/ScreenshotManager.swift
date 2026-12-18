import Foundation
import AppKit
import SwiftUI
import CoreImage

@MainActor
public final class ScreenshotManager: ObservableObject, SkyModule {
    public static let shared = ScreenshotManager()
    public let moduleID = "screenshot"

    private var editorWindow: NSWindow?

    private init() {}
    public func start() {}
    public func stop() {
        closeEditorWindowSafely()
    }

    private func closeEditorWindowSafely() {
        guard let win = editorWindow else { return }
        editorWindow = nil
        DispatchQueue.main.async {
            win.orderOut(nil)
            win.close()
        }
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
        closeEditorWindowSafely()
        let winSize = NSSize(
            width: min(1040, max(840, image.size.width * 0.75)),
            height: min(720, max(480, image.size.height * 0.75 + 56))
        )
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: winSize),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 840, height: 480)
        window.title = tr("Chú thích ảnh chụp — SkyMyMac", "Screenshot Annotator — SkyMyMac")
        let view = ScreenshotAnnotationView(
            image: image,
            onCopy: { [weak self] strokes in
                let rendered = Self.renderAnnotated(image: image, strokes: strokes)
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.writeObjects([rendered])
                ClipboardManager.shared.checkPasteboard()
                HUDToastManager.shared.show(icon: "doc.on.doc.fill", title: tr("Đã chép ảnh chú thích vào Clipboard", "Copied annotated screenshot"), tint: Tone.good)
                self?.closeEditorWindowSafely()
            },
            onSave: { [weak self] strokes in
                let rendered = Self.renderAnnotated(image: image, strokes: strokes)
                if let saved = Self.saveToDownloads(rendered) {
                    HUDToastManager.shared.show(icon: "arrow.down.doc.fill", title: tr("Đã lưu ảnh vào Downloads", "Saved to Downloads"), subtitle: saved.lastPathComponent, tint: Tone.good)
                }
                self?.closeEditorWindowSafely()
            },
            onPin: { [weak self] strokes in
                let rendered = Self.renderAnnotated(image: image, strokes: strokes)
                PinScreenshotManager.shared.pinImage(rendered)
                self?.closeEditorWindowSafely()
            },
            onClose: { [weak self] in
                self?.closeEditorWindowSafely()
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
        guard size.width > 0, size.height > 0 else { return image }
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
            case .ellipse:
                let rect = NSRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
                let path = NSBezierPath(ovalIn: rect)
                path.lineWidth = stroke.lineWidth
                stroke.color.setStroke()
                path.stroke()
            case .blur:
                let rect = NSRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
                if let pixelated = Self.pixelatedCrop(from: image, rect: rect, imageSize: size) {
                    pixelated.draw(in: rect)
                } else {
                    NSColor.black.withAlphaComponent(0.88).setFill()
                    rect.fill()
                }
            case .text:
                if let text = stroke.text, !text.isEmpty {
                    let fontSize = max(14, stroke.lineWidth * 5.0)
                    let font = NSFont.systemFont(ofSize: fontSize, weight: .bold)
                    let shadow = NSShadow()
                    shadow.shadowColor = NSColor.black.withAlphaComponent(0.75)
                    shadow.shadowOffset = NSSize(width: 1.5, height: -1.5)
                    shadow.shadowBlurRadius = 2
                    let attrs: [NSAttributedString.Key: Any] = [
                        .font: font,
                        .foregroundColor: stroke.color,
                        .shadow: shadow
                    ]
                    let drawPoint = NSPoint(x: p1.x, y: p1.y - fontSize)
                    (text as NSString).draw(at: drawPoint, withAttributes: attrs)
                }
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

    private static func pixelatedCrop(from image: NSImage, rect: NSRect, imageSize: NSSize) -> NSImage? {
        guard rect.width >= 4, rect.height >= 4,
              let tiff = image.tiffRepresentation,
              let ciInput = CIImage(data: tiff) else { return nil }
        let scaleX = ciInput.extent.width / max(1, imageSize.width)
        let scaleY = ciInput.extent.height / max(1, imageSize.height)
        let ciRect = CGRect(
            x: rect.minX * scaleX,
            y: rect.minY * scaleY,
            width: rect.width * scaleX,
            height: rect.height * scaleY
        ).intersection(ciInput.extent)
        guard !ciRect.isEmpty else { return nil }
        let cropped = ciInput.cropped(to: ciRect)
        let filter = CIFilter(name: "CIPixellate")
        filter?.setValue(cropped.clampedToExtent(), forKey: kCIInputImageKey)
        filter?.setValue(max(12.0, min(32.0, min(ciRect.width, ciRect.height) * 0.12)), forKey: kCIInputScaleKey)
        guard let outCI = filter?.outputImage?.cropped(to: ciRect) else { return nil }
        let context = CIContext(options: nil)
        guard let cg = context.createCGImage(outCI, from: ciRect) else { return nil }
        return NSImage(cgImage: cg, size: rect.size)
    }

    @discardableResult
    private static func saveToDownloads(_ image: NSImage) -> URL? {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]),
              let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return nil }
        let name = "SkyMyMac-\(Int(Date().timeIntervalSince1970)).png"
        let dest = downloads.appendingPathComponent(name)
        do {
            try png.write(to: dest, options: .atomic)
            return dest
        } catch {
            return nil
        }
    }
}
