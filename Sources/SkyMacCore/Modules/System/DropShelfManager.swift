import Foundation
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import Combine

public struct DropShelfItem: Identifiable, Equatable {
    public let id: String // Standardized file path
    public let url: URL
    public let name: String
    public let sizeBytes: Int64
    public let isDirectory: Bool

    public init(url: URL) {
        let std = url.standardizedFileURL
        self.id = std.path
        self.url = std
        self.name = std.lastPathComponent
        let vals = try? std.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
        self.isDirectory = vals?.isDirectory ?? false
        self.sizeBytes = Int64(vals?.fileSize ?? 0)
    }
}

/// Pure, testable shake gesture detector for summoning Drop Shelf during file drag.
public struct DragShakeDetector: Sendable {
    private var anchorX: CGFloat?
    private var lastDirection: Int = 0
    private var reversalTimestamps: [TimeInterval] = []

    public init() {}

    public mutating func reset() {
        anchorX = nil
        lastDirection = 0
        reversalTimestamps.removeAll()
    }

    /// Feeds cursor X coordinate & timestamp; returns `true` when 3+ brisk reversals occur within 0.55s.
    public mutating func record(x: CGFloat, timestamp: TimeInterval) -> Bool {
        guard let anchor = anchorX else {
            anchorX = x
            return false
        }
        let delta = x - anchor
        guard abs(delta) >= 22 else { return false }

        let dir = delta > 0 ? 1 : -1
        anchorX = x
        if lastDirection != 0 && dir != lastDirection {
            reversalTimestamps.append(timestamp)
            reversalTimestamps = reversalTimestamps.filter { timestamp - $0 <= 0.55 }
            if reversalTimestamps.count >= 3 {
                reset()
                return true
            }
        }
        lastDirection = dir
        return false
    }
}

/// Dropover / Yoink-style floating temporary file shelf for drag-and-drop workflows.
@MainActor
public final class DropShelfManager: ObservableObject, SkyModule {
    public static let shared = DropShelfManager()
    public let moduleID = "drop_shelf"

    @Published public var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "skymymac_dropshelf_enabled")
            syncMonitors()
        }
    }

    @Published public var autoRemoveOnDragOut: Bool {
        didSet {
            UserDefaults.standard.set(autoRemoveOnDragOut, forKey: "skymymac_dropshelf_autoremove")
        }
    }

    @Published public private(set) var items: [DropShelfItem] = []
    @Published public private(set) var isVisible: Bool = false

    private var panel: NSPanel?
    private var globalDragMonitor: Any?
    private var globalUpMonitor: Any?
    private var shakeDetector = DragShakeDetector()
    private var activeDragChangeCount: Int = -1
    private var activeDragHasFiles: Bool = false

    private init() {
        if UserDefaults.standard.object(forKey: "skymymac_dropshelf_enabled") != nil {
            self.isEnabled = UserDefaults.standard.bool(forKey: "skymymac_dropshelf_enabled")
        } else {
            self.isEnabled = true
        }
        self.autoRemoveOnDragOut = UserDefaults.standard.bool(forKey: "skymymac_dropshelf_autoremove")
    }

    public func start() {
        syncMonitors()
    }

    public func stop() {
        removeMonitors()
        hideShelf()
    }

    private func syncMonitors() {
        removeMonitors()
        guard isEnabled else { return }

        globalDragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleMouseDragged(event)
            }
        }
        globalUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.shakeDetector.reset()
            }
        }
    }

    private func removeMonitors() {
        if let globalDragMonitor { NSEvent.removeMonitor(globalDragMonitor); self.globalDragMonitor = nil }
        if let globalUpMonitor { NSEvent.removeMonitor(globalUpMonitor); self.globalUpMonitor = nil }
    }

    private func handleMouseDragged(_ event: NSEvent) {
        let dragPB = NSPasteboard(name: .drag)
        let currentCC = dragPB.changeCount
        if currentCC != activeDragChangeCount {
            activeDragChangeCount = currentCC
            activeDragHasFiles = dragPB.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            shakeDetector.reset()
        }
        guard activeDragHasFiles, !isVisible else { return }
        let loc = NSEvent.mouseLocation
        if shakeDetector.record(x: loc.x, timestamp: ProcessInfo.processInfo.systemUptime) {
            showShelf(near: loc)
        }
    }

    public func toggleShelf() {
        if isVisible {
            hideShelf()
        } else {
            showShelf(near: NSEvent.mouseLocation)
        }
    }

    public func showShelf(near point: NSPoint? = nil) {
        if panel == nil {
            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 290, height: 260),
                styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView, .resizable],
                backing: .buffered,
                defer: false
            )
            p.isFloatingPanel = true
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.titleVisibility = .hidden
            p.titlebarAppearsTransparent = true
            p.isMovableByWindowBackground = true
            p.hidesOnDeactivate = false
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true
            p.contentViewController = NSHostingController(rootView: DropShelfPanelView(manager: self))
            panel = p
        }

        if let p = panel, !isVisible {
            let screen = NSScreen.screens.first(where: { NSMouseInRect(point ?? NSEvent.mouseLocation, $0.frame, false) }) ?? NSScreen.main
            let visible = screen?.visibleFrame ?? NSRect(x: 100, y: 100, width: 1200, height: 800)
            let anchor = point ?? NSPoint(x: visible.maxX - 310, y: visible.midY)
            let clampedX = min(max(visible.minX + 12, anchor.x - 145), visible.maxX - 302)
            let clampedY = min(max(visible.minY + 12, anchor.y - 130), visible.maxY - 272)
            p.setFrameOrigin(NSPoint(x: clampedX, y: clampedY))
        }

        panel?.orderFrontRegardless()
        isVisible = true
    }

    public func hideShelf() {
        panel?.orderOut(nil)
        isVisible = false
    }

    public func addFiles(_ urls: [URL], showPanel: Bool = false) {
        var existing = Set(items.map(\.id))
        for u in urls where u.isFileURL && FileManager.default.fileExists(atPath: u.path) {
            let item = DropShelfItem(url: u)
            if !existing.contains(item.id) {
                items.append(item)
                existing.insert(item.id)
            }
        }
        if showPanel {
            showShelf()
        }
    }

    public func removeItem(_ id: String) {
        items.removeAll { $0.id == id }
    }

    public func clearAll() {
        items.removeAll()
    }

    public func handleDragSessionCompleted(urls: [URL]) {
        guard autoRemoveOnDragOut else { return }
        let draggedPaths = Set(urls.map { $0.standardizedFileURL.path })
        items.removeAll { draggedPaths.contains($0.id) }
    }
}

// MARK: - Multi-File AppKit Drag Source View

private struct MultiFileDragPill: NSViewRepresentable {
    let urls: [URL]
    let label: String
    let isCompact: Bool
    let onCompleted: ([URL]) -> Void

    func makeNSView(context: Context) -> MultiFileDragSourceNSView {
        let v = MultiFileDragSourceNSView()
        v.urls = urls
        v.label = label
        v.isCompact = isCompact
        v.onCompleted = onCompleted
        return v
    }

    func updateNSView(_ nsView: MultiFileDragSourceNSView, context: Context) {
        nsView.urls = urls
        nsView.label = label
        nsView.isCompact = isCompact
        nsView.onCompleted = onCompleted
        nsView.needsDisplay = true
    }
}

private final class MultiFileDragSourceNSView: NSView, NSDraggingSource {
    var urls: [URL] = []
    var label: String = ""
    var isCompact: Bool = false
    var onCompleted: (([URL]) -> Void)?

    override var mouseDownCanMoveWindow: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let bg = isCompact
            ? NSColor.labelColor.withAlphaComponent(0.08)
            : NSColor.controlAccentColor.withAlphaComponent(0.20)
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
        bg.setFill()
        path.fill()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: isCompact ? 10 : 11, weight: .semibold),
            .foregroundColor: isCompact ? NSColor.labelColor : NSColor.controlAccentColor
        ]
        let str = NSAttributedString(string: label, attributes: attrs)
        let sz = str.size()
        let pt = NSPoint(x: (bounds.width - sz.width) / 2, y: (bounds.height - sz.height) / 2)
        str.draw(at: pt)
    }

    override func mouseDown(with event: NSEvent) {
        guard !urls.isEmpty else { return }
        let dragItems: [NSDraggingItem] = urls.compactMap { url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 32, height: 32)
            item.setDraggingFrame(NSRect(x: 0, y: 0, width: 32, height: 32), contents: icon)
            return item
        }
        guard !dragItems.isEmpty else { return }
        beginDraggingSession(with: dragItems, event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .move, .link]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        if operation != [] {
            let dropped = urls
            Task { @MainActor [weak self] in
                self?.onCompleted?(dropped)
            }
        }
    }
}

// MARK: - Floating Drop Shelf SwiftUI View

private struct DropShelfPanelView: View {
    @ObservedObject var manager: DropShelfManager
    @State private var isDropTargeted = false

    var body: some View {
        VStack(spacing: 8) {
            // Header
            HStack(spacing: 6) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .foregroundColor(Tone.accent)
                    .font(.system(size: 13, weight: .semibold))
                Text(tr("Khay Tệp Tạm (\(manager.items.count))", "Drop Shelf (\(manager.items.count))"))
                    .font(.system(size: 12, weight: .bold))
                Spacer()
                if !manager.items.isEmpty {
                    Button(action: { manager.clearAll() }) {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundColor(Tone.muted)
                    }
                    .buttonStyle(.plain)
                    .help(tr("Xóa sạch khay", "Clear shelf"))
                }
                Button(action: { manager.hideShelf() }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundColor(Tone.muted)
                }
                .buttonStyle(.plain)
            }

            if manager.items.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "plus.viewfinder")
                        .font(.system(size: 28))
                        .foregroundColor(isDropTargeted ? Tone.accent : Tone.muted)
                    Text(tr("Thả nhiều tệp / thư mục vào đây\nđể gom & kéo sang ứng dụng khác...", "Drop files or folders here\nto collect and drag anywhere"))
                        .font(.system(size: 11))
                        .multilineTextAlignment(.center)
                        .foregroundColor(Tone.muted)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .foregroundColor(isDropTargeted ? Tone.accent : Color.primary.opacity(0.16))
                )
            } else {
                // Drag All bar
                MultiFileDragPill(
                    urls: manager.items.map(\.url),
                    label: tr("✋ Giữ & kéo tất cả (\(manager.items.count) mục)", "✋ Drag All (\(manager.items.count) items)"),
                    isCompact: false,
                    onCompleted: { manager.handleDragSessionCompleted(urls: $0) }
                )
                .frame(height: 28)

                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(manager.items) { item in
                            HStack(spacing: 6) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                                    .resizable()
                                    .frame(width: 20, height: 20)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.name)
                                        .font(.system(size: 11, weight: .medium))
                                        .lineLimit(1)
                                    Text(item.isDirectory ? tr("Thư mục", "Folder") : ByteCountFormatter.string(fromByteCount: item.sizeBytes, countStyle: .file))
                                        .font(.system(size: 9, design: .monospaced))
                                        .foregroundColor(Tone.muted)
                                }
                                Spacer()
                                MultiFileDragPill(
                                    urls: [item.url],
                                    label: tr("Kéo", "Drag"),
                                    isCompact: true,
                                    onCompleted: { manager.handleDragSessionCompleted(urls: $0) }
                                )
                                .frame(width: 38, height: 20)

                                Button(action: { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }) {
                                    Image(systemName: "magnifyingglass")
                                        .font(.system(size: 10))
                                        .foregroundColor(Tone.muted)
                                }
                                .buttonStyle(.plain)

                                Button(action: { manager.removeItem(item.id) }) {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundColor(Tone.muted)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(
            VisualEffectBlur()
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(isDropTargeted ? Tone.accent : Color.primary.opacity(0.15), lineWidth: isDropTargeted ? 2 : 1)
                )
        )
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in
                        manager.addFiles([url], showPanel: false)
                    }
                }
            }
            return true
        }
    }
}

private struct VisualEffectBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
