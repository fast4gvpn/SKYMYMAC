import Foundation
import AppKit
import SwiftUI
import ScreenCaptureKit
import AVFoundation
import CoreMedia
import CoreVideo
import Combine

/// Lightweight Apple Silicon H.264 `.MP4` Screen & Region Recorder (`ScreenCaptureKit` + `AVAssetWriter`).
@MainActor
public final class ScreenRecorderManager: ObservableObject, SkyModule {
    public static let shared = ScreenRecorderManager()
    public let moduleID = "screen_recorder"

    @Published public private(set) var isRecording: Bool = false
    @Published public private(set) var isSelectingRegion: Bool = false
    @Published public private(set) var elapsedSeconds: Int = 0
    @Published public var fps: Int {
        didSet {
            UserDefaults.standard.set(fps, forKey: "skymymac_recorder_fps")
        }
    }
    @Published public var showCursor: Bool {
        didSet {
            UserDefaults.standard.set(showCursor, forKey: "skymymac_recorder_cursor")
        }
    }
    @Published public private(set) var lastSavedURL: URL?
    @Published public private(set) var statusMessage: String?

    private var stream: SCStream?
    private var writer: MP4StreamWriter?
    private var timer: Timer?
    private var pillPanel: NSPanel?
    private var selectionWindow: RegionSelectionWindow?

    public var formattedDuration: String {
        let m = elapsedSeconds / 60
        let s = elapsedSeconds % 60
        return String(format: "%02d:%02d", m, s)
    }

    private init() {
        let savedFPS = UserDefaults.standard.integer(forKey: "skymymac_recorder_fps")
        self.fps = (savedFPS == 60 || savedFPS == 30) ? savedFPS : 30
        if UserDefaults.standard.object(forKey: "skymymac_recorder_cursor") != nil {
            self.showCursor = UserDefaults.standard.bool(forKey: "skymymac_recorder_cursor")
        } else {
            self.showCursor = true
        }
    }

    public func start() {}

    public func stop() {
        cancelRegionSelection()
        if isRecording {
            stopRecording(waitForCompletion: true)
        }
    }

    /// Shortcut `⌘⇧R`: toggles stop if currently recording, otherwise opens interactive region/fullscreen selector.
    public func toggleRecordingShortcut() {
        if isRecording {
            stopRecording()
        } else if isSelectingRegion {
            cancelRegionSelection()
        } else {
            startInteractiveRegionRecording()
        }
    }

    public func startFullScreenRecording() {
        guard !isRecording else {
            stopRecording()
            return
        }
        cancelRegionSelection()
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        guard let screen else { return }
        Task { @MainActor in
            await beginCapture(on: screen, cropRectTopLeftPoints: nil)
        }
    }

    public func startInteractiveRegionRecording() {
        guard !isRecording else {
            stopRecording()
            return
        }
        cancelRegionSelection()
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        guard let screen else { return }

        isSelectingRegion = true
        let win = RegionSelectionWindow(
            screen: screen,
            onSelectRegion: { [weak self] topLeftRect in
                guard let self else { return }
                self.cancelRegionSelection()
                Task { @MainActor in
                    await self.beginCapture(on: screen, cropRectTopLeftPoints: topLeftRect)
                }
            },
            onSelectFullScreen: { [weak self] in
                guard let self else { return }
                self.cancelRegionSelection()
                Task { @MainActor in
                    await self.beginCapture(on: screen, cropRectTopLeftPoints: nil)
                }
            },
            onCancel: { [weak self] in
                self?.cancelRegionSelection()
            }
        )
        selectionWindow = win
        win.present()
    }

    public func cancelRegionSelection() {
        selectionWindow?.dismiss()
        selectionWindow = nil
        isSelectingRegion = false
    }

    private func beginCapture(on screen: NSScreen, cropRectTopLeftPoints: CGRect?) async {
        guard let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else {
            return
        }

        // Ensure floating stop pill exists before querying SCShareableContent so we can exclude its window ID!
        showControlPill(on: screen)
        let pillWindowNumber = UInt32(max(0, pillPanel?.windowNumber ?? 0))

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let scDisplay = content.displays.first(where: { $0.displayID == screenNumber }) ?? content.displays.first else {
                hideControlPill()
                let msg = tr("Không tìm thấy màn hình để ghi hình.", "No display available for recording.")
                statusMessage = msg
                HUDToastManager.shared.show(icon: "video.slash.fill", title: msg, tint: Tone.bad)
                return
            }

            let excludedWindows = content.windows.filter { $0.windowID == pillWindowNumber }
            let filter = SCContentFilter(display: scDisplay, excludingWindows: excludedWindows)

            let scale = screen.backingScaleFactor
            let config = SCStreamConfiguration()
            config.showsCursor = showCursor
            config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
            config.queueDepth = 6
            config.pixelFormat = kCVPixelFormatType_32BGRA

            let rawPixelW: Int
            let rawPixelH: Int
            if let crop = cropRectTopLeftPoints, crop.width >= 32, crop.height >= 32 {
                let bounded = crop.intersection(CGRect(x: 0, y: 0, width: CGFloat(scDisplay.width), height: CGFloat(scDisplay.height)))
                config.sourceRect = bounded
                rawPixelW = Int((bounded.width * scale).rounded())
                rawPixelH = Int((bounded.height * scale).rounded())
            } else {
                rawPixelW = Int((CGFloat(scDisplay.width) * scale).rounded())
                rawPixelH = Int((CGFloat(scDisplay.height) * scale).rounded())
            }

            // VideoToolbox H.264 requires even dimensions (capped at 3840x2160 for ultra-compact MP4)
            let clampedScale = min(1.0, 3840.0 / Double(max(1, max(rawPixelW, rawPixelH))))
            let evenW = Self.makeEvenDimension(Int((Double(rawPixelW) * clampedScale).rounded()))
            let evenH = Self.makeEvenDimension(Int((Double(rawPixelH) * clampedScale).rounded()))
            config.width = evenW
            config.height = evenH

            let outURL = Self.makeDesktopOutputURL()
            let mp4Writer = try MP4StreamWriter(outputURL: outURL, width: evenW, height: evenH, fps: fps) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.isRecording else { return }
                    self.stopRecording()
                }
            }
            let scStream = SCStream(filter: filter, configuration: config, delegate: mp4Writer)
            do {
                try scStream.addStreamOutput(mp4Writer, type: .screen, sampleHandlerQueue: mp4Writer.writerQueue)
                try await scStream.startCapture()
            } catch {
                mp4Writer.cancelAndCleanup()
                throw error
            }

            self.writer = mp4Writer
            self.stream = scStream
            self.elapsedSeconds = 0
            self.isRecording = true
            self.statusMessage = tr("Đang quay màn hình (.MP4)...", "Recording screen (.MP4)...")

            let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.elapsedSeconds += 1
                }
            }
            RunLoop.main.add(t, forMode: .common)
            self.timer = t
        } catch {
            hideControlPill()
            let msg = tr("Cần cấp quyền Ghi màn hình (Screen Recording) cho SkyMyMac.", "Please grant Screen Recording permission to SkyMyMac.")
            statusMessage = msg
            HUDToastManager.shared.show(icon: "video.badge.waveform.fill", title: msg, tint: Tone.warn, duration: 2.2)
            PermissionsManager.shared.openSettings(urlString: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        }
    }

    public func stopRecording(waitForCompletion: Bool = false) {
        guard isRecording else { return }
        isRecording = false
        timer?.invalidate()
        timer = nil
        hideControlPill()

        let activeStream = stream
        let activeWriter = writer
        stream = nil
        writer = nil

        if waitForCompletion {
            let sem = DispatchSemaphore(value: 0)
            Task.detached {
                if let activeStream {
                    try? await activeStream.stopCapture()
                }
                if let activeWriter {
                    _ = await activeWriter.finish()
                }
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + 2.5)
            return
        }

        Task {
            if let activeStream {
                try? await activeStream.stopCapture()
            }
            guard let activeWriter else { return }
            let savedURL = await activeWriter.finish()
            await MainActor.run {
                if let savedURL, FileManager.default.fileExists(atPath: savedURL.path) {
                    self.lastSavedURL = savedURL
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.writeObjects([savedURL as NSURL])
                    let sizeBytes = (try? FileManager.default.attributesOfItem(atPath: savedURL.path)[.size] as? Int64) ?? 0
                    let sizeStr = SystemCleanerManager.formatBytes(sizeBytes)
                    let msg = tr("Đã lưu MP4 (\(sizeStr)) & chép vào Clipboard!", "Saved MP4 (\(sizeStr)) & copied to Clipboard!")
                    self.statusMessage = msg
                    HUDToastManager.shared.show(
                        icon: "checkmark.rectangle.stack.fill",
                        title: msg,
                        subtitle: savedURL.lastPathComponent,
                        tint: Tone.good,
                        duration: 1.8
                    )
                    NSWorkspace.shared.activateFileViewerSelecting([savedURL])
                } else {
                    let msg = tr("Đã huỷ bản ghi (chưa có khung hình).", "Recording cancelled (no frames captured).")
                    self.statusMessage = msg
                }
            }
        }
    }

    public nonisolated static func makeEvenDimension(_ value: Int) -> Int {
        let clamped = max(64, value)
        return (clamped / 2) * 2
    }

    private nonisolated static func makeDesktopOutputURL() -> URL {
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd-HHmmss"
        let stamp = df.string(from: Date())
        return desktop.appendingPathComponent("SkyMyMac-Record-\(stamp).mp4")
    }

    // MARK: - Floating Stop Control Pill

    private func showControlPill(on screen: NSScreen) {
        let width: CGFloat = 196
        let height: CGFloat = 36
        if pillPanel == nil {
            let p = NonKeyRecorderPillPanel(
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
            p.isMovableByWindowBackground = true

            let hosting = NSHostingController(rootView: RecorderControlPillView(manager: self))
            hosting.sizingOptions = []
            p.contentViewController = hosting
            pillPanel = p
        }

        guard let panel = pillPanel else { return }
        panel.setContentSize(NSSize(width: width, height: height))
        let vf = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: vf.maxX - width - 20, y: vf.maxY - height - 14))
        panel.orderFrontRegardless()
    }

    private func hideControlPill() {
        pillPanel?.orderOut(nil)
    }
}

private final class NonKeyRecorderPillPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct RecorderControlPillView: View {
    @ObservedObject var manager: ScreenRecorderManager
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Color.red)
                .frame(width: 9, height: 9)
                .opacity(pulse ? 0.35 : 1.0)
                .onAppear {
                    withAnimation(.easeInOut(duration: 0.75).repeatForever(autoreverses: true)) {
                        pulse = true
                    }
                }

            Text(manager.formattedDuration)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(.primary)

            Spacer(minLength: 2)

            Button(action: {
                manager.stopRecording()
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 9, weight: .bold))
                    Text(tr("Lưu MP4", "Save MP4"))
                        .font(.system(size: 11, weight: .semibold))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.red))
                .foregroundColor(.white)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .frame(width: 196, height: 36)
        .background(.ultraThickMaterial)
        .clipShape(Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .stroke(Color.red.opacity(0.45), lineWidth: 1)
        )
    }
}

// MARK: - Interactive Region Selection Overlay

@MainActor
private final class RegionSelectionWindow: NSPanel {
    private var keyMonitor: Any?
    private let onCancelCallback: () -> Void

    override var canBecomeKey: Bool { true }

    init(
        screen: NSScreen,
        onSelectRegion: @escaping (CGRect) -> Void,
        onSelectFullScreen: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.onCancelCallback = onCancel
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.level = .screenSaver
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let view = RegionSelectionOverlayView(
            onSelectRegion: onSelectRegion,
            onSelectFullScreen: onSelectFullScreen,
            onCancel: onCancel
        )
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = []
        self.contentViewController = hosting
        self.setFrame(screen.frame, display: true)
    }

    func present() {
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        NSCursor.crosshair.push()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Esc
                self?.onCancelCallback()
                return nil
            }
            return event
        }
    }

    func dismiss() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        NSCursor.pop()
        orderOut(nil)
    }
}

private struct RegionSelectionOverlayView: View {
    let onSelectRegion: (CGRect) -> Void
    let onSelectFullScreen: () -> Void
    let onCancel: () -> Void

    @State private var dragStart: CGPoint?
    @State private var dragCurrent: CGPoint?

    private var selectionRect: CGRect? {
        guard let s = dragStart, let c = dragCurrent else { return nil }
        return CGRect(
            x: min(s.x, c.x),
            y: min(s.y, c.y),
            width: abs(c.x - s.x),
            height: abs(c.y - s.y)
        )
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                Color.black.opacity(0.28)
                    .ignoresSafeArea()

                if let rect = selectionRect {
                    Rectangle()
                        .fill(Color.white.opacity(0.08))
                        .frame(width: rect.width, height: rect.height)
                        .overlay(
                            Rectangle()
                                .stroke(Tone.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 3]))
                        )
                        .overlay(alignment: .bottomTrailing) {
                            Text("\(Int(rect.width)) × \(Int(rect.height))")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.black.opacity(0.75)))
                                .foregroundColor(.white)
                                .offset(x: -6, y: -6)
                        }
                        .position(x: rect.midX, y: rect.midY)
                }

                // Top helper toolbar
                HStack(spacing: 10) {
                    Image(systemName: "record.circle.fill")
                        .foregroundColor(.red)
                    Text(tr("Kéo chuột chọn vùng để quay .MP4", "Drag to select area to record .MP4"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)

                    Button(action: onSelectFullScreen) {
                        Text(tr("Quay toàn màn hình", "Record Full Screen"))
                            .font(.system(size: 11, weight: .bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Tone.accent))
                            .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)

                    Button(action: onCancel) {
                        Text("Esc")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.white.opacity(0.18)))
                            .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Capsule().fill(Color.black.opacity(0.78)))
                .padding(.top, 44)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .local)
                    .onChanged { val in
                        if dragStart == nil { dragStart = val.startLocation }
                        dragCurrent = val.location
                    }
                    .onEnded { val in
                        let rect = CGRect(
                            x: min(val.startLocation.x, val.location.x),
                            y: min(val.startLocation.y, val.location.y),
                            width: abs(val.location.x - val.startLocation.x),
                            height: abs(val.location.y - val.startLocation.y)
                        )
                        dragStart = nil
                        dragCurrent = nil
                        if rect.width >= 48 && rect.height >= 48 {
                            onSelectRegion(rect)
                        }
                    }
            )
        }
    }
}

// MARK: - Hardware H.264 MP4 Stream Writer

private final class MP4StreamWriter: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let outputURL: URL
    let writerQueue = DispatchQueue(label: "com.opensource.skymymac.mp4writer", qos: .userInitiated)
    private let assetWriter: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let onUnexpectedStop: (@Sendable (Error) -> Void)?
    private var hasStartedSession = false
    private var isFinished = false

    init(
        outputURL: URL,
        width: Int,
        height: Int,
        fps: Int,
        onUnexpectedStop: (@Sendable (Error) -> Void)? = nil
    ) throws {
        self.outputURL = outputURL
        self.onUnexpectedStop = onUnexpectedStop
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try? FileManager.default.removeItem(at: outputURL)
        }
        self.assetWriter = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)

        // ~4.5 Mbps for 1080p30 — sharp text & UI while keeping 1-minute clips tiny (~20-30 MB)
        let targetBitrate = max(1_800_000, min(10_000_000, width * height * (fps == 60 ? 3 : 2)))
        let compressionProps: [String: Any] = [
            AVVideoAverageBitRateKey: targetBitrate,
            AVVideoExpectedSourceFrameRateKey: fps,
            AVVideoMaxKeyFrameIntervalKey: fps * 2,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
        ]
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: compressionProps
        ]

        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = true
        guard assetWriter.canAdd(input) else {
            throw NSError(domain: "SkyMyMacRecorder", code: 10, userInfo: [NSLocalizedDescriptionKey: "Cannot add H.264 input"])
        }
        assetWriter.add(input)
        self.videoInput = input
        super.init()
        guard assetWriter.startWriting() else {
            throw assetWriter.error ?? NSError(domain: "SkyMyMacRecorder", code: 11)
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of outputType: SCStreamOutputType) {
        guard outputType == .screen, !isFinished else { return }
        guard CMSampleBufferDataIsReady(sampleBuffer) else { return }

        // Only append complete video frames containing an image buffer
        guard CMSampleBufferGetImageBuffer(sampleBuffer) != nil else { return }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
           let statusRaw = attachments.first?[.status] as? Int,
           let status = SCFrameStatus(rawValue: statusRaw),
           status != .complete {
            return
        }

        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if !hasStartedSession {
            assetWriter.startSession(atSourceTime: pts)
            hasStartedSession = true
        }

        if videoInput.isReadyForMoreMediaData {
            videoInput.append(sampleBuffer)
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onUnexpectedStop?(error)
    }

    func cancelAndCleanup() {
        writerQueue.sync {
            guard !isFinished else { return }
            isFinished = true
            assetWriter.cancelWriting()
            try? FileManager.default.removeItem(at: outputURL)
        }
    }

    func finish() async -> URL? {
        await withCheckedContinuation { continuation in
            writerQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(returning: nil)
                    return
                }
                if self.isFinished {
                    continuation.resume(returning: (self.hasStartedSession && self.assetWriter.status == .completed) ? self.outputURL : nil)
                    return
                }
                self.isFinished = true
                guard self.hasStartedSession else {
                    self.assetWriter.cancelWriting()
                    try? FileManager.default.removeItem(at: self.outputURL)
                    continuation.resume(returning: nil)
                    return
                }
                self.videoInput.markAsFinished()
                let url = self.outputURL
                self.assetWriter.finishWriting { [weak self] in
                    let completed = (self?.assetWriter.status == .completed)
                    if completed {
                        continuation.resume(returning: url)
                    } else {
                        try? FileManager.default.removeItem(at: url)
                        continuation.resume(returning: nil)
                    }
                }
            }
        }
    }
}
