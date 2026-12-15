import Foundation
import AppKit
import Combine
@preconcurrency import AVFoundation
@preconcurrency import Speech
import ApplicationServices

public enum SkyAIProvider: String, CaseIterable, Identifiable, Sendable {
    case gemini
    case openai
    case ollama
    case custom

    public var id: String { rawValue }

    @MainActor
    public var displayName: String {
        switch self {
        case .gemini: return "Google Gemini (Có Key Free)"
        case .openai: return "OpenAI ChatGPT"
        case .ollama: return "Ollama Local (Offline)"
        case .custom: return "Custom API (DeepSeek / Groq / OpenRouter)"
        }
    }

    public var defaultModel: String {
        switch self {
        case .gemini: return "gemini-2.5-flash"
        case .openai: return "gpt-4o-mini"
        case .ollama: return "llama3.2"
        case .custom: return "deepseek-chat"
        }
    }

    public var defaultEndpoint: String {
        switch self {
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta"
        case .openai: return "https://api.openai.com/v1/chat/completions"
        case .ollama: return "http://127.0.0.1:11434/api/chat"
        case .custom: return "https://api.deepseek.com/chat/completions"
        }
    }
}

public enum SkyAIWritingPreset: String, CaseIterable, Identifiable, Sendable {
    case summarize
    case rewrite
    case reply
    case translate
    case explain

    public var id: String { rawValue }

    @MainActor
    public var label: String {
        switch self {
        case .summarize: return tr("Tóm tắt", "Summarize")
        case .rewrite: return tr("Viết lại", "Rewrite")
        case .reply: return tr("Gợi ý đáp", "Reply")
        case .translate: return tr("Dịch chuẩn", "Translate")
        case .explain: return tr("Đây là gì?", "Explain")
        }
    }

    public var icon: String {
        switch self {
        case .summarize: return "text.alignleft"
        case .rewrite: return "wand.and.stars"
        case .reply: return "arrowshape.turn.up.left.fill"
        case .translate: return "globe"
        case .explain: return "questionmark.circle.fill"
        }
    }

    public var instruction: String {
        switch self {
        case .summarize:
            return "Hãy tóm tắt ngắn gọn nội dung sau bằng Tiếng Việt theo các gạch đầu dòng rõ ý chính (tối đa 5 ý):"
        case .rewrite:
            return "Hãy viết lại đoạn văn sau cho tự nhiên, mượt mà, lịch sự và chuyên nghiệp hơn (chỉ trả về bản đã viết lại, giữ đúng ngôn ngữ gốc):"
        case .reply:
            return "Dựa vào tin nhắn/email sau, hãy soạn 1 câu trả lời ngắn gọn, lịch sự và tự nhiên (chỉ trả về nội dung trả lời để người dùng gửi ngay):"
        case .translate:
            return "Hãy dịch tự nhiên, sát nghĩa sang Tiếng Việt (nếu văn bản gốc đã là Tiếng Việt thì dịch sang Tiếng Anh tự nhiên). Chỉ trả về bản dịch:"
        case .explain:
            return "Hãy giải thích dễ hiểu bằng Tiếng Việt đây là gì, ý nghĩa và cách xử lý (nếu là lỗi hoặc thuật ngữ kỹ thuật):"
        }
    }
}

/// Hybrid Pro AI Copilot for SkyMyMac:
/// - Tier 1 (Zero-Setup Offline 0ms): Local macOS/SkyMyMac voice & text command router + fast calculator + web fallback.
/// - Tier 2 (Multimodal Cloud/Local AI): Gemini / OpenAI / Ollama / Custom API with Screen Vision, Browser Page Summary,
///   Selected-Text Writing Tools (Replace Selection), Voice-to-Text (`Speech.framework`), and Multi-Action Tool Calling.
@MainActor
public final class SkyAIManager: ObservableObject, SkyModule {
    public static let shared = SkyAIManager()
    public let moduleID = "sky_ai"

    private enum Keys {
        static let provider = "skymymac_ai_provider"
        static let apiKey = "skymymac_ai_api_key"
        static let model = "skymymac_ai_model"
        static let endpoint = "skymymac_ai_endpoint"
    }

    @Published public var provider: SkyAIProvider {
        didSet {
            UserDefaults.standard.set(provider.rawValue, forKey: Keys.provider)
            if modelName.isEmpty || SkyAIProvider.allCases.map(\.defaultModel).contains(modelName) {
                modelName = provider.defaultModel
            }
            if customEndpoint.isEmpty || SkyAIProvider.allCases.map(\.defaultEndpoint).contains(customEndpoint) {
                customEndpoint = provider.defaultEndpoint
            }
        }
    }

    @Published public var apiKey: String {
        didSet { UserDefaults.standard.set(apiKey, forKey: Keys.apiKey) }
    }

    @Published public var modelName: String {
        didSet { UserDefaults.standard.set(modelName, forKey: Keys.model) }
    }

    @Published public var customEndpoint: String {
        didSet { UserDefaults.standard.set(customEndpoint, forKey: Keys.endpoint) }
    }

    @Published public var promptText: String = ""
    @Published public private(set) var lastResponse: String = ""
    @Published public private(set) var actionFeedback: String? = nil
    @Published public private(set) var isThinking: Bool = false
    @Published public private(set) var isListening: Bool = false
    @Published public private(set) var voiceLevel: CGFloat = 0.0
    @Published public private(set) var isSpeaking: Bool = false
    @Published public private(set) var needsApiKeyHint: Bool = false
    @Published public private(set) var attachedContextLabel: String? = nil
    @Published public private(set) var attachedScreenJPEG: Data? = nil
    @Published public private(set) var attachedScreenPreview: NSImage? = nil
    @Published public private(set) var attachedTextContext: String? = nil

    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var speechSilenceWork: DispatchWorkItem?
    private let synthesizer = AVSpeechSynthesizer()
    private var activeURLTask: Task<Void, Never>?

    public var hasConfiguredAI: Bool {
        if provider == .ollama { return true }
        return !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private init() {
        let rawProv = UserDefaults.standard.string(forKey: Keys.provider) ?? ""
        let prov = SkyAIProvider(rawValue: rawProv) ?? .gemini
        self.provider = prov
        self.apiKey = UserDefaults.standard.string(forKey: Keys.apiKey) ?? ""
        self.modelName = UserDefaults.standard.string(forKey: Keys.model) ?? prov.defaultModel
        self.customEndpoint = UserDefaults.standard.string(forKey: Keys.endpoint) ?? prov.defaultEndpoint
    }

    public func start() {}
    public func stop() {
        stopListening()
        synthesizer.stopSpeaking(at: .immediate)
        activeURLTask?.cancel()
    }

    public func clearSession() {
        activeURLTask?.cancel()
        stopListening()
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
        isThinking = false
        promptText = ""
        lastResponse = ""
        actionFeedback = nil
        needsApiKeyHint = false
        clearAttachments()
    }

    public func clearAttachments() {
        attachedContextLabel = nil
        attachedScreenJPEG = nil
        attachedScreenPreview = nil
        attachedTextContext = nil
    }

    // MARK: - Voice Recognition (Apple Speech.framework + Live Mic Meter)

    public func toggleVoiceListening() {
        if isListening {
            stopListening()
            if !promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                submitCurrentPrompt()
            }
        } else {
            startListening()
        }
    }

    public func startListening() {
        SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard authStatus == .authorized else {
                    self.actionFeedback = tr("Hãy cấp quyền Nhận diện giọng nói (Speech) trong Cài đặt hệ thống.", "Please grant Speech Recognition permission in System Settings.")
                    return
                }
                self.beginAudioRecognitionSession()
            }
        }
    }

    private func beginAudioRecognitionSession() {
        stopListening()
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "vi-VN")) ?? SFSpeechRecognizer()
        guard let recognizer, recognizer.isAvailable else {
            actionFeedback = tr("Trình nhận diện giọng nói chưa sẵn sàng.", "Speech recognizer unavailable.")
            return
        }

        let engine = AVAudioEngine()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true

        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            request.append(buffer)
            if let chData = buffer.floatChannelData?[0] {
                let frames = Int(buffer.frameLength)
                if frames > 0 {
                    var sum: Float = 0
                    for i in stride(from: 0, to: frames, by: 8) {
                        sum += chData[i] * chData[i]
                    }
                    let rms = sqrt(sum / Float(max(1, frames / 8)))
                    let level = CGFloat(min(1.0, max(0.05, rms * 14.0)))
                    Task { @MainActor [weak self] in
                        self?.voiceLevel = level
                    }
                }
            }
        }

        do {
            engine.prepare()
            try engine.start()
        } catch {
            actionFeedback = tr("Không thể mở Micro: \(error.localizedDescription)", "Could not open Microphone: \(error.localizedDescription)")
            return
        }

        self.audioEngine = engine
        self.recognitionRequest = request
        self.isListening = true
        self.actionFeedback = tr("🎙 Đang nghe... nói xong dừng 1.5s hoặc bấm gửi", "🎙 Listening... pause or press Enter")

        self.recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let result {
                    let transcript = result.bestTranscription.formattedString
                    if !transcript.isEmpty {
                        self.promptText = transcript
                        self.resetSilenceAutoSubmitTimer()
                    }
                    if result.isFinal {
                        self.stopListening()
                        if !self.promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            self.submitCurrentPrompt()
                        }
                    }
                }
                if error != nil && self.isListening {
                    self.stopListening()
                }
            }
        }
    }

    private func resetSilenceAutoSubmitTimer() {
        speechSilenceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isListening else { return }
                self.stopListening()
                if !self.promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.submitCurrentPrompt()
                }
            }
        }
        speechSilenceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }

    public func stopListening() {
        speechSilenceWork?.cancel()
        speechSilenceWork = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        audioEngine = nil
        if isListening { isListening = false }
        if voiceLevel != 0 { voiceLevel = 0 }
    }

    // MARK: - Context Capture: Screen Vision, Active Browser Tab & Selected Text

    public func attachCurrentScreen(interactiveRegion: Bool = false) {
        actionFeedback = tr("📸 Đang chụp màn hình để AI quan sát...", "📸 Capturing screen for AI vision...")
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("skyai_vision_\(UUID().uuidString).jpg")
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = interactiveRegion ? ["-i", "-t", "jpg", tmp.path] : ["-x", "-t", "jpg", tmp.path]
            try? p.run()
            p.waitUntilExit()
            defer { try? FileManager.default.removeItem(at: tmp) }
            guard let img = NSImage(contentsOf: tmp),
                  let jpeg = Self.downscaledJPEGData(from: img, maxDimension: 1280, quality: 0.72) else {
                Task { @MainActor [weak self] in
                    self?.actionFeedback = tr("Đã huỷ chụp màn hình.", "Screen capture cancelled.")
                }
                return
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.attachedScreenJPEG = jpeg
                self.attachedScreenPreview = img
                self.attachedContextLabel = tr("📸 Đã đính kèm ảnh màn hình (\(jpeg.count / 1024) KB)", "📸 Screen attached (\(jpeg.count / 1024) KB)")
                self.actionFeedback = nil
            }
        }
    }

    public func attachActiveBrowserPageAndSummarize() {
        isThinking = true
        actionFeedback = tr("🌐 Đang đọc tab trình duyệt đang mở...", "🌐 Reading active browser tab...")
        DispatchQueue.global(qos: .userInitiated).async {
            let tabInfo = Self.queryFrontBrowserTab()
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard let info = tabInfo else {
                    // Fallback: capture screen visually so AI can summarize whatever is open!
                    self.isThinking = false
                    self.captureAndAskDirectly(prompt: "Hãy tóm tắt ngắn gọn nội dung đang hiển thị trên màn hình này bằng Tiếng Việt (tối đa 5 gạch đầu dòng).")
                    return
                }
                self.attachedContextLabel = "🌐 \(info.title)"
                let fetchedText = await Self.fetchCleanWebText(urlString: info.url)
                if let text = fetchedText, text.count >= 160 {
                    self.attachedTextContext = "Tiêu đề trang: \(info.title)\nURL: \(info.url)\n\nNội dung:\n\(text)"
                    self.promptText = tr("Tóm tắt trang web này giúp tôi", "Summarize this webpage")
                    self.isThinking = false
                    self.submitCurrentPrompt()
                } else {
                    // Login-walled site (Facebook, Gmail, Notion, etc.) -> auto Vision capture!
                    self.isThinking = false
                    self.captureAndAskDirectly(prompt: "Trang đang mở: \(info.title) (\(info.url)). Hãy nhìn ảnh màn hình và tóm tắt ngắn gọn nội dung chính bằng Tiếng Việt:")
                }
            }
        }
    }

    public func attachSelectionOrClipboard() {
        let text = Self.readFocusedSelectionOrClipboard()
        guard !text.isEmpty else {
            actionFeedback = tr("Chưa thấy văn bản đang bôi đen hoặc trong Clipboard.", "No selected text or clipboard text found.")
            return
        }
        attachedTextContext = text
        let preview = text.replacingOccurrences(of: "\n", with: " ").prefix(42)
        attachedContextLabel = "📋 \"\(preview)\(text.count > 42 ? "…" : "")\""
        actionFeedback = nil
    }

    public func runWritingPreset(_ preset: SkyAIWritingPreset) {
        if attachedTextContext == nil && attachedScreenJPEG == nil {
            let sel = Self.readFocusedSelectionOrClipboard()
            if !sel.isEmpty {
                attachedTextContext = sel
                let preview = sel.replacingOccurrences(of: "\n", with: " ").prefix(42)
                attachedContextLabel = "📋 \"\(preview)\(sel.count > 42 ? "…" : "")\""
            } else if preset == .explain {
                // "Đây là gì?" with no selection -> look at the screen!
                captureAndAskDirectly(prompt: preset.instruction)
                return
            }
        }

        // Fast zero-key fallback for Translate preset if no API key configured
        if preset == .translate && !hasConfiguredAI, let txt = attachedTextContext {
            isThinking = true
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let res = await QuickTranslateManager.shared.translate(txt, preferredTarget: "vi") {
                    self.lastResponse = res.translatedText
                    self.actionFeedback = tr("✓ Dịch nhanh miễn phí (không cần API Key)", "✓ Free instant translation")
                } else {
                    self.needsApiKeyHint = true
                }
                self.isThinking = false
            }
            return
        }

        promptText = preset.instruction
        submitCurrentPrompt()
    }

    private func captureAndAskDirectly(prompt: String) {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("skyai_auto_\(UUID().uuidString).jpg")
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-x", "-t", "jpg", tmp.path]
            try? p.run()
            p.waitUntilExit()
            defer { try? FileManager.default.removeItem(at: tmp) }
            let img = NSImage(contentsOf: tmp)
            let jpeg = img.flatMap { Self.downscaledJPEGData(from: $0, maxDimension: 1280, quality: 0.72) }
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let img, let jpeg {
                    self.attachedScreenPreview = img
                    self.attachedScreenJPEG = jpeg
                    self.attachedContextLabel = tr("📸 Ảnh màn hình hiện tại", "📸 Current Screen")
                }
                self.promptText = prompt
                self.submitCurrentPrompt()
            }
        }
    }

    // MARK: - Replace Selection & Text-to-Speech

    public func copyLastResponse() {
        guard !lastResponse.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lastResponse, forType: .string)
        actionFeedback = tr("✓ Đã chép vào Clipboard", "✓ Copied to Clipboard")
    }

    public func replaceSelectionWithLastResponse() {
        guard !lastResponse.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lastResponse, forType: .string)
        DynamicIslandManager.shared.showSkyAI = false
        // Brief delay so focus returns to user's editor/browser input field, then post Cmd+V
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            let src = CGEventSource(stateID: .hidSystemState)
            let vDown = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: true)
            vDown?.flags = .maskCommand
            let vUp = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: false)
            vUp?.flags = .maskCommand
            vDown?.post(tap: .cghidEventTap)
            vUp?.post(tap: .cghidEventTap)
        }
    }

    public func toggleSpeakLastResponse() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
            isSpeaking = false
            return
        }
        guard !lastResponse.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: lastResponse)
        utterance.voice = AVSpeechSynthesisVoice(language: "vi-VN") ?? AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = 0.50
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    public func openInWebChatGPT() {
        let combined = buildCombinedUserPrompt()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(combined, forType: .string)
        if let encoded = combined.prefix(1500).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: "https://chatgpt.com/?q=\(encoded)") {
            NSWorkspace.shared.open(url)
        }
    }

    public func openInWebGemini() {
        let combined = buildCombinedUserPrompt()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(combined, forType: .string)
        if let url = URL(string: "https://gemini.google.com/app") {
            NSWorkspace.shared.open(url)
        }
    }

    public func openFreeGeminiKeyPage() {
        if let url = URL(string: "https://aistudio.google.com/apikey") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Main Hybrid Submission Router (Tier 1 Offline -> Tier 2 Multimodal AI)

    public func submitCurrentPrompt() {
        let query = promptText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty || attachedScreenJPEG != nil || attachedTextContext != nil else { return }

        needsApiKeyHint = false
        actionFeedback = nil

        // Tier 1: Zero-latency local system command & math router (only when no screen/text attachment is explicitly queued for AI Q&A)
        if attachedScreenJPEG == nil && attachedTextContext == nil {
            if let localResult = tryExecuteLocalCommand(query) {
                lastResponse = localResult
                actionFeedback = tr("⚡ Đã thực thi tức thì (Offline)", "⚡ Executed locally (0ms)")
                DynamicIslandManager.shared.updateWindowGeometryPublic(animated: true)
                return
            }
            if let mathAns = Self.evaluateSimpleMath(query) {
                lastResponse = "\(query) = **\(mathAns)**"
                actionFeedback = tr("🧮 Tính toán tức thì", "🧮 Instant Math")
                DynamicIslandManager.shared.updateWindowGeometryPublic(animated: true)
                return
            }
        }

        // Auto-attach screen if user asks "đây là gì" / "màn hình" without attaching manually
        let lower = query.lowercased()
        if attachedScreenJPEG == nil && attachedTextContext == nil &&
            (lower.contains("đây là gì") || lower.contains("trên màn hình") || lower.contains("nhìn màn hình") || lower.contains("what is on my screen") || lower.contains("what is this")) {
            captureAndAskDirectly(prompt: query)
            return
        }

        // If no AI key configured (and not Ollama), give clean 1-click web handoff + Free Key guide
        if !hasConfiguredAI {
            needsApiKeyHint = true
            lastResponse = tr(
                "Chưa nhập API Key để AI trả lời trực tiếp trong Tai Thỏ.\n• Bấm «Lấy Gemini Key Free» (miễn phí 30 giây) để dán vào mục SkyAI trong Tab Tiện ích.\n• Hoặc bấm «Mở ChatGPT / Gemini Web» để gửi ngay câu hỏi này!",
                "No AI API Key configured yet.\n• Click 'Get Free Gemini Key' (30s) and paste in Tools → SkyAI.\n• Or click 'Open ChatGPT / Gemini Web' to send this prompt now!"
            )
            DynamicIslandManager.shared.updateWindowGeometryPublic(animated: true)
            return
        }

        // Tier 2: Multimodal AI API call with Tool Calling
        let userPrompt = buildCombinedUserPrompt()
        let imageJPEG = attachedScreenJPEG
        let prov = provider
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = modelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? prov.defaultModel : modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        let endpoint = customEndpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? prov.defaultEndpoint : customEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)

        activeURLTask?.cancel()
        isThinking = true
        lastResponse = ""

        activeURLTask = Task { [weak self] in
            do {
                let rawReply = try await Self.callAIProvider(
                    provider: prov,
                    apiKey: key,
                    model: model,
                    endpoint: endpoint,
                    prompt: userPrompt,
                    imageJPEG: imageJPEG
                )
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self else { return }
                    let (cleanedText, executedNotes) = self.extractAndRunAIToolTags(from: rawReply)
                    self.lastResponse = cleanedText
                    if !executedNotes.isEmpty {
                        self.actionFeedback = "⚡ " + executedNotes.joined(separator: " • ")
                    }
                    self.isThinking = false
                    DynamicIslandManager.shared.updateWindowGeometryPublic(animated: true)
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self else { return }
                    self.lastResponse = tr("Lỗi kết nối AI: \(error.localizedDescription)", "AI Error: \(error.localizedDescription)")
                    self.isThinking = false
                    DynamicIslandManager.shared.updateWindowGeometryPublic(animated: true)
                }
            }
        }
    }

    private func buildCombinedUserPrompt() -> String {
        var parts: [String] = []
        let q = promptText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty { parts.append(q) }
        if let ctx = attachedTextContext, !ctx.isEmpty {
            parts.append("\n---\n\(ctx.prefix(8000))")
        }
        return parts.joined(separator: "\n")
    }

    // MARK: - Tier 1 Local System Action Router (0ms Offline)

    public func tryExecuteLocalCommand(_ raw: String) -> String? {
        let lower = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let firstNum = Self.extractFirstInt(from: lower)

        // Charge limit
        if (lower.contains("khóa sạc") || lower.contains("khoa sac") || lower.contains("charge limit") || lower.contains("giới hạn sạc")),
           let pct = firstNum, pct >= 50 && pct <= 100 {
            BatteryManager.shared.chargeLimit = pct
            BatteryManager.shared.isChargeLimitEnabled = true
            return tr("✓ Đã đặt khóa sạc tối ưu ở \(pct)%.", "✓ Battery charge limit set to \(pct)%.")
        }

        // Brightness
        if lower.contains("độ sáng") || lower.contains("do sang") || lower.contains("brightness") || lower.contains("màn hình sáng") {
            if let pct = firstNum, pct >= 5 && pct <= 100 {
                if let primary = DisplayManager.shared.monitors.first {
                    DisplayManager.shared.setBrightness(Double(pct) / 100.0, for: primary.id)
                    return tr("✓ Đã chỉnh độ sáng màn hình về \(pct)%.", "✓ Display brightness set to \(pct)%.")
                }
            }
        }

        // Countdown timer / Pomodoro
        if lower.contains("pomodoro") {
            DynamicIslandManager.shared.startPomodoro()
            return tr("🍅 Đã bắt đầu phiên Pomodoro 25 phút trên Tai Thỏ!", "🍅 Pomodoro 25m timer started!")
        }
        if (lower.contains("hẹn giờ") || lower.contains("hen gio") || lower.contains("đếm ngược") || lower.contains("timer")),
           let mins = firstNum, mins >= 1 && mins <= 240 {
            DynamicIslandManager.shared.startCountdown(minutes: mins)
            return tr("⏱ Đã đặt đồng hồ đếm ngược \(mins) phút trên Tai Thỏ.", "⏱ Started \(mins)-minute countdown on SkyIsland.")
        }

        // Mic mute
        if lower.contains("tắt mic") || lower.contains("tat mic") || lower.contains("mute mic") {
            if !AudioDeviceManager.shared.isMicMuted { AudioDeviceManager.shared.toggleMicMute() }
            return tr("🎙 Đã tắt Micro toàn hệ thống.", "🎙 Microphone muted.")
        }
        if lower.contains("bật mic") || lower.contains("bat mic") || lower.contains("unmute mic") {
            if AudioDeviceManager.shared.isMicMuted { AudioDeviceManager.shared.toggleMicMute() }
            return tr("🎙 Đã bật lại Micro.", "🎙 Microphone unmuted.")
        }

        // Caffeinate
        if lower.contains("bật giữ sáng") || lower.contains("chống ngủ") || lower.contains("bat giu sang") || lower.contains("caffeinate on") {
            CaffeinateManager.shared.enable()
            return tr("☕ Đã bật Giữ sáng màn hình (Chống ngủ).", "☕ Keep Awake (Caffeinate) enabled.")
        }
        if lower.contains("tắt giữ sáng") || lower.contains("tat giu sang") || lower.contains("caffeinate off") {
            CaffeinateManager.shared.disable()
            return tr("☕ Đã tắt chế độ Giữ sáng màn hình.", "☕ Keep Awake disabled.")
        }

        // Notch Mirror camera
        if lower.contains("mở gương") || lower.contains("soi gương") || lower.contains("mở cam") || lower.contains("mirror") {
            DynamicIslandManager.shared.showMirror = true
            return tr("🪞 Đã bật Gương soi Camera trên Tai Thỏ!", "🪞 Notch Mirror camera opened!")
        }

        // Media controls
        if lower == "chuyển bài" || lower == "bài tiếp" || lower == "next" || lower == "next song" {
            DynamicIslandManager.shared.nextTrack()
            return tr("⏭ Đã chuyển sang bài tiếp theo.", "⏭ Skipped to next track.")
        }
        if lower == "bài trước" || lower == "previous" {
            DynamicIslandManager.shared.previousTrack()
            return tr("⏮ Đã quay lại bài trước.", "⏮ Previous track.")
        }
        if lower == "tạm dừng nhạc" || lower == "dừng nhạc" || lower == "phát nhạc" || lower == "pause" || lower == "play" {
            DynamicIslandManager.shared.togglePlayPause()
            return tr("⏯ Đã chuyển trạng thái phát nhạc.", "⏯ Toggled playback.")
        }

        // Quick tools
        if lower.contains("chụp dịch") || lower.contains("quét dịch") || lower.contains("ocr dịch") {
            ScreenOCRManager.shared.captureInteractiveAndTranslate()
            return tr("🌐 Đang mở vùng quét OCR + Dịch...", "🌐 Launching OCR + Translate...")
        }
        if lower.contains("quét ocr") || lower.contains("bóc chữ") {
            ScreenOCRManager.shared.captureInteractiveAndRecognize()
            return tr("🔍 Đang mở vùng bóc chữ OCR...", "🔍 Launching Screen OCR...")
        }
        if lower.contains("chấm màu") || lower.contains("lấy mã màu") {
            ColorPickerManager.shared.pickScreenColor()
            return tr("🎨 Đang mở kính lúp chấm mã màu #HEX...", "🎨 Launching #HEX Color Picker...")
        }
        if lower.contains("tắt màn hình") || lower.contains("sleep display") {
            QuickActionsManager.shared.sleepDisplayNow()
            return tr("🌙 Đang tắt màn hình...", "🌙 Putting display to sleep...")
        }
        if lower.contains("làm sạch dns") || lower.contains("flush dns") {
            QuickActionsManager.shared.flushDNSCache()
            return tr("🌐 Đã làm sạch bộ nhớ đệm DNS.", "🌐 DNS cache flushed.")
        }
        if lower.contains("dọn rác") || lower.contains("quét rác") {
            SystemCleanerManager.shared.scanJunk()
            DisplayManager.shared.selectedMainTab = 4
            return tr("🧹 Đang quét rác hệ thống trong tab Dọn dẹp...", "🧹 Scanning system junk...")
        }
        if lower.hasPrefix("mở ") || lower.hasPrefix("open ") {
            let appQuery = raw.dropFirst(lower.hasPrefix("mở ") ? 3 : 5).trimmingCharacters(in: .whitespacesAndNewlines)
            if !appQuery.isEmpty && Self.launchAppByName(appQuery) {
                return tr("🚀 Đã mở ứng dụng \(appQuery).", "🚀 Launched \(appQuery).")
            }
        }
        return nil
    }

    private func extractAndRunAIToolTags(from raw: String) -> (String, [String]) {
        var clean = raw
        var notes: [String] = []
        let pattern = #"\[\[ACTION:([a-z_]+)(?::([^\]]+))?\]\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return (raw, []) }
        let ns = raw as NSString
        let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
        for m in matches {
            let cmd = ns.substring(with: m.range(at: 1))
            let arg = m.range(at: 2).location != NSNotFound ? ns.substring(with: m.range(at: 2)) : ""
            switch cmd {
            case "charge_limit":
                if let pct = Int(arg), pct >= 50, pct <= 100 {
                    BatteryManager.shared.chargeLimit = pct
                    BatteryManager.shared.isChargeLimitEnabled = true
                    notes.append("Khóa sạc \(pct)%")
                }
            case "timer":
                if let mins = Int(arg), mins >= 1, mins <= 240 {
                    DynamicIslandManager.shared.startCountdown(minutes: mins)
                    notes.append("Hẹn giờ \(mins)p")
                }
            case "brightness":
                if let pct = Int(arg), pct >= 5, pct <= 100, let mon = DisplayManager.shared.monitors.first {
                    DisplayManager.shared.setBrightness(Double(pct) / 100.0, for: mon.id)
                    notes.append("Độ sáng \(pct)%")
                }
            case "mic_mute":
                if !AudioDeviceManager.shared.isMicMuted { AudioDeviceManager.shared.toggleMicMute() }
                notes.append("Tắt Mic")
            case "caffeinate_on":
                CaffeinateManager.shared.enable()
                notes.append("Bật Giữ sáng")
            case "open_mirror":
                DynamicIslandManager.shared.showMirror = true
                notes.append("Mở Gương")
            case "sleep_display":
                QuickActionsManager.shared.sleepDisplayNow()
                notes.append("Tắt màn hình")
            default:
                break
            }
        }
        clean = regex.stringByReplacingMatches(in: clean, range: NSRange(location: 0, length: (clean as NSString).length), withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (clean, notes)
    }

    // MARK: - Network AI Client (Gemini / OpenAI / Ollama / Custom)

    private nonisolated static let systemPrompt = """
    Bạn là SkyAI — trợ lý tích hợp ngay trên Tai Thỏ Dynamic Island của SkyMyMac.
    Trả lời cực kỳ súc tích, rõ ràng, đúng trọng tâm bằng Tiếng Việt (trừ khi người dùng yêu cầu ngôn ngữ khác).
    Nếu người dùng yêu cầu thực hiện thao tác trên máy Mac (có thể gộp nhiều lệnh), hãy đính kèm thẻ lệnh tương ứng ở cuối câu trả lời:
    [[ACTION:charge_limit:80]], [[ACTION:timer:25]], [[ACTION:brightness:50]], [[ACTION:mic_mute]], [[ACTION:caffeinate_on]], [[ACTION:open_mirror]], [[ACTION:sleep_display]].
    """

    private nonisolated static func callAIProvider(
        provider: SkyAIProvider,
        apiKey: String,
        model: String,
        endpoint: String,
        prompt: String,
        imageJPEG: Data?
    ) async throws -> String {
        switch provider {
        case .gemini:
            return try await callGemini(apiKey: apiKey, model: model, baseURL: endpoint, prompt: prompt, imageJPEG: imageJPEG)
        case .ollama:
            return try await callOllama(model: model, endpoint: endpoint, prompt: prompt, imageJPEG: imageJPEG)
        case .openai, .custom:
            return try await callOpenAICompatible(apiKey: apiKey, model: model, endpoint: endpoint, prompt: prompt, imageJPEG: imageJPEG)
        }
    }

    private nonisolated static func callGemini(apiKey: String, model: String, baseURL: String, prompt: String, imageJPEG: Data?) async throws -> String {
        let trimmedBase = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
        guard let url = URL(string: "\(trimmedBase)/models/\(model):generateContent?key=\(apiKey)") else {
            throw NSError(domain: "SkyAI", code: -1, userInfo: [NSLocalizedDescriptionKey: "URL Gemini không hợp lệ."])
        }
        var parts: [[String: Any]] = [["text": prompt]]
        if let jpeg = imageJPEG {
            parts.append([
                "inline_data": [
                    "mime_type": "image/jpeg",
                    "data": jpeg.base64EncodedString()
                ]
            ])
        }
        let body: [String: Any] = [
            "system_instruction": ["parts": [["text": systemPrompt]]],
            "contents": [["role": "user", "parts": parts]],
            "generationConfig": ["temperature": 0.4, "maxOutputTokens": 900]
        ]
        var req = URLRequest(url: url, timeoutInterval: 35)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let msg = parseErrorMessage(from: data) ?? "HTTP \(http.statusCode)"
            throw NSError(domain: "SkyAI", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let respParts = content["parts"] as? [[String: Any]] else {
            throw NSError(domain: "SkyAI", code: -2, userInfo: [NSLocalizedDescriptionKey: "Phản hồi Gemini trống."])
        }
        return respParts.compactMap { $0["text"] as? String }.joined()
    }

    private nonisolated static func callOpenAICompatible(apiKey: String, model: String, endpoint: String, prompt: String, imageJPEG: Data?) async throws -> String {
        guard let url = URL(string: endpoint) else {
            throw NSError(domain: "SkyAI", code: -1, userInfo: [NSLocalizedDescriptionKey: "Endpoint không hợp lệ."])
        }
        let userContent: Any
        if let jpeg = imageJPEG {
            userContent = [
                ["type": "text", "text": prompt],
                ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(jpeg.base64EncodedString())"]]
            ]
        } else {
            userContent = prompt
        }
        let body: [String: Any] = [
            "model": model,
            "temperature": 0.4,
            "max_tokens": 900,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userContent]
            ]
        ]
        var req = URLRequest(url: url, timeoutInterval: 35)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let msg = parseErrorMessage(from: data) ?? "HTTP \(http.statusCode)"
            throw NSError(domain: "SkyAI", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let text = message["content"] as? String else {
            throw NSError(domain: "SkyAI", code: -2, userInfo: [NSLocalizedDescriptionKey: "Phản hồi AI trống."])
        }
        return text
    }

    private nonisolated static func callOllama(model: String, endpoint: String, prompt: String, imageJPEG: Data?) async throws -> String {
        guard let url = URL(string: endpoint) else {
            throw NSError(domain: "SkyAI", code: -1, userInfo: [NSLocalizedDescriptionKey: "URL Ollama không hợp lệ."])
        }
        var userMsg: [String: Any] = ["role": "user", "content": prompt]
        if let jpeg = imageJPEG {
            userMsg["images"] = [jpeg.base64EncodedString()]
        }
        let body: [String: Any] = [
            "model": model,
            "stream": false,
            "messages": [
                ["role": "system", "content": systemPrompt],
                userMsg
            ]
        ]
        var req = URLRequest(url: url, timeoutInterval: 60)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "SkyAI", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Ollama lỗi HTTP \(http.statusCode) — kiểm tra Ollama đã chạy và đã kéo model \(model) chưa."])
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let msg = json["message"] as? [String: Any],
              let content = msg["content"] as? String else {
            throw NSError(domain: "SkyAI", code: -2, userInfo: [NSLocalizedDescriptionKey: "Phản hồi Ollama không hợp lệ."])
        }
        return content
    }

    private nonisolated static func parseErrorMessage(from data: Data) -> String? {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let err = json["error"] as? [String: Any],
           let msg = err["message"] as? String {
            return msg
        }
        return nil
    }

    // MARK: - Helpers (Math, Selection, Browser Tab, HTML Strip, Image Downscale)

    public nonisolated static func evaluateSimpleMath(_ raw: String) -> String? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: ",", with: ".")
        let allowed = CharacterSet(charactersIn: "0123456789.+-*/() ")
        guard cleaned.rangeOfCharacter(from: allowed.inverted) == nil,
              cleaned.contains(where: { "+-*/".contains($0) }),
              cleaned.contains(where: { $0.isNumber }) else { return nil }
        let expr = NSExpression(format: cleaned)
        guard let num = expr.expressionValue(with: nil, context: nil) as? NSNumber else { return nil }
        let val = num.doubleValue
        guard val.isFinite else { return nil }
        if val.rounded() == val && abs(val) < 1e12 {
            return String(format: "%.0f", val)
        }
        return String(format: "%.4g", val)
    }

    private nonisolated static func extractFirstInt(from text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"\d+"#),
              let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) else { return nil }
        return Int((text as NSString).substring(with: m.range))
    }

    private nonisolated static func launchAppByName(_ name: String) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-a", name]
        p.standardError = Pipe()
        do {
            try p.run()
            p.waitUntilExit()
            return p.terminationStatus == 0
        } catch {
            return false
        }
    }

    private static func readFocusedSelectionOrClipboard() -> String {
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
           let focused = focusedRef {
            var selRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(focused as! AXUIElement, kAXSelectedTextAttribute as CFString, &selRef) == .success,
               let sel = selRef as? String, !sel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return sel.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return (NSPasteboard.general.string(forType: .string) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func queryFrontBrowserTab() -> (title: String, url: String)? {
        let script = """
        set browsers to {"Google Chrome", "Microsoft Edge", "Arc", "Brave Browser", "Safari"}
        tell application "System Events"
            set frontApp to name of first application process whose frontmost is true
        end tell
        set candidates to {frontApp} & browsers
        repeat with b in candidates
            set bName to b as text
            if application bName is running then
                try
                    if bName is "Safari" then
                        tell application "Safari"
                            if (count of windows) > 0 then
                                return (name of current tab of front window) & "|||" & (URL of current tab of front window)
                            end if
                        end tell
                    else if bName is in {"Google Chrome", "Microsoft Edge", "Arc", "Brave Browser"} then
                        tell application bName
                            if (count of windows) > 0 then
                                return (title of active tab of front window) & "|||" & (URL of active tab of front window)
                            end if
                        end tell
                    end if
                end try
            end if
        end repeat
        return ""
        """
        let p = Process()
        let out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        p.standardOutput = out
        p.standardError = Pipe()
        try? p.run()
        p.waitUntilExit()
        let raw = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let parts = raw.components(separatedBy: "|||")
        guard parts.count == 2, !parts[1].isEmpty, parts[1].hasPrefix("http") else { return nil }
        return (title: parts[0], url: parts[1])
    }

    public nonisolated static func stripHTMLToPlainText(_ html: String, maxChars: Int = 6500) -> String {
        var text = html
        let dropPatterns = [
            #"(?is)<script[^>]*>.*?</script>"#,
            #"(?is)<style[^>]*>.*?</style>"#,
            #"(?is)<noscript[^>]*>.*?</noscript>"#,
            #"(?is)<svg[^>]*>.*?</svg>"#
        ]
        for pat in dropPatterns {
            if let rx = try? NSRegularExpression(pattern: pat) {
                text = rx.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: " ")
            }
        }
        if let tagRx = try? NSRegularExpression(pattern: #"<[^>]+>"#) {
            text = tagRx.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: " ")
        }
        let entities = [("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'")]
        for (k, v) in entities { text = text.replacingOccurrences(of: k, with: v) }
        if let wsRx = try? NSRegularExpression(pattern: #"\s+"#) {
            text = wsRx.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: " ")
        }
        return String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxChars))
    }

    private nonisolated static func fetchCleanWebText(urlString: String) async -> String? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return nil
        }
        return stripHTMLToPlainText(html)
    }

    private nonisolated static func downscaledJPEGData(from image: NSImage, maxDimension: CGFloat, quality: CGFloat) -> Data? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let w = CGFloat(cg.width)
        let h = CGFloat(cg.height)
        let scale = min(1.0, maxDimension / max(w, h))
        let dstW = max(1, Int((w * scale).rounded()))
        let dstH = max(1, Int((h * scale).rounded()))
        guard let ctx = CGContext(
            data: nil,
            width: dstW,
            height: dstH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
        guard let scaled = ctx.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: scaled)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: quality])
    }
}
