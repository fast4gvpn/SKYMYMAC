import Foundation
import AppKit
import Vision
import CoreML
import Combine

/// Instant Vietnamese & English Screen OCR powered by Apple Silicon Neural Engine (`Vision.framework`).
@MainActor
public final class ScreenOCRManager: ObservableObject, SkyModule {
    public static let shared = ScreenOCRManager()
    public let moduleID = "screen_ocr"

    @Published public private(set) var isRecognizing: Bool = false
    @Published public private(set) var lastStatusMessage: String?
    private var isCapturing: Bool = false

    private init() {}

    public func start() {}
    public func stop() {}

    /// Interactive area selection -> Vision OCR (`vi-VN` + `en-US`) -> Copy text to Clipboard (`⌘⇧O`).
    public func captureInteractiveAndRecognize() {
        captureInteractive(translateAfter: false)
    }

    /// Interactive area selection -> Vision OCR (multi-language) -> Translate to Vietnamese -> Show on SkyIsland & Copy.
    public func captureInteractiveAndTranslate() {
        captureInteractive(translateAfter: true)
    }

    private func captureInteractive(translateAfter: Bool) {
        guard !isRecognizing && !isCapturing else { return }
        isCapturing = true
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("skymymac-ocr-\(UUID().uuidString).png")

        DispatchQueue.global(qos: .userInitiated).async {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            task.arguments = ["-i", "-x", tempURL.path]
            do {
                try task.run()
                task.waitUntilExit()
            } catch {
                Task { @MainActor in
                    self.isCapturing = false
                    self.lastStatusMessage = tr("Không thể gọi công cụ chụp vùng chọn.", "Failed to start region capture.")
                }
                return
            }

            guard task.terminationStatus == 0,
                  FileManager.default.fileExists(atPath: tempURL.path) else {
                try? FileManager.default.removeItem(at: tempURL)
                Task { @MainActor in self.isCapturing = false }
                return
            }

            Task { @MainActor in
                self.isCapturing = false
                self.recognizeImageFile(at: tempURL, deleteAfterwards: true, translateAfter: translateAfter)
            }
        }
    }

    /// Runs OCR on an image currently in Clipboard.
    public func recognizeFromClipboard() {
        let pb = NSPasteboard.general
        guard let data = pb.data(forType: .tiff) ?? pb.data(forType: .png),
              let image = NSImage(data: data),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            let msg = tr("Clipboard hiện chưa có hình ảnh để bóc chữ.", "No image found in Clipboard.")
            lastStatusMessage = msg
            HUDToastManager.shared.show(icon: "doc.text.viewfinder", title: msg, tint: Tone.warn)
            return
        }
        runRecognition(on: cgImage)
    }

    /// Runs OCR on any local image file (e.g. from Finder MouseBoost right-click).
    public func recognizeImageFile(at url: URL, deleteAfterwards: Bool = false, translateAfter: Bool = false) {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            if deleteAfterwards { try? FileManager.default.removeItem(at: url) }
            let msg = tr("Không thể đọc tệp ảnh để OCR.", "Could not load image for OCR.")
            lastStatusMessage = msg
            HUDToastManager.shared.show(icon: "exclamationmark.triangle.fill", title: msg, tint: Tone.bad)
            return
        }
        runRecognition(on: cgImage, translateAfter: translateAfter) {
            if deleteAfterwards {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    private func runRecognition(on cgImage: CGImage, translateAfter: Bool = false, cleanup: (@Sendable () -> Void)? = nil) {
        isRecognizing = true
        lastStatusMessage = translateAfter
            ? tr("Đang quét & dịch văn bản từ ảnh...", "Scanning & translating text...")
            : tr("Đang nhận diện văn bản (Tiếng Việt / Anh)...", "Recognizing text (VI / EN)...")

        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try Self.recognizeText(in: cgImage) }
            cleanup?()
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isRecognizing = false
                switch result {
                case .success(let text):
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty {
                        let msg = tr("Không tìm thấy văn bản trong vùng đã chọn.", "No text detected in selected area.")
                        self.lastStatusMessage = msg
                        HUDToastManager.shared.show(icon: "text.viewfinder", title: msg, tint: Tone.warn)
                    } else if translateAfter {
                        if let trans = await QuickTranslateManager.shared.translate(trimmed, preferredTarget: "vi") {
                            let pb = NSPasteboard.general
                            pb.clearContents()
                            pb.setString(trans.translatedText, forType: .string)
                            self.lastStatusMessage = tr("Đã dịch & chép bản dịch!", "Translated & copied!")
                            DynamicIslandManager.shared.showTranslationResult(trans)
                            HUDToastManager.shared.show(
                                icon: "character.bubble.fill",
                                title: tr("Đã quét & dịch sang Tiếng Việt", "OCR Translated"),
                                subtitle: String(trans.translatedText.prefix(48)),
                                tint: Tone.good
                            )
                        } else {
                            // Preserve OCR result in clipboard even when translation API fails
                            let pb = NSPasteboard.general
                            pb.clearContents()
                            pb.setString(trimmed, forType: .string)
                            let msg = tr("Không kết nối được dịch — đã chép văn bản gốc OCR vào Clipboard.", "Translation offline — copied raw OCR text to Clipboard.")
                            self.lastStatusMessage = msg
                            HUDToastManager.shared.show(icon: "exclamationmark.triangle.fill", title: msg, tint: Tone.warn)
                        }
                    } else {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.setString(trimmed, forType: .string)
                        let lineCount = trimmed.components(separatedBy: .newlines).count
                        let msg = tr("Đã bóc & chép \(lineCount) dòng văn bản!", "Copied \(lineCount) line(s) via OCR!")
                        self.lastStatusMessage = msg
                        let preview = String(trimmed.replacingOccurrences(of: "\n", with: " ").prefix(42))
                        HUDToastManager.shared.show(
                            icon: "text.viewfinder",
                            title: msg,
                            subtitle: preview,
                            tint: Tone.good
                        )
                    }
                case .failure(let error):
                    let msg = tr("Lỗi OCR: ", "OCR Error: ") + error.localizedDescription
                    self.lastStatusMessage = msg
                    HUDToastManager.shared.show(icon: "xmark.octagon.fill", title: msg, tint: Tone.bad)
                }
            }
        }
    }

    /// Pure Vision OCR pipeline (unit-testable on CGImage, with CPU fallback when GPU/ANE IOSurface is unavailable).
    public nonisolated static func recognizeText(in cgImage: CGImage) throws -> String {
        func runPass(cpuOnly: Bool, level: VNRequestTextRecognitionLevel) throws -> [VNRecognizedTextObservation] {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = level
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            request.recognitionLanguages = ["vi-VN", "en-US", "zh-Hans", "ja-JP", "ko-KR"]
            if cpuOnly, let cpuDev = MLComputeDevice.allComputeDevices.first(where: {
                if case .cpu = $0 { return true }
                return false
            }) {
                request.setComputeDevice(cpuDev, for: .main)
            }
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try handler.perform([request])
            return request.results ?? []
        }

        let observations: [VNRecognizedTextObservation]
        do {
            observations = try runPass(cpuOnly: false, level: .accurate)
        } catch {
            if let fallback = try? runPass(cpuOnly: true, level: .accurate) {
                observations = fallback
            } else {
                observations = try runPass(cpuOnly: true, level: .fast)
            }
        }

        let lines: [String] = observations.compactMap { obs in
            obs.topCandidates(1).first?.string
        }
        return lines.joined(separator: "\n")
    }
}
