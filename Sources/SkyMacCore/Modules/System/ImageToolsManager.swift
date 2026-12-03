import Foundation
import AppKit
import ImageIO
import UniformTypeIdentifiers
import Combine

public enum ImageBatchOperation: Sendable {
    case toJPEG(quality: Double)
    case toPNG
    case compress(quality: Double)
    case resizeMax(pixels: Int, quality: Double)
}

public struct ImageBatchSummary: Sendable {
    public let processedCount: Int
    public let totalBeforeBytes: Int64
    public let totalAfterBytes: Int64
    public let outputURLs: [URL]

    public var savedPercentage: Int {
        guard totalBeforeBytes > 0, totalAfterBytes < totalBeforeBytes else { return 0 }
        return Int((Double(totalBeforeBytes - totalAfterBytes) / Double(totalBeforeBytes) * 100.0).rounded())
    }
}

/// Hardware-accelerated Image Converter, Compressor & Resizer (`ImageIO` — `.heic/.webp/.png/.tiff` -> `.jpg/.png`).
@MainActor
public final class ImageToolsManager: ObservableObject, SkyModule {
    public static let shared = ImageToolsManager()
    public let moduleID = "image_tools"

    public nonisolated static let supportedExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "webp", "tif", "tiff", "bmp", "gif"
    ]

    @Published public private(set) var isProcessing: Bool = false
    @Published public private(set) var lastSummaryText: String?

    private init() {}

    public func start() {}
    public func stop() {}

    public nonisolated static func filterImageURLs(_ urls: [URL]) -> [URL] {
        urls.filter { supportedExtensions.contains($0.pathExtension.lowercased()) }
    }

    public func pickAndProcessImages(operation: ImageBatchOperation, modalHook: ((Bool) -> Void)? = nil) {
        modalHook?(true)
        defer { modalHook?(false) }
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image]
        panel.prompt = tr("Xử lý ảnh", "Process")
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            processFiles(panel.urls, operation: operation)
        }
    }

    public func processFiles(_ urls: [URL], operation: ImageBatchOperation) {
        let targets = Self.filterImageURLs(urls)
        guard !targets.isEmpty, !isProcessing else { return }

        isProcessing = true
        DispatchQueue.global(qos: .userInitiated).async {
            let summary = Self.executeBatch(urls: targets, operation: operation)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isProcessing = false
                if summary.processedCount > 0 {
                    let savedPct = summary.savedPercentage
                    let msg: String
                    if savedPct > 0 {
                        msg = tr(
                            "Đã xử lý \(summary.processedCount) ảnh (giảm \(savedPct)% dung lượng)!",
                            "Processed \(summary.processedCount) image(s) (-\(savedPct)% size)!"
                        )
                    } else {
                        msg = tr(
                            "Đã chuyển đổi thành công \(summary.processedCount) ảnh!",
                            "Converted \(summary.processedCount) image(s) successfully!"
                        )
                    }
                    self.lastSummaryText = msg
                    HUDToastManager.shared.show(icon: "photo.badge.checkmark.fill", title: msg, tint: Tone.good)
                    if !summary.outputURLs.isEmpty {
                        NSWorkspace.shared.activateFileViewerSelecting(summary.outputURLs)
                    }
                } else {
                    let msg = tr("Không thể xử lý tệp ảnh đã chọn.", "Failed to process selected image(s).")
                    self.lastSummaryText = msg
                    HUDToastManager.shared.show(icon: "exclamationmark.triangle.fill", title: msg, tint: Tone.bad)
                }
            }
        }
    }

    /// Pure synchronous batch image processor (unit-testable on temporary files).
    public nonisolated static func executeBatch(urls: [URL], operation: ImageBatchOperation) -> ImageBatchSummary {
        var outURLs: [URL] = []
        var beforeTotal: Int64 = 0
        var afterTotal: Int64 = 0
        let fm = FileManager.default

        for srcURL in urls {
            let beforeSize = (try? fm.attributesOfItem(atPath: srcURL.path)[.size] as? Int64) ?? 0
            guard let outURL = processSingleImage(at: srcURL, operation: operation) else {
                continue
            }
            let afterSize = (try? fm.attributesOfItem(atPath: outURL.path)[.size] as? Int64) ?? 0
            beforeTotal += beforeSize
            afterTotal += afterSize
            outURLs.append(outURL)
        }

        return ImageBatchSummary(
            processedCount: outURLs.count,
            totalBeforeBytes: beforeTotal,
            totalAfterBytes: afterTotal,
            outputURLs: outURLs
        )
    }

    public nonisolated static func processSingleImage(at srcURL: URL, operation: ImageBatchOperation) -> URL? {
        guard let source = CGImageSourceCreateWithURL(srcURL as CFURL, nil) else { return nil }

        let dir = srcURL.deletingLastPathComponent()
        let stem = srcURL.deletingPathExtension().lastPathComponent

        let utType: UTType
        let ext: String
        let suffix: String
        var quality: Double? = nil
        var maxPixels: Int? = nil

        switch operation {
        case .toJPEG(let q):
            utType = .jpeg
            ext = "jpg"
            suffix = srcURL.pathExtension.lowercased() == "jpg" ? "_jpg" : ""
            quality = q
        case .toPNG:
            utType = .png
            ext = "png"
            suffix = srcURL.pathExtension.lowercased() == "png" ? "_png" : ""
        case .compress(let q):
            utType = .jpeg
            ext = "jpg"
            suffix = "_nen"
            quality = q
        case .resizeMax(let px, let q):
            utType = .jpeg
            ext = "jpg"
            suffix = "_\(px)p"
            quality = q
            maxPixels = px
        }

        let cgImage: CGImage
        if let maxPx = maxPixels {
            let thumbOpts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPx
            ]
            guard let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary) else {
                return nil
            }
            cgImage = thumb
        } else {
            // Use thumbnail transform with full pixel dimension so EXIF orientation is baked upright cleanly
            let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            let w = (props?[kCGImagePropertyPixelWidth] as? Int) ?? 0
            let h = (props?[kCGImagePropertyPixelHeight] as? Int) ?? 0
            let fullEdge = max(w, h)
            if fullEdge > 0 {
                let opts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: fullEdge
                ]
                if let upright = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary) {
                    cgImage = upright
                } else if let raw = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                    cgImage = raw
                } else {
                    return nil
                }
            } else if let raw = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                cgImage = raw
            } else {
                return nil
            }
        }

        let destURL = uniqueDestinationURL(directory: dir, stem: stem + suffix, ext: ext)
        guard let dest = CGImageDestinationCreateWithURL(destURL as CFURL, utType.identifier as CFString, 1, nil) else {
            return nil
        }

        var destProps: [CFString: Any] = [:]
        if let q = quality {
            destProps[kCGImageDestinationLossyCompressionQuality] = q
        }
        // Composite transparent pixels onto white background when exporting JPEG
        if utType == .jpeg {
            destProps[kCGImageDestinationBackgroundColor] = CGColor(gray: 1.0, alpha: 1.0)
        }

        CGImageDestinationAddImage(dest, cgImage, destProps as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: destURL)
            return nil
        }
        return destURL
    }

    private nonisolated static func uniqueDestinationURL(directory: URL, stem: String, ext: String) -> URL {
        let fm = FileManager.default
        var candidate = directory.appendingPathComponent("\(stem).\(ext)")
        var counter = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(stem)-\(counter).\(ext)")
            counter += 1
        }
        return candidate
    }
}
