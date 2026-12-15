import Foundation
import AVFoundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers
import AppKit

public enum VideoDropOperation: String, Sendable {
    case compress720p
    case toGif
    case extractAudio
}

/// Hardware-accelerated native macOS Video Drop Converter:
/// - Compress video to lightweight MP4 (Zalo / Telegram friendly via VideoToolbox)
/// - Convert video clip to smooth animated GIF (via AVAssetImageGenerator + ImageIO)
/// - Extract clean audio track to .M4A (or .MP3 if ffmpeg is available)
public enum MediaDropConverter {
    public static let videoExtensions: Set<String> = ["mp4", "mov", "m4v", "mkv", "webm", "avi"]

    public static func isVideoURL(_ url: URL) -> Bool {
        videoExtensions.contains(url.pathExtension.lowercased())
    }

    public static func processVideo(
        url: URL,
        operation: VideoDropOperation,
        onComplete: @escaping @Sendable (Result<URL, Error>) -> Void
    ) {
        switch operation {
        case .compress720p:
            compressVideoToMP4(url: url, onComplete: onComplete)
        case .toGif:
            convertVideoToGIF(url: url, onComplete: onComplete)
        case .extractAudio:
            extractAudioTrack(url: url, onComplete: onComplete)
        }
    }

    private static func uniqueOutputURL(near source: URL, suffix: String, ext: String) -> URL {
        let dir = source.deletingLastPathComponent()
        let stem = source.deletingPathExtension().lastPathComponent
        var candidate = dir.appendingPathComponent("\(stem)\(suffix).\(ext)")
        var idx = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(stem)\(suffix)_\(idx).\(ext)")
            idx += 1
        }
        return candidate
    }

    private static func compressVideoToMP4(url: URL, onComplete: @escaping @Sendable (Result<URL, Error>) -> Void) {
        let asset = AVURLAsset(url: url)
        let presets = AVAssetExportSession.exportPresets(compatibleWith: asset)
        let preset: String
        if presets.contains(AVAssetExportPreset1280x720) {
            preset = AVAssetExportPreset1280x720
        } else if presets.contains(AVAssetExportPresetMediumQuality) {
            preset = AVAssetExportPresetMediumQuality
        } else {
            preset = AVAssetExportPresetHighestQuality
        }

        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            onComplete(.failure(NSError(domain: "MediaDropConverter", code: -1, userInfo: [NSLocalizedDescriptionKey: "Không hỗ trợ định dạng video này."])))
            return
        }

        let outURL = uniqueOutputURL(near: url, suffix: "_compressed", ext: "mp4")
        session.outputURL = outURL
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true

        session.exportAsynchronously {
            if session.status == .completed {
                onComplete(.success(outURL))
            } else {
                try? FileManager.default.removeItem(at: outURL)
                onComplete(.failure(session.error ?? NSError(domain: "MediaDropConverter", code: -2, userInfo: [NSLocalizedDescriptionKey: "Nén video thất bại."])))
            }
        }
    }

    private static func extractAudioTrack(url: URL, onComplete: @escaping @Sendable (Result<URL, Error>) -> Void) {
        // Prefer ffmpeg -> .mp3 if user has ffmpeg installed; otherwise native Apple Silicon .m4a (zero dependencies!)
        let ffmpegPaths = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"]
        if let ffmpeg = ffmpegPaths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            let outURL = uniqueOutputURL(near: url, suffix: "_audio", ext: "mp3")
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: ffmpeg)
                p.arguments = ["-y", "-i", url.path, "-vn", "-c:a", "libmp3lame", "-q:a", "2", outURL.path]
                p.standardOutput = Pipe()
                p.standardError = Pipe()
                do {
                    try p.run()
                    p.waitUntilExit()
                    if p.terminationStatus == 0 && FileManager.default.fileExists(atPath: outURL.path) {
                        onComplete(.success(outURL))
                        return
                    }
                } catch {}
                extractNativeM4A(url: url, onComplete: onComplete)
            }
            return
        }
        extractNativeM4A(url: url, onComplete: onComplete)
    }

    private static func extractNativeM4A(url: URL, onComplete: @escaping @Sendable (Result<URL, Error>) -> Void) {
        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            onComplete(.failure(NSError(domain: "MediaDropConverter", code: -3, userInfo: [NSLocalizedDescriptionKey: "Video không có track âm thanh tương thích."])))
            return
        }
        let outURL = uniqueOutputURL(near: url, suffix: "_audio", ext: "m4a")
        session.outputURL = outURL
        session.outputFileType = .m4a
        session.exportAsynchronously {
            if session.status == .completed {
                onComplete(.success(outURL))
            } else {
                try? FileManager.default.removeItem(at: outURL)
                onComplete(.failure(session.error ?? NSError(domain: "MediaDropConverter", code: -4, userInfo: [NSLocalizedDescriptionKey: "Tách nhạc thất bại."])))
            }
        }
    }

    private static func convertVideoToGIF(url: URL, onComplete: @escaping @Sendable (Result<URL, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let asset = AVURLAsset(url: url)
            let durationSecs = CMTimeGetSeconds(asset.duration)
            guard durationSecs.isFinite && durationSecs > 0.1 else {
                onComplete(.failure(NSError(domain: "MediaDropConverter", code: -5, userInfo: [NSLocalizedDescriptionKey: "Không đọc được thời lượng video."])))
                return
            }

            let clipSecs = min(durationSecs, 10.0)
            let fps: Double = 10.0
            let frameCount = max(2, Int((clipSecs * fps).rounded()))
            let frameDelay = 1.0 / fps

            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 520, height: 520)
            generator.requestedTimeToleranceBefore = CMTime(seconds: 0.08, preferredTimescale: 600)
            generator.requestedTimeToleranceAfter = CMTime(seconds: 0.08, preferredTimescale: 600)

            let outURL = uniqueOutputURL(near: url, suffix: "", ext: "gif")
            guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.gif.identifier as CFString, frameCount, nil) else {
                onComplete(.failure(NSError(domain: "MediaDropConverter", code: -6, userInfo: [NSLocalizedDescriptionKey: "Không thể tạo tệp GIF."])))
                return
            }

            let gifProps: [CFString: Any] = [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
            ]
            CGImageDestinationSetProperties(dest, gifProps as CFDictionary)

            let frameProps: [CFString: Any] = [
                kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFDelayTime: frameDelay,
                    kCGImagePropertyGIFUnclampedDelayTime: frameDelay
                ]
            ]

            var added = 0
            for i in 0..<frameCount {
                let t = CMTime(seconds: Double(i) * frameDelay, preferredTimescale: 600)
                if let cgImg = try? generator.copyCGImage(at: t, actualTime: nil) {
                    CGImageDestinationAddImage(dest, cgImg, frameProps as CFDictionary)
                    added += 1
                }
            }

            if added > 0 && CGImageDestinationFinalize(dest) {
                onComplete(.success(outURL))
            } else {
                try? FileManager.default.removeItem(at: outURL)
                onComplete(.failure(NSError(domain: "MediaDropConverter", code: -7, userInfo: [NSLocalizedDescriptionKey: "Xuất GIF thất bại."])))
            }
        }
    }
}
