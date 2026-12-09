import Foundation
import AppKit

public struct TranslationResult: Equatable, Sendable {
    public let sourceText: String
    public let translatedText: String
    public let detectedLang: String
}

/// Zero-key instant text translator (auto-detects EN/ZH/JA/KO/FR... -> Vietnamese, or VI -> English).
@MainActor
public final class QuickTranslateManager: ObservableObject {
    public static let shared = QuickTranslateManager()

    @Published public private(set) var isTranslating: Bool = false

    private init() {}

    public func translate(_ rawText: String, preferredTarget: String = "vi") async -> TranslationResult? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        isTranslating = true
        defer { isTranslating = false }

        if let first = await requestTranslate(trimmed, targetLang: preferredTarget) {
            // If user dropped Vietnamese text while targeting "vi", automatically translate to English instead
            if preferredTarget == "vi" && first.detectedLang.lowercased().hasPrefix("vi") {
                if let en = await requestTranslate(trimmed, targetLang: "en") {
                    return TranslationResult(sourceText: trimmed, translatedText: en.translated, detectedLang: first.detectedLang)
                }
            }
            return TranslationResult(sourceText: trimmed, translatedText: first.translated, detectedLang: first.detectedLang)
        }
        return nil
    }

    private func requestTranslate(_ text: String, targetLang: String) async -> (translated: String, detectedLang: String)? {
        var comps = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        comps.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: targetLang),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: String(text.prefix(1800)))
        ]
        guard let url = comps.url else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 8.0)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            return nil
        }
        return Self.parseGoogleTranslateResponse(data)
    }

    /// Parses Google Translate `translate_a/single` JSON array response.
    public nonisolated static func parseGoogleTranslateResponse(_ data: Data) -> (translated: String, detectedLang: String)? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let segments = root.first as? [Any] else {
            return nil
        }
        var chunks: [String] = []
        for seg in segments {
            if let arr = seg as? [Any], let piece = arr.first as? String {
                chunks.append(piece)
            }
        }
        let joined = chunks.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !joined.isEmpty else { return nil }
        let detected = (root.count > 2 ? root[2] as? String : nil) ?? "auto"
        return (joined, detected)
    }
}
