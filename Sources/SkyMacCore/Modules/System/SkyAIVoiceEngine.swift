import Foundation
import AppKit
import CryptoKit
@preconcurrency import AVFoundation

public enum SkyAIVoiceEngineKind: String, CaseIterable, Identifiable, Sendable {
    case auto
    case edgeNeural
    case geminiTTS
    case openAITTS
    case macOSOffline

    public var id: String { rawValue }

    @MainActor
    public var displayName: String {
        switch self {
        case .auto: return tr("Tự động (Neural miễn phí)", "Auto (Free Neural)")
        case .edgeNeural: return tr("Edge Neural (Miễn phí, mượt)", "Edge Neural (Free)")
        case .geminiTTS: return tr("Gemini Voice (Cần Gemini Key)", "Gemini Voice (Gemini Key)")
        case .openAITTS: return tr("OpenAI Voice (Cần OpenAI Key)", "OpenAI Voice (OpenAI Key)")
        case .macOSOffline: return tr("macOS Offline (Không cần mạng)", "macOS Offline")
        }
    }
}

public enum SkyAIVoicePreset: String, CaseIterable, Identifiable, Sendable {
    case hoaiMy
    case namMinh
    case koreBright
    case puckFriendly
    case avaEnglish

    public var id: String { rawValue }

    @MainActor
    public var displayName: String {
        switch self {
        case .hoaiMy: return tr("Hoài My — Nữ ấm áp", "Hoai My — Warm Female")
        case .namMinh: return tr("Nam Minh — Nam trầm ấm", "Nam Minh — Deep Male")
        case .koreBright: return tr("Kore — Nữ trong trẻo", "Kore — Bright Female")
        case .puckFriendly: return tr("Puck — Nam trẻ trung", "Puck — Friendly Male")
        case .avaEnglish: return tr("Ava — Tiếng Anh tự nhiên", "Ava — Natural English")
        }
    }

    public var edgeVoiceName: String {
        switch self {
        case .hoaiMy, .koreBright: return "vi-VN-HoaiMyNeural"
        case .namMinh, .puckFriendly: return "vi-VN-NamMinhNeural"
        case .avaEnglish: return "en-US-AvaMultilingualNeural"
        }
    }

    public var edgePitch: String {
        switch self {
        case .koreBright, .puckFriendly: return "+4Hz"
        default: return "+0Hz"
        }
    }

    public var geminiVoiceName: String {
        switch self {
        case .hoaiMy: return "Aoede"
        case .namMinh: return "Charon"
        case .koreBright: return "Kore"
        case .puckFriendly: return "Puck"
        case .avaEnglish: return "Zephyr"
        }
    }

    public var openAIVoiceName: String {
        switch self {
        case .hoaiMy: return "coral"
        case .namMinh: return "onyx"
        case .koreBright: return "nova"
        case .puckFriendly: return "alloy"
        case .avaEnglish: return "shimmer"
        }
    }
}

/// Multi-tier Text-to-Speech engine for SkyAI that works smoothly on first launch with ZERO API keys:
/// 1. Microsoft Edge Neural TTS (`vi-VN-HoaiMyNeural` / `vi-VN-NamMinhNeural` / `en-US-AvaMultilingualNeural`)
/// 2. Google Translate Neural/Standard HTTP MP3 TTS (rock-solid zero-key online backup)
/// 3. Optional Gemini Native Audio TTS (`responseModalities: ["AUDIO"]`) & OpenAI TTS (`gpt-4o-mini-tts`)
/// 4. Offline macOS `AVSpeechSynthesizer` preferring `.premium` / `.enhanced` voices + proper delegate tracking
@MainActor
public final class SkyAIVoiceEngine: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    private var audioPlayer: AVAudioPlayer?
    private let speechSynthesizer = AVSpeechSynthesizer()
    private var playbackQueue: [Data] = []
    private var speakTask: Task<Void, Never>?
    private var onSpeakingChanged: ((Bool) -> Void)?
    private var onPlaybackCompletedNaturally: (() -> Void)?
    private var activeSessionToken: UUID = UUID()
    private var cachedGeminiTTSModel: String?
    private var edgeCooldownUntil: Date?
    private var activePlaybackRate: Float = 1.0

    public private(set) var isSpeaking: Bool = false {
        didSet {
            if oldValue != isSpeaking {
                onSpeakingChanged?(isSpeaking)
            }
        }
    }

    public private(set) var activeEngineBadge: String = ""

    public override init() {
        super.init()
        speechSynthesizer.delegate = self
    }

    public func configureCallbacks(
        onSpeakingChanged: @escaping (Bool) -> Void,
        onCompletedNaturally: @escaping () -> Void
    ) {
        self.onSpeakingChanged = onSpeakingChanged
        self.onPlaybackCompletedNaturally = onCompletedNaturally
    }

    public func stop() {
        activeSessionToken = UUID()
        speakTask?.cancel()
        speakTask = nil
        playbackQueue.removeAll()
        audioPlayer?.stop()
        audioPlayer = nil
        if speechSynthesizer.isSpeaking {
            speechSynthesizer.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
    }

    public func speak(
        text: String,
        engineKind: SkyAIVoiceEngineKind,
        preset: SkyAIVoicePreset,
        speechRate: Double = 1.0,
        geminiAPIKey: String = "",
        geminiBaseURL: String = "https://generativelanguage.googleapis.com/v1beta",
        openAIAPIKey: String = ""
    ) {
        stop()
        let cleaned = Self.cleanForSpeech(text)
        guard !cleaned.isEmpty else { return }

        let token = UUID()
        activeSessionToken = token
        isSpeaking = true

        let clipped = String(cleaned.prefix(1200))
        let detectedLang = Self.detectPrimaryLanguage(clipped)
        let clampedRate = max(0.75, min(1.45, speechRate))
        activePlaybackRate = Float(clampedRate)

        if engineKind == .macOSOffline {
            activeEngineBadge = "macOS Offline"
            speakWithMacOSSynthesizer(clipped, language: detectedLang, rateMultiplier: clampedRate)
            return
        }

        let skipEdgeDueToCooldown = (engineKind == .auto) && (edgeCooldownUntil.map { $0 > Date() } ?? false)

        speakTask = Task { [weak self] in
            guard let self else { return }

            // 1. Optional paid/key-backed studio neural voices when explicitly selected
            if engineKind == .geminiTTS && !geminiAPIKey.isEmpty {
                if let wavData = await self.synthesizeGeminiTTS(
                    text: clipped,
                    voiceName: preset.geminiVoiceName,
                    apiKey: geminiAPIKey,
                    baseURL: geminiBaseURL
                ) {
                    guard !Task.isCancelled, self.activeSessionToken == token else { return }
                    self.activeEngineBadge = "Gemini \(preset.geminiVoiceName)"
                    self.playAudioChunks([wavData], token: token)
                    return
                }
            }

            if engineKind == .openAITTS && !openAIAPIKey.isEmpty {
                if let mp3Data = await Self.synthesizeOpenAITTS(
                    text: clipped,
                    voiceName: preset.openAIVoiceName,
                    apiKey: openAIAPIKey,
                    speed: clampedRate
                ) {
                    guard !Task.isCancelled, self.activeSessionToken == token else { return }
                    self.activeEngineBadge = "OpenAI \(preset.openAIVoiceName.capitalized)"
                    self.playAudioChunks([mp3Data], token: token)
                    return
                }
            }

            // 2. Zero-Key Primary: Microsoft Edge Neural TTS (with fast fail & cooldown so fallback is instant)
            if !skipEdgeDueToCooldown {
                let edgeVoice: String
                if detectedLang == "en-US" && preset != .namMinh && preset != .puckFriendly {
                    edgeVoice = "en-US-AvaMultilingualNeural"
                } else if detectedLang == "en-US" {
                    edgeVoice = "en-US-AndrewMultilingualNeural"
                } else {
                    edgeVoice = preset.edgeVoiceName
                }
                if let mp3Data = await Self.synthesizeEdgeNeuralTTS(
                    text: clipped,
                    voiceName: edgeVoice,
                    pitch: preset.edgePitch,
                    rateMultiplier: clampedRate
                ) {
                    guard !Task.isCancelled, self.activeSessionToken == token else { return }
                    self.edgeCooldownUntil = nil
                    self.activeEngineBadge = "Edge Neural"
                    self.playAudioChunks([mp3Data], token: token)
                    return
                } else if engineKind == .auto {
                    self.edgeCooldownUntil = Date().addingTimeInterval(300)
                }
            }

            // 3. Zero-Key Secondary: Google Translate TTS HTTP MP3 (verified reliable, natural Vietnamese/English)
            let tl = detectedLang.hasPrefix("en") ? "en" : "vi"
            let googleChunks = await Self.synthesizeGoogleTranslateTTSChunks(text: clipped, lang: tl)
            if !googleChunks.isEmpty {
                guard !Task.isCancelled, self.activeSessionToken == token else { return }
                self.activeEngineBadge = "Google Voice"
                self.playAudioChunks(googleChunks, token: token)
                return
            }

            // 4. Always-available Offline Fallback: Best installed macOS Enhanced/Premium voice
            guard !Task.isCancelled, self.activeSessionToken == token else { return }
            self.activeEngineBadge = "macOS Offline"
            self.speakWithMacOSSynthesizer(clipped, language: detectedLang, rateMultiplier: clampedRate)
        }
    }

    // MARK: - Playback Queue (AVAudioPlayer)

    private func playAudioChunks(_ chunks: [Data], token: UUID) {
        guard activeSessionToken == token, !chunks.isEmpty else {
            finishSession(token: token, natural: false)
            return
        }
        playbackQueue = chunks
        playNextQueuedChunk(token: token)
    }

    private func playNextQueuedChunk(token: UUID) {
        guard activeSessionToken == token else { return }
        guard !playbackQueue.isEmpty else {
            finishSession(token: token, natural: true)
            return
        }
        let nextData = playbackQueue.removeFirst()
        do {
            let player = try AVAudioPlayer(data: nextData)
            player.delegate = self
            player.enableRate = true
            player.rate = activePlaybackRate
            player.prepareToPlay()
            if player.play() {
                audioPlayer = player
            } else {
                playNextQueuedChunk(token: token)
            }
        } catch {
            playNextQueuedChunk(token: token)
        }
    }

    private func finishSession(token: UUID, natural: Bool) {
        guard activeSessionToken == token else { return }
        audioPlayer = nil
        playbackQueue.removeAll()
        isSpeaking = false
        if natural {
            onPlaybackCompletedNaturally?()
        }
    }

    nonisolated public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.audioPlayer === player else { return }
            let token = self.activeSessionToken
            if self.playbackQueue.isEmpty {
                self.finishSession(token: token, natural: flag)
            } else {
                self.playNextQueuedChunk(token: token)
            }
        }
    }

    nonisolated public func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [weak self] in
            guard let self, self.audioPlayer === player else { return }
            self.playNextQueuedChunk(token: self.activeSessionToken)
        }
    }

    // MARK: - Improved macOS Offline AVSpeechSynthesizer

    private func speakWithMacOSSynthesizer(_ text: String, language: String, rateMultiplier: Double) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.bestSystemVoice(for: language)
        let baseRate = Float(AVSpeechUtteranceDefaultSpeechRate)
        utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, baseRate * Float(rateMultiplier)))
        utterance.pitchMultiplier = 1.02
        speechSynthesizer.speak(utterance)
    }

    nonisolated public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.finishSession(token: self.activeSessionToken, natural: true)
        }
    }

    nonisolated public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isSpeaking = false
        }
    }

    /// Selects the highest quality installed macOS voice (Premium > Enhanced > Default), skipping novelty voices.
    public nonisolated static func bestSystemVoice(for language: String) -> AVSpeechSynthesisVoice? {
        let prefix = language.lowercased().hasPrefix("en") ? "en" : "vi"
        let noveltyNames: Set<String> = [
            "albert", "bad news", "bahh", "bells", "boing", "bubbles", "cellos",
            "good news", "jester", "organ", "superstar", "trinoids", "whisper", "wobble", "zarvox"
        ]
        let candidates = AVSpeechSynthesisVoice.speechVoices().filter { voice in
            let langMatch = voice.language.lowercased().hasPrefix(prefix)
            let notNovelty = !noveltyNames.contains(voice.name.lowercased())
            return langMatch && notNovelty
        }
        let sorted = candidates.sorted { lhs, rhs in
            if lhs.quality.rawValue != rhs.quality.rawValue {
                return lhs.quality.rawValue > rhs.quality.rawValue
            }
            if prefix == "en" {
                let lhsUS = lhs.language.lowercased() == "en-us"
                let rhsUS = rhs.language.lowercased() == "en-us"
                if lhsUS != rhsUS { return lhsUS }
            }
            return lhs.name < rhs.name
        }
        return sorted.first ?? AVSpeechSynthesisVoice(language: language) ?? AVSpeechSynthesisVoice(language: "en-US")
    }

    public nonisolated static var hasEnhancedVietnameseSystemVoice: Bool {
        AVSpeechSynthesisVoice.speechVoices().contains { voice in
            voice.language.lowercased().hasPrefix("vi") && voice.quality.rawValue >= AVSpeechSynthesisVoiceQuality.enhanced.rawValue
        }
    }

    public static func openMacOSSpokenContentSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?SpokenContent") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Provider 1: Microsoft Edge Neural TTS (Pure Swift WebSocket, Zero API Key)

    private nonisolated static let edgeTrustedClientToken = "6A5AA1D4EAFF4E9FB37E23D68491D6F4"
    private nonisolated static let edgeChromiumVersion = "143.0.3650.75"

    /// Generates Microsoft's time-bucketed SHA-256 `Sec-MS-GEC` token for Edge Read Aloud WebSocket.
    public nonisolated static func generateEdgeSecMsGec(now: Date = Date()) -> String {
        let winEpochOffset: Double = 11_644_473_600.0
        var ticks = floor(now.timeIntervalSince1970 + winEpochOffset)
        ticks -= ticks.truncatingRemainder(dividingBy: 300.0)
        let ticks100ns = Int64(ticks) * 10_000_000
        let raw = "\(ticks100ns)\(edgeTrustedClientToken)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02X", $0) }.joined()
    }

    private nonisolated static func escapeXML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private nonisolated static func synthesizeEdgeNeuralTTS(
        text: String,
        voiceName: String,
        pitch: String,
        rateMultiplier: Double
    ) async -> Data? {
        let connId = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let muid = UUID().uuidString.replacingOccurrences(of: "-", with: "").uppercased()
        let gec = generateEdgeSecMsGec()
        let urlString = "wss://api.msedgeservices.com/tts/cognitiveservices/websocket/v1?Ocp-Apim-Subscription-Key=\(edgeTrustedClientToken)&Sec-MS-GEC=\(gec)&Sec-MS-GEC-Version=1-\(edgeChromiumVersion)&ConnectionId=\(connId)"
        guard let url = URL(string: urlString) else { return nil }

        var req = URLRequest(url: url, timeoutInterval: 3.5)
        req.setValue("chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold", forHTTPHeaderField: "Origin")
        req.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36 Edg/143.0.0.0", forHTTPHeaderField: "User-Agent")
        req.setValue("MUID=\(muid)", forHTTPHeaderField: "Cookie")
        req.setValue("no-cache", forHTTPHeaderField: "Pragma")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 3.5
        cfg.timeoutIntervalForResource = 7.0
        let session = URLSession(configuration: cfg)
        let ws = session.webSocketTask(with: req)
        defer {
            ws.cancel(with: .normalClosure, reason: nil)
            session.invalidateAndCancel()
        }
        ws.resume()

        let ratePct = Int(((rateMultiplier - 1.0) * 100.0).rounded())
        let rateStr = ratePct >= 0 ? "+\(ratePct)%" : "\(ratePct)%"
        let reqId = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()

        let configPayload =
            "Content-Type:application/json; charset=utf-8\r\n" +
            "Path:speech.config\r\n\r\n" +
            "{\"context\":{\"synthesis\":{\"audio\":{\"metadataoptions\":{\"sentenceBoundaryEnabled\":\"false\",\"wordBoundaryEnabled\":\"false\"},\"outputFormat\":\"audio-24khz-48kbitrate-mono-mp3\"}}}}"

        let ssmlBody =
            "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='vi-VN'>" +
            "<voice name='\(voiceName)'>" +
            "<prosody rate='\(rateStr)' pitch='\(pitch)' volume='+0%'>\(escapeXML(text))</prosody>" +
            "</voice></speak>"

        let ssmlPayload =
            "X-RequestId:\(reqId)\r\n" +
            "Content-Type:application/ssml+xml\r\n" +
            "Path:ssml\r\n\r\n" +
            ssmlBody

        do {
            try await ws.send(.string(configPayload))
            try await ws.send(.string(ssmlPayload))

            var audioData = Data()
            audioData.reserveCapacity(32_768)

            while true {
                try Task.checkCancellation()
                let msg = try await ws.receive()
                switch msg {
                case .string(let txt):
                    if txt.contains("Path:turn.end") {
                        return audioData.count > 256 ? audioData : nil
                    }
                case .data(let bin):
                    guard bin.count > 2 else { continue }
                    let headerLen = Int(bin[0]) << 8 | Int(bin[1])
                    let audioOffset = 2 + headerLen
                    guard audioOffset < bin.count else { continue }
                    let headerBytes = bin[2..<audioOffset]
                    if let headerStr = String(data: headerBytes, encoding: .utf8),
                       headerStr.contains("Path:audio") {
                        audioData.append(bin[audioOffset...])
                    }
                @unknown default:
                    break
                }
            }
        } catch {
            return nil
        }
    }

    // MARK: - Provider 2: Google Translate TTS HTTP MP3 (Zero-Key Online Backup)

    private nonisolated static func synthesizeGoogleTranslateTTSChunks(text: String, lang: String) async -> [Data] {
        let chunks = splitTextIntoSpeechChunks(text, maxLength: 175)
        guard !chunks.isEmpty else { return [] }
        var results: [Data] = []
        results.reserveCapacity(chunks.count)

        for chunk in chunks.prefix(8) {
            guard !Task.isCancelled else { return [] }
            var comps = URLComponents(string: "https://translate.googleapis.com/translate_tts")
            comps?.queryItems = [
                URLQueryItem(name: "ie", value: "UTF-8"),
                URLQueryItem(name: "client", value: "gtx"),
                URLQueryItem(name: "tl", value: lang),
                URLQueryItem(name: "q", value: chunk)
            ]
            guard let url = comps?.url else { continue }
            var req = URLRequest(url: url, timeoutInterval: 6.5)
            req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  let http = resp as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  data.count > 256 else {
                return results
            }
            results.append(data)
        }
        return results
    }

    // MARK: - Provider 3: Gemini Native Audio TTS (Uses existing Gemini API Key)

    private func synthesizeGeminiTTS(
        text: String,
        voiceName: String,
        apiKey: String,
        baseURL: String
    ) async -> Data? {
        let trimmedBase = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
        var candidates: [String] = []
        if let cached = cachedGeminiTTSModel {
            candidates.append(cached)
        }
        let discovered = await Self.discoverGeminiTTSModels(apiKey: apiKey, baseURL: trimmedBase)
        for m in discovered where !candidates.contains(m) {
            candidates.append(m)
        }
        for fallback in ["gemini-2.5-flash-preview-tts", "gemini-2.5-flash-tts"] where !candidates.contains(fallback) {
            candidates.append(fallback)
        }

        for model in candidates.prefix(3) {
            guard !Task.isCancelled else { return nil }
            if let audio = await Self.requestGeminiSingleTTS(
                text: text,
                voiceName: voiceName,
                model: model,
                apiKey: apiKey,
                baseURL: trimmedBase
            ) {
                cachedGeminiTTSModel = model
                return audio
            }
        }
        return nil
    }

    private nonisolated static func discoverGeminiTTSModels(apiKey: String, baseURL: String) async -> [String] {
        guard let url = URL(string: "\(baseURL)/models"), url.scheme?.lowercased() == "https" else { return [] }
        var req = URLRequest(url: url, timeoutInterval: 6.0)
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["models"] as? [[String: Any]] else { return [] }
        return models.compactMap { entry in
            guard let raw = entry["name"] as? String else { return nil }
            let name = raw.hasPrefix("models/") ? String(raw.dropFirst(7)) : raw
            let lower = name.lowercased()
            return (lower.hasPrefix("gemini") && lower.contains("tts")) ? name : nil
        }
    }

    private nonisolated static func requestGeminiSingleTTS(
        text: String,
        voiceName: String,
        model: String,
        apiKey: String,
        baseURL: String
    ) async -> Data? {
        let encoded = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model
        guard let url = URL(string: "\(baseURL)/models/\(encoded):generateContent"),
              url.scheme?.lowercased() == "https" else { return nil }

        let body: [String: Any] = [
            "contents": [["role": "user", "parts": [["text": text]]]],
            "generationConfig": [
                "responseModalities": ["AUDIO"],
                "speechConfig": [
                    "voiceConfig": [
                        "prebuiltVoiceConfig": ["voiceName": voiceName]
                    ]
                ]
            ]
        ]

        var req = URLRequest(url: url, timeoutInterval: 15.0)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else { return nil }

        for part in parts {
            let inline = (part["inlineData"] as? [String: Any]) ?? (part["inline_data"] as? [String: Any])
            guard let b64 = inline?["data"] as? String,
                  let rawBytes = Data(base64Encoded: b64),
                  !rawBytes.isEmpty else { continue }
            let mime = ((inline?["mimeType"] as? String) ?? (inline?["mime_type"] as? String) ?? "audio/L16;rate=24000").lowercased()
            if mime.contains("pcm") || mime.contains("l16") {
                let sampleRate = extractRate(fromMime: mime) ?? 24_000
                return wrapPCMAsWAV(pcmData: rawBytes, sampleRate: sampleRate, channels: 1, bitsPerSample: 16)
            }
            return rawBytes
        }
        return nil
    }

    private nonisolated static func extractRate(fromMime mime: String) -> Int? {
        guard let range = mime.range(of: "rate=") else { return nil }
        let tail = mime[range.upperBound...]
        let digits = tail.prefix { $0.isNumber }
        return Int(digits)
    }

    /// Wraps raw signed 16-bit little-endian PCM bytes in a standard 44-byte RIFF/WAV container for AVAudioPlayer.
    public nonisolated static func wrapPCMAsWAV(
        pcmData: Data,
        sampleRate: Int = 24_000,
        channels: Int = 1,
        bitsPerSample: Int = 16
    ) -> Data {
        let byteRate = UInt32(sampleRate * channels * bitsPerSample / 8)
        let blockAlign = UInt16(channels * bitsPerSample / 8)
        let dataSize = UInt32(pcmData.count)
        let chunkSize = 36 + dataSize

        var wav = Data(capacity: 44 + pcmData.count)
        wav.append(contentsOf: "RIFF".utf8)
        wav.append(contentsOf: withUnsafeBytes(of: chunkSize.littleEndian, Array.init))
        wav.append(contentsOf: "WAVE".utf8)
        wav.append(contentsOf: "fmt ".utf8)
        wav.append(contentsOf: withUnsafeBytes(of: UInt32(16).littleEndian, Array.init))
        wav.append(contentsOf: withUnsafeBytes(of: UInt16(1).littleEndian, Array.init)) // PCM
        wav.append(contentsOf: withUnsafeBytes(of: UInt16(channels).littleEndian, Array.init))
        wav.append(contentsOf: withUnsafeBytes(of: UInt32(sampleRate).littleEndian, Array.init))
        wav.append(contentsOf: withUnsafeBytes(of: byteRate.littleEndian, Array.init))
        wav.append(contentsOf: withUnsafeBytes(of: blockAlign.littleEndian, Array.init))
        wav.append(contentsOf: withUnsafeBytes(of: UInt16(bitsPerSample).littleEndian, Array.init))
        wav.append(contentsOf: "data".utf8)
        wav.append(contentsOf: withUnsafeBytes(of: dataSize.littleEndian, Array.init))
        wav.append(pcmData)
        return wav
    }

    // MARK: - Provider 4: OpenAI TTS (`gpt-4o-mini-tts` -> `tts-1`)

    private nonisolated static func synthesizeOpenAITTS(
        text: String,
        voiceName: String,
        apiKey: String,
        speed: Double
    ) async -> Data? {
        guard let url = URL(string: "https://api.openai.com/v1/audio/speech") else { return nil }
        for model in ["gpt-4o-mini-tts", "tts-1"] {
            var body: [String: Any] = [
                "model": model,
                "voice": voiceName,
                "input": text,
                "response_format": "mp3",
                "speed": max(0.75, min(1.5, speed))
            ]
            if model == "gpt-4o-mini-tts" {
                body["instructions"] = "Nói bằng giọng tự nhiên, thân thiện, truyền cảm như đang trò chuyện đời thực."
            }
            var req = URLRequest(url: url, timeoutInterval: 15.0)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
               data.count > 256 {
                return data
            }
        }
        return nil
    }

    // MARK: - Text Cleaning, Chunking & Language Detection (Unit-Testable)

    /// Strips Markdown syntax, raw URLs, code blocks, and non-spoken emoji symbols so TTS sounds natural.
    public nonisolated static func cleanForSpeech(_ raw: String) -> String {
        var s = raw
        // Replace fenced code blocks with a brief spoken placeholder
        let patterns: [(String, String)] = [
            (#"(?s)```.*?```"#, " đoạn mã "),
            (#"`([^`]+)`"#, "$1"),
            (#"\[([^\]]+)\]\((https?://[^\)]+)\)"#, "$1"),
            (#"https?://\S+"#, ""),
            (#"\[\[ACTION:[^\]]+\]\]"#, ""),
            (#"\*\*([^*]+)\*\*"#, "$1"),
            (#"__([^_]+)__"#, "$1"),
            (#"(?m)^\s{0,3}#{1,6}\s*"#, ""),
            (#"(?m)^\s*[-*]\s+"#, ""),
            (#"(?m)^\s*[•⚡✓🚀🎙🌐🔍🎨🌙🧹🍅⏱📸📋☕🪞⏭⏮⏯🧮]\s*"#, ""),
            (#"\*([^*]+)\*"#, "$1")
        ]
        for (pat, tpl) in patterns {
            if let rx = try? NSRegularExpression(pattern: pat) {
                s = rx.stringByReplacingMatches(
                    in: s,
                    range: NSRange(location: 0, length: (s as NSString).length),
                    withTemplate: tpl
                )
            }
        }

        // Remove emoji / pictograph scalars while keeping Vietnamese letters, numbers, and punctuation
        let filteredScalars = s.unicodeScalars.filter { scalar in
            if scalar.properties.isEmojiPresentation || scalar.properties.generalCategory == .otherSymbol {
                return false
            }
            return true
        }
        s = String(String.UnicodeScalarView(filteredScalars))

        // Collapse newlines into natural pauses and deduplicate whitespace
        s = s.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n+", with: ". ", options: .regularExpression)
            .replacingOccurrences(of: #"\.\s*\."#, with: ".", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return s
    }

    public nonisolated static func detectPrimaryLanguage(_ text: String) -> String {
        let vietMarkers = CharacterSet(charactersIn: "ăâđêôơưĂÂĐÊÔƠƯáàảãạấầẩẫậắằẳẵặéèẻẽẹếềểễệíìỉĩịóòỏõọốồổỗộớờởỡợúùủũụứừửữựýỳỷỹỵ")
        let viCount = text.unicodeScalars.filter { vietMarkers.contains($0) }.count
        if viCount >= 2 { return "vi-VN" }
        let lower = text.lowercased()
        let viWords = [" xin chào", "cảm ơn", "hôm nay", "không", "mình", "bạn ", "được"]
        if viWords.contains(where: { lower.contains($0) }) { return "vi-VN" }
        return "en-US"
    }

    public nonisolated static func splitTextIntoSpeechChunks(_ text: String, maxLength: Int = 175) -> [String] {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return [] }
        if clean.count <= maxLength { return [clean] }

        var chunks: [String] = []
        var remaining = clean[...]
        while !remaining.isEmpty {
            if remaining.count <= maxLength {
                chunks.append(String(remaining).trimmingCharacters(in: .whitespacesAndNewlines))
                break
            }
            let endIdx = remaining.index(remaining.startIndex, offsetBy: maxLength)
            let window = remaining[..<endIdx]
            let splitIdx =
                window.lastIndex(where: { ".!?;".contains($0) }).map { remaining.index(after: $0) }
                ?? window.lastIndex(where: { ",:".contains($0) }).map { remaining.index(after: $0) }
                ?? window.lastIndex(where: { $0 == " " })
                ?? endIdx
            let piece = String(remaining[..<splitIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty { chunks.append(piece) }
            remaining = remaining[splitIdx...].drop(while: { $0 == " " })
        }
        return chunks
    }
}
