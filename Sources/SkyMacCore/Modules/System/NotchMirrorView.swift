import SwiftUI
import AppKit
@preconcurrency import AVFoundation

/// Live horizontally-mirrored webcam preview for Dynamic Island (Notch Mirror).
/// Automatically acquires the camera on appear and shuts down the hardware immediately on disappear.
struct NotchMirrorCameraView: NSViewRepresentable {
    func makeNSView(context: Context) -> MirrorPreviewContainerView {
        let view = MirrorPreviewContainerView()
        view.startCameraIfAuthorized()
        return view
    }

    func updateNSView(_ nsView: MirrorPreviewContainerView, context: Context) {}

    static func dismantleNSView(_ nsView: MirrorPreviewContainerView, coordinator: ()) {
        nsView.stopCamera()
    }
}

final class MirrorPreviewContainerView: NSView {
    private var session: AVCaptureSession?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private let statusLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        statusLabel.textColor = .white
        statusLabel.font = .systemFont(ofSize: 11, weight: .medium)
        statusLabel.alignment = .center
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(statusLabel)
        NSLayoutConstraint.activate([
            statusLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            statusLabel.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        previewLayer?.frame = bounds
    }

    func startCameraIfAuthorized() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            setupSession()
        case .notDetermined:
            statusLabel.stringValue = "Đang xin quyền Camera..."
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.setupSession()
                    } else {
                        self?.statusLabel.stringValue = "Chưa cấp quyền Camera trong Cài đặt"
                    }
                }
            }
        default:
            statusLabel.stringValue = "Hãy cấp quyền Camera cho SkyMyMac trong Cài đặt hệ thống"
        }
    }

    private func setupSession() {
        guard session == nil else { return }
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else {
            statusLabel.stringValue = "Không tìm thấy Camera"
            return
        }

        let cap = AVCaptureSession()
        cap.sessionPreset = .medium
        if cap.canAddInput(input) { cap.addInput(input) }

        let pLayer = AVCaptureVideoPreviewLayer(session: cap)
        pLayer.videoGravity = .resizeAspectFill
        pLayer.frame = bounds
        if let conn = pLayer.connection, conn.isVideoMirroringSupported {
            conn.automaticallyAdjustsVideoMirroring = false
            conn.isVideoMirrored = true
        }
        layer?.addSublayer(pLayer)
        self.previewLayer = pLayer
        self.session = cap
        statusLabel.stringValue = ""

        DispatchQueue.global(qos: .userInitiated).async {
            cap.startRunning()
        }
    }

    func stopCamera() {
        let cap = session
        session = nil
        previewLayer?.removeFromSuperlayer()
        previewLayer = nil
        if let cap {
            DispatchQueue.global(qos: .userInitiated).async {
                if cap.isRunning { cap.stopRunning() }
            }
        }
    }
}
