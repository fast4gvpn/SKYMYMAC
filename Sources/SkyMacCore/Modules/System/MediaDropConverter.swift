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
    public static let nativeVideoExtensions: Set<String> = ["mp4", "mov", "m4v"]
    public static let extraFfmpegExtensions: Set<String> = ["mkv", "webm", "avi"]
    public static var videoExtensions: Set<String> {
        findFfmpegBinary() != nil ? nativeVideoExtensions.union(extraFfmpegExtensions) : nativeVideoExtensions
    }

    private static func findFfmpegBinary() -> String? {
        ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"]
            .first(where: { FileManager.default.isExecutableFile(atPath: $0) })
    }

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
        if extraFfmpegExtensions.contains(url.pathExtension.lowercased()), let ffmpeg = findFfmpegBinary() {
            let outURL = uniqueOutputURL(near: url, suffix: "_compressed", ext: "mp4")
            let tmpURL = outURL.deletingLastPathComponent().appendingPathComponent(".\(outURL.lastPathComponent).tmp.mp4")
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: ffmpeg)
                p.arguments = ["-y", "-i", url.path, "-vf", "scale=-2:min(720\\,ih)", "-c:v", "libx264", "-crf", "23", "-c:a", "aac", "-movflags", "+faststart", tmpURL.path]
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                do {
                    try p.run()
                    p.waitUntilExit()
                    if p.terminationStatus == 0 && FileManager.default.fileExists(atPath: tmpURL.path) {
                        try FileManager.default.moveItem(at: tmpURL, to: outURL)
                        onComplete(.success(outURL))
                        return
                    }
                } catch {}
                try? FileManager.default.removeItem(at: tmpURL)
                onComplete(.failure(NSError(domain: "MediaDropConverter", code: -2, userInfo: [NSLocalizedDescriptionKey: "Nén video thất bại."])))
            }
            return
        }

        Task.detached(priority: .userInitiated) {
            let asset = AVURLAsset(url: url)
            let chosenPreset: String
            if await AVAssetExportSession.compatibility(ofExportPreset: AVAssetExportPreset1280x720, with: asset, outputFileType: .mp4) {
                chosenPreset = AVAssetExportPreset1280x720
            } else if await AVAssetExportSession.compatibility(ofExportPreset: AVAssetExportPresetMediumQuality, with: asset, outputFileType: .mp4) {
                chosenPreset = AVAssetExportPresetMediumQuality
            } else {
                chosenPreset = AVAssetExportPresetHighestQuality
            }

            guard let session = AVAssetExportSession(asset: asset, presetName: chosenPreset) else {
                onComplete(.failure(NSError(domain: "MediaDropConverter", code: -1, userInfo: [NSLocalizedDescriptionKey: "Không hỗ trợ định dạng video này."])))
                return
            }

            let outURL = uniqueOutputURL(near: url, suffix: "_compressed", ext: "mp4")
            session.outputURL = outURL
            session.outputFileType = .mp4
            session.shouldOptimizeForNetworkUse = true

            await session.export()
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
        if let ffmpeg = findFfmpegBinary() {
            let outURL = uniqueOutputURL(near: url, suffix: "_audio", ext: "mp3")
            let tmpURL = outURL.deletingLastPathComponent().appendingPathComponent(".\(outURL.lastPathComponent).tmp.mp3")
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: ffmpeg)
                p.arguments = ["-y", "-i", url.path, "-vn", "-c:a", "libmp3lame", "-q:a", "2", tmpURL.path]
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                do {
                    try p.run()
                    p.waitUntilExit()
                    if p.terminationStatus == 0 && FileManager.default.fileExists(atPath: tmpURL.path) {
                        try FileManager.default.moveItem(at: tmpURL, to: outURL)
                        onComplete(.success(outURL))
                        return
                    }
                } catch {}
                try? FileManager.default.removeItem(at: tmpURL)
                extractNativeM4A(url: url, onComplete: onComplete)
            }
            return
        }
        extractNativeM4A(url: url, onComplete: onComplete)
    }

    private static func extractNativeM4A(url: URL, onComplete: @escaping @Sendable (Result<URL, Error>) -> Void) {
        Task.detached(priority: .userInitiated) {
            let asset = AVURLAsset(url: url)
            guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
                onComplete(.failure(NSError(domain: "MediaDropConverter", code: -3, userInfo: [NSLocalizedDescriptionKey: "Video không có track âm thanh tương thích."])))
                return
            }
            let outURL = uniqueOutputURL(near: url, suffix: "_audio", ext: "m4a")
            session.outputURL = outURL
            session.outputFileType = .m4a
            await session.export()
            if session.status == .completed {
                onComplete(.success(outURL))
            } else {
                try? FileManager.default.removeItem(at: outURL)
                onComplete(.failure(session.error ?? NSError(domain: "MediaDropConverter", code: -4, userInfo: [NSLocalizedDescriptionKey: "Tách nhạc thất bại."])))
            }
        }
    }

    private static func convertVideoToGIF(url: URL, onComplete: @escaping @Sendable (Result<URL, Error>) -> Void) {
        Task.detached(priority: .userInitiated) {
            let asset = AVURLAsset(url: url)
            guard let loadedDuration = try? await asset.load(.duration) else {
                onComplete(.failure(NSError(domain: "MediaDropConverter", code: -5, userInfo: [NSLocalizedDescriptionKey: "Không đọc được thời lượng video."])))
                return
            }
            let durationSecs = CMTimeGetSeconds(loadedDuration)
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
                if let imgResult = try? await generator.image(at: t) {
                    CGImageDestinationAddImage(dest, imgResult.image, frameProps as CFDictionary)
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
