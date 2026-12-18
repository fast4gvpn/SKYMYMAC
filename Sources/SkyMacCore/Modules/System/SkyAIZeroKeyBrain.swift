import Foundation
import AppKit

#if canImport(FoundationModels)
import FoundationModels
#endif

public struct SkyAISourceLink: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let urlString: String

    public init(title: String, urlString: String) {
        self.id = urlString
        self.title = title
        self.urlString = urlString
    }
}

public struct SkyAIChatMessage: Identifiable, Equatable, Sendable {
    public enum Role: String, Sendable {
        case user
        case assistant
    }

    public let id: UUID
    public let role: Role
    public let text: String
    public let timestamp: Date
    public let badge: String?
    public let sources: [SkyAISourceLink]

    public init(
        id: UUID = UUID(),
        role: Role,
        text: String,
        timestamp: Date = Date(),
        badge: String? = nil,
        sources: [SkyAISourceLink] = []
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.timestamp = timestamp
        self.badge = badge
        self.sources = sources
    }
}

public struct SkyAIZeroKeyReply: Sendable {
    public let text: String
    public let badge: String
    public let sources: [SkyAISourceLink]

    public init(text: String, badge: String, sources: [SkyAISourceLink] = []) {
        self.text = text
        self.badge = badge
        self.sources = sources
    }
}

// MARK: - Apple Intelligence On-Device Bridge (macOS 26+ FoundationModels with safe fallback)

public enum SkyAIAppleIntelligence {
    public enum Status: Equatable, Sendable {
        case available
        case notEnabledInSettings
        case modelNotReady
        case deviceNotEligible
        case olderOS
        case unavailableInCurrentBuildSDK
    }

    public static var status: Status {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .available
            case .unavailable(let reason):
                switch reason {
                case .appleIntelligenceNotEnabled:
                    return .notEnabledInSettings
                case .modelNotReady:
                    return .modelNotReady
                case .deviceNotEligible:
                    return .deviceNotEligible
                @unknown default:
                    return .deviceNotEligible
                }
            }
        }
        return .olderOS
        #else
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return v.majorVersion >= 26 ? .unavailableInCurrentBuildSDK : .olderOS
        #endif
    }

    public static var isAvailableNow: Bool {
        status == .available
    }

    @MainActor
    public static var statusDescription: String {
        switch status {
        case .available:
            return tr("Apple Intelligence trên máy: Sẵn sàng (Miễn phí, Offline)", "On-device Apple Intelligence: Ready (Free, Offline)")
        case .notEnabledInSettings:
            return tr("Apple Intelligence chưa bật trong Cài đặt Mac (đang dùng Zero-Key thông minh)", "Apple Intelligence not enabled in System Settings (using Zero-Key fallback)")
        case .modelNotReady:
            return tr("macOS đang tải mô hình Apple Intelligence...", "macOS is downloading Apple Intelligence model...")
        case .deviceNotEligible:
            return tr("Máy không hỗ trợ Apple Intelligence (đang dùng Zero-Key & Cloud)", "Device not eligible for Apple Intelligence (using Zero-Key & Cloud)")
        case .olderOS:
            return tr("Cần macOS 26+ cho Apple Intelligence (đang dùng Zero-Key & Cloud)", "Requires macOS 26+ for Apple Intelligence (using Zero-Key & Cloud)")
        case .unavailableInCurrentBuildSDK:
            return tr("macOS 26 sẵn sàng — tự động kích hoạt khi build bằng SDK 26 (đang dùng Zero-Key & Ollama/Cloud)", "macOS 26 detected — auto-enables on SDK 26 builds (using Zero-Key & Ollama/Cloud)")
        }
    }

    public static func respond(
        prompt: String,
        systemInstruction: String,
        history: [SkyAIChatMessage]
    ) async throws -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            guard SystemLanguageModel.default.availability == .available else {
                throw NSError(domain: "SkyAI", code: -10, userInfo: [NSLocalizedDescriptionKey: "Apple Intelligence chưa sẵn sàng."])
            }
            let session = LanguageModelSession(instructions: systemInstruction)
            var contextualPrompt = ""
            let recent = history.suffix(6)
            if !recent.isEmpty {
                contextualPrompt += "Ngữ cảnh hội thoại gần đây:\n"
                for msg in recent {
                    let speaker = msg.role == .user ? "Người dùng" : "SkyAI"
                    contextualPrompt += "- \(speaker): \(msg.text.prefix(260))\n"
                }
                contextualPrompt += "\nCâu mới của người dùng:\n"
            }
            contextualPrompt += prompt
            let response = try await session.respond(to: contextualPrompt)
            return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        #endif
        throw NSError(domain: "SkyAI", code: -11, userInfo: [NSLocalizedDescriptionKey: "Apple Intelligence chưa khả dụng trên phiên bản SDK/macOS này."])
    }
}

// MARK: - Zero-Key Conversational, Real-World & Local Telemetry Brain

public enum SkyAIZeroKeyBrain {

    // MARK: Tier 1 — 0ms Offline Small Talk, Time/Lunar, Calendar, Mac Status & Unit Conversions

    @MainActor
    public static func tryAnswerOffline(
        query raw: String,
        includeSmallTalk: Bool = true,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> SkyAIZeroKeyReply? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        let normalized = foldVietnamese(lower)

        // 1. Friendly Small Talk & Conversational Greetings (for Zero-Key mode; let Gemini/Cloud answer creatively when configured!)
        if includeSmallTalk, let chat = trySmallTalk(lower: lower, normalized: normalized, now: now, timeZone: timeZone) {
            return SkyAIZeroKeyReply(text: chat, badge: tr("Trò chuyện Offline", "Offline Chat"))
        }

        // 2. Spoken Math & Practical Unit Conversions (e.g. "15% của 2 triệu 5", "32 độ C sang độ F")
        if let conv = trySpokenMathOrUnitConversion(lower: lower, normalized: normalized) {
            return SkyAIZeroKeyReply(text: conv, badge: tr("Tính toán tức thì", "Instant Math"))
        }

        // 3. Time, Date & Vietnamese Lunar Calendar (Âm lịch)
        if let dateTimeReply = tryDateTimeAndLunar(lower: lower, normalized: normalized, now: now, timeZone: timeZone) {
            return SkyAIZeroKeyReply(text: dateTimeReply, badge: tr("Ngày giờ & Âm lịch", "Clock & Lunar"))
        }

        // 4. Personal Calendar (Today / Tomorrow via EventKit)
        if let calReply = tryCalendarQuery(normalized: normalized) {
            return SkyAIZeroKeyReply(text: calReply, badge: tr("Lịch cá nhân", "Calendar"))
        }

        // 5. Real-time Mac Hardware & System Q&A (Battery, Temp/Fan, CPU/RAM/Top Apps, Bluetooth, Wi-Fi, Music)
        if let macReply = tryMacTelemetryQuery(lower: lower, normalized: normalized) {
            return SkyAIZeroKeyReply(text: macReply, badge: tr("Trạng thái máy Mac", "Live Mac Status"))
        }

        return nil
    }

    // MARK: Tier 1.5 — Zero-Key Free Online Real-World Services (Weather, FX, Translate, News, Wiki)

    /// Answers practical real-world queries using free public APIs with ZERO API Key required.
    /// `allowWikiLookup` can be set to `false` when the user already has a full Cloud/Local LLM configured
    /// so open-ended knowledge questions go to the stronger LLM + Google Search instead.
    public static func tryAnswerFreeOnline(
        query raw: String,
        defaultCity: String = "Hà Nội",
        allowWikiLookup: Bool = true
    ) async -> SkyAIZeroKeyReply? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        let normalized = foldVietnamese(lower)

        // 1. Instant Voice/Text Translation (reuses built-in zero-key QuickTranslateManager)
        if let translated = await tryQuickTranslateIntent(raw: trimmed, lower: lower, normalized: normalized) {
            return translated
        }

        // 2. Live Weather via Open-Meteo (100% Free, Zero API Key)
        if isWeatherQuery(normalized: normalized) {
            if let weather = await fetchLiveWeather(raw: trimmed, normalized: normalized, defaultCity: defaultCity) {
                return weather
            }
        }

        // 3. Live Currency Exchange Rate via open.er-api.com (100% Free, Zero API Key)
        if isExchangeRateQuery(normalized: normalized) {
            if let fx = await fetchLiveExchangeRate(raw: trimmed, normalized: normalized) {
                return fx
            }
        }

        // 4. Live Gold Price (Zero-Key fallback when no Cloud LLM is configured)
        if allowWikiLookup && isGoldPriceQuery(normalized: normalized) {
            if let goldReply = await fetchZeroKeyGoldSummary() {
                return goldReply
            }
        }

        // 5. Daily Vietnamese News Headlines via VnExpress RSS (100% Free, Zero API Key)
        if isNewsQuery(normalized: normalized) {
            if let news = await fetchLatestVietnameseNews() {
                return news
            }
        }

        // 6. Quick Factual Knowledge via Vietnamese Wikipedia REST API (Zero API Key fallback)
        if allowWikiLookup, let topic = extractKnowledgeTopic(raw: trimmed, normalized: normalized) {
            if let wiki = await fetchVietnameseWikipediaSummary(topic: topic) {
                return wiki
            }
        }

        return nil
    }

    /// Detects whether a user prompt is asking about live/current real-world facts (prices, news, sports, events).
    public static func needsLiveWebSearch(for query: String) -> Bool {
        let norm = foldVietnamese(query.lowercased())
        let liveCues = [
            "gia vang", "vang sjc", "vang 9999", "vang nhan", "gia bac", "gia xang", "gia dau",
            "ty gia", "chung khoan", "vn-index", "vnindex", "bitcoin", "btc", "eth", "crypto",
            "thoi tiet", "tin tuc", "tin moi", "hom nay", "hom qua", "moi nhat", "vua qua", "hien nay", "hien tai",
            "ty so", "ti so", "ket qua", "bong da", "lich thi dau", "da thang", "thang hay thua",
            "bao nhieu tien", "gia bao nhieu", "gia iphone", "gia macbook", "gia xe",
            "co bao", "du bao", "latest", "today", "price today", "gold price", "news", "score"
        ]
        return liveCues.contains(where: { norm.contains($0) })
    }

    private static func isGoldPriceQuery(normalized: String) -> Bool {
        normalized.contains("gia vang") || normalized.contains("vang sjc") || normalized.contains("vang 9999") || normalized.contains("vang nhan") || normalized.contains("gold price")
    }

    /// Fetches free real-time search snippets (Google News VN RSS + live world Gold spot API when relevant)
    /// so Gemini Free Tier / OpenAI / Ollama / Apple Intelligence answer live real-world queries without paid Search Grounding billing.
    public static func fetchFreeLiveSearchContext(for query: String) async -> (contextText: String, sources: [SkyAISourceLink]) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("", []) }
        let norm = foldVietnamese(trimmed.lowercased())

        var lines: [String] = []
        var sources: [SkyAISourceLink] = []

        // Live World Gold spot price (USD/oz + approximate VND/lượng) if user asks about gold
        if isGoldPriceQuery(normalized: norm) {
            if let spotLine = await fetchLiveSpotGoldLine() {
                lines.append("• \(spotLine)")
            }
        }

        // Google News Vietnam RSS live search (free, zero API key, fresh today's articles)
        var comps = URLComponents(string: "https://news.google.com/rss/search")
        comps?.queryItems = [
            URLQueryItem(name: "q", value: String(trimmed.prefix(120))),
            URLQueryItem(name: "hl", value: "vi"),
            URLQueryItem(name: "gl", value: "VN"),
            URLQueryItem(name: "ceid", value: "VN:vi")
        ]
        if let url = comps?.url {
            var req = URLRequest(url: url, timeoutInterval: 5.5)
            req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let xml = String(data: data, encoding: .utf8) {
                let items = parseRSSTitlesLinksAndDates(xml: xml, maxItems: 5)
                for item in items {
                    let dateSuffix = item.pubDate.isEmpty ? "" : " (\(item.pubDate))"
                    lines.append("• \(item.title)\(dateSuffix)")
                    sources.append(SkyAISourceLink(title: String(item.title.prefix(34)), urlString: item.link))
                }
            }
        }

        guard !lines.isEmpty else { return ("", []) }
        let ctx = """
        [Dữ liệu cập nhật trực tuyến mới nhất từ Internet — hãy dùng thông tin này để trả lời ngắn gọn, chính xác cho người dùng]:
        \(lines.joined(separator: "\n"))
        """
        return (ctx, Array(sources.prefix(4)))
    }

    private static func fetchLiveSpotGoldLine() async -> String? {
        guard let goldURL = URL(string: "https://api.gold-api.com/price/XAU") else { return nil }
        guard let (gData, gResp) = try? await URLSession.shared.data(for: URLRequest(url: goldURL, timeoutInterval: 4.5)),
              let gHttp = gResp as? HTTPURLResponse, (200...299).contains(gHttp.statusCode),
              let gJson = try? JSONSerialization.jsonObject(with: gData) as? [String: Any],
              let usdPerOz = gJson["price"] as? Double, usdPerOz > 100 else { return nil }

        // Optional USD->VND conversion to estimate world gold per lượng (1 lượng = 1.20565 troy oz)
        if let fxURL = URL(string: "https://open.er-api.com/v6/latest/USD"),
           let (fData, fResp) = try? await URLSession.shared.data(for: URLRequest(url: fxURL, timeoutInterval: 4.0)),
           let fHttp = fResp as? HTTPURLResponse, (200...299).contains(fHttp.statusCode),
           let fJson = try? JSONSerialization.jsonObject(with: fData) as? [String: Any],
           let rates = fJson["rates"] as? [String: Double],
           let vndRate = rates["VND"] {
            let vndPerLuong = (usdPerOz * 1.20565 * vndRate) / 1_000_000.0
            return String(format: "Giá vàng thế giới (XAU spot) hiện tại: %.1f USD/oz (quy đổi khoảng %.1f triệu đồng/lượng chưa tính thuế phí).", usdPerOz, vndPerLuong)
        }
        return String(format: "Giá vàng thế giới (XAU spot) hiện tại: %.1f USD/oz.", usdPerOz)
    }

    private static func fetchZeroKeyGoldSummary() async -> SkyAIZeroKeyReply? {
        let (ctx, sources) = await fetchFreeLiveSearchContext(for: "giá vàng SJC 9999 hôm nay")
        guard !ctx.isEmpty else { return nil }
        let cleanLines = ctx.components(separatedBy: "\n").dropFirst().prefix(4).joined(separator: "\n")
        return SkyAIZeroKeyReply(
            text: "Cập nhật giá vàng mới nhất:\n\(cleanLines)",
            badge: await tr("Giá vàng trực tuyến", "Live Gold Price"),
            sources: sources
        )
    }

    // MARK: Auto-Detect Local Ollama (Zero-Key Local LLM)

    public static func detectRunningOllamaModel(endpointBase: String = "http://127.0.0.1:11434") async -> String? {
        guard let url = URL(string: "\(endpointBase)/api/tags") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 0.55)
        req.httpMethod = "GET"
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["models"] as? [[String: Any]] else {
            return nil
        }
        let names = models.compactMap { $0["name"] as? String }.filter { !$0.lowercased().contains("embed") }
        guard !names.isEmpty else { return nil }
        let preferred = ["qwen", "llama", "gemma", "deepseek", "mistral", "phi"]
        for pref in preferred {
            if let match = names.first(where: { $0.lowercased().contains(pref) }) {
                return match
            }
        }
        return names.first
    }

    // MARK: - 1. Small Talk Implementation

    private static func trySmallTalk(lower: String, normalized: String, now: Date, timeZone: TimeZone) -> String? {
        var cal = Calendar.current
        cal.timeZone = timeZone
        let hour = cal.component(.hour, from: now)
        let partOfDay: String = {
            switch hour {
            case 5..<11: return "buổi sáng"
            case 11..<14: return "buổi trưa"
            case 14..<18: return "buổi chiều"
            default: return "buổi tối"
            }
        }()

        let pureWords = normalized.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces))

        let greetingExact: Set<String> = [
            "chao", "xin chao", "chao ban", "chao sky", "chao skyai", "hi", "hello", "hey", "alo", "a lo",
            "chao buoi sang", "chao buoi trua", "chao buoi chieu", "chao buoi toi", "good morning", "good evening", "ey sky", "e sky"
        ]
        if greetingExact.contains(pureWords) || (pureWords.count <= 22 && (pureWords.hasPrefix("chao ") || pureWords.hasPrefix("xin chao"))) {
            let replies = [
                "Chào bạn! Chúc bạn \(partOfDay) nhiều năng lượng nhé. Mình là SkyAI — bạn muốn hỏi thời tiết, lịch hôm nay, tình trạng máy Mac hay tán gẫu gì cứ nói nhé!",
                "Xin chào! Mình đang nghe đây. \(partOfDay.capitalized) nay bạn cần mình tra thời tiết, tỷ giá, kiểm tra pin máy hay hẹn giờ không?"
            ]
            return replies[hour % replies.count]
        }

        if normalized.contains("ban ten gi") || normalized.contains("ten ban la gi") || normalized.contains("ban la ai") || normalized.contains("who are you") {
            return "Mình là SkyAI, trợ lý giọng nói nằm ngay trên Tai Thỏ của SkyMyMac. Bạn cứ nói chuyện với mình bất cứ lúc nào nhé!"
        }

        if normalized.contains("ban lam duoc gi") || normalized.contains("lam duoc nhung gi") || normalized.contains("giup duoc gi") || normalized.contains("what can you do") {
            return "Ngay cả khi chưa gắn API Key, mình vẫn có thể trò chuyện, báo thời tiết thực tế, tỷ giá ngoại tệ, xem lịch hôm nay, ngày Âm lịch, tra nhanh kiến thức, dịch câu nói, kiểm tra pin/nhiệt độ/RAM máy Mac và điều khiển máy như hẹn giờ, chỉnh sáng, tắt mic hay mở ứng dụng giúp bạn!"
        }

        if normalized.contains("cam on") || normalized.contains("thank") || pureWords == "tks" || pureWords == "thanks" {
            return "Không có gì đâu! Cần gì bạn cứ gọi mình bất cứ lúc nào nhé."
        }

        if normalized.contains("tam biet") || normalized == "bye" || normalized == "bye bye" || normalized.contains("chuc ngu ngon") || normalized.contains("good night") {
            if normalized.contains("ngu ngon") || normalized.contains("good night") {
                return "Chúc bạn ngủ thật ngon và mơ đẹp nhé! Hẹn gặp lại bạn ngày mai."
            }
            return "Tạm biệt bạn nhé! Khi nào cần cứ bấm gọi mình trên Tai Thỏ nha."
        }

        if normalized.contains("ke chuyen cuoi") || normalized.contains("chuyen cuoi") || normalized.contains("tell me a joke") {
            let jokes = [
                "Một lập trình viên đi siêu thị, vợ dặn: Mua 1 hộp sữa, nếu thấy trứng thì mua 6 quả. Anh ấy mang về 6 hộp sữa và bảo: Vì siêu thị có trứng!",
                "Tại sao máy tính lại hay bị cảm lạnh? Vì nó cứ mở quá nhiều cửa sổ Windows đấy!",
                "Hỏi: Điều gì đáng sợ nhất với người dùng Mac? Đáp: Gõ xong báo cáo dài 20 trang mà quên bấm Lưu, rồi thấy pin còn 1 phần trăm!"
            ]
            let idx = Int(now.timeIntervalSince1970) % jokes.count
            return jokes[idx]
        }

        if normalized.contains("ban khoe khong") || normalized.contains("khoe khong") || normalized.contains("how are you") {
            return "Mình lúc nào cũng tràn đầy năng lượng chạy 120Hz trên máy Mac của bạn luôn! Hôm nay công việc của bạn ổn chứ?"
        }

        if normalized.contains("buon qua") || normalized.contains("met qua") || normalized.contains("chan qua") || normalized.contains("dong vien") {
            return "Thương bạn quá, làm việc căng thẳng rồi đúng không? Đứng dậy uống một ngụm nước, hít thở sâu vài nhịp rồi nghỉ mắt một chút nhé. Nếu cần mình đặt hẹn giờ nghỉ 5 phút hay mở nhạc chill cứ bảo mình nha!"
        }

        return nil
    }

    // MARK: - 2. Date, Time & Vietnamese Lunar Calendar

    private static func tryDateTimeAndLunar(lower: String, normalized: String, now: Date, timeZone: TimeZone) -> String? {
        let asksTime = normalized.contains("may gio") || normalized.contains("gio hien tai") || normalized.contains("what time") || normalized == "gio"
        let asksLunar = normalized.contains("am lich") || normalized.contains("ngay am") || normalized.contains("mung may") || normalized.contains("ram")
        let asksDate = normalized.contains("hom nay thu may") || normalized.contains("hom nay ngay may") || normalized.contains("ngay bao nhieu") || normalized.contains("today date") || normalized.contains("what day")
        let asksWeekend = normalized.contains("may ngay nua") && (normalized.contains("cuoi tuan") || normalized.contains("chu nhat") || normalized.contains("thu bay"))

        guard asksTime || asksLunar || asksDate || asksWeekend else { return nil }

        let dfTime = DateFormatter()
        dfTime.locale = Locale(identifier: "vi_VN")
        dfTime.timeZone = timeZone
        dfTime.dateFormat = "HH:mm"

        let dfDate = DateFormatter()
        dfDate.locale = Locale(identifier: "vi_VN")
        dfDate.timeZone = timeZone
        dfDate.dateFormat = "EEEE, 'ngày' dd 'tháng' MM 'năm' yyyy"

        let lunarText = formatVietnameseLunarDate(now, timeZone: timeZone)

        if asksWeekend {
            var cal = Calendar.current
            cal.timeZone = timeZone
            let weekday = cal.component(.weekday, from: now) // 1 = Sun, 7 = Sat
            if weekday == 1 || weekday == 7 {
                return "Hôm nay đang là cuối tuần rồi đấy! Chúc bạn nghỉ ngơi thật vui nhé."
            }
            let daysToSat = 7 - weekday
            return "Còn \(daysToSat) ngày nữa là tới Thứ Bảy cuối tuần rồi, cố lên nhé!"
        }

        if asksTime && !asksDate && !asksLunar {
            return "Bây giờ là \(dfTime.string(from: now)) bạn nhé."
        }
        if asksLunar {
            return "Hôm nay là \(dfDate.string(from: now)), tức \(lunarText) Âm lịch bạn nhé."
        }
        return "Hôm nay là \(dfDate.string(from: now)) (\(lunarText) Âm lịch), hiện tại là \(dfTime.string(from: now))."
    }

    public static func formatVietnameseLunarDate(_ date: Date, timeZone: TimeZone = .current) -> String {
        var lunarCal = Calendar(identifier: .chinese)
        lunarCal.timeZone = timeZone
        let comps = lunarCal.dateComponents([.day, .month, .isLeapMonth], from: date)
        let d = comps.day ?? 1
        let m = comps.month ?? 1
        let leap = (comps.isLeapMonth == true) ? " nhuận" : ""
        let dayLabel = d <= 10 ? "mùng \(d)" : "ngày \(d)"
        return "\(dayLabel) tháng \(m)\(leap)"
    }

    // MARK: - 3. Personal Calendar (EventKit)

    private static func tryCalendarQuery(normalized: String) -> String? {
        let isCal = normalized.contains("lich") && (
            normalized.contains("hom nay") || normalized.contains("ngay mai") || normalized.contains("sap toi")
            || normalized.contains("hop") || normalized.contains("co gi") || normalized.contains("co lich")
        )
        guard isCal && !normalized.contains("am lich") && !normalized.contains("duong lich") else { return nil }

        guard CalendarMeetingReader.hasAccess() else {
            return "Mình chưa được cấp quyền đọc ứng dụng Lịch của Mac. Bạn hãy mở quyền Lịch (Calendar) cho SkyMyMac trong Cài đặt hệ thống để mình nhắc lịch họp giúp bạn nhé."
        }

        let isTomorrow = normalized.contains("ngay mai")
        let dayLabel = isTomorrow ? "ngày mai" : "hôm nay"
        let events = CalendarMeetingReader.meetings(forDayOffset: isTomorrow ? 1 : 0)
        if events.isEmpty {
            return "\(dayLabel.capitalized) bạn không có lịch hẹn nào trên Apple Calendar — tha hồ thong thả nhé!"
        }
        let tf = DateFormatter()
        tf.dateFormat = "HH:mm"
        let lines = events.prefix(5).map { ev -> String in
            let loc = (ev.location?.isEmpty == false) ? " tại \(ev.location!)" : ""
            return "\(tf.string(from: ev.startDate)): \(ev.title)\(loc)"
        }
        return "\(dayLabel.capitalized) bạn có \(events.count) lịch: " + lines.joined(separator: "; ") + "."
    }

    // MARK: - 4. Real-Time Mac Hardware & System Q&A

    @MainActor
    private static func tryMacTelemetryQuery(lower: String, normalized: String) -> String? {
        // Bluetooth accessory battery
        if (normalized.contains("pin") || normalized.contains("battery")) &&
            (normalized.contains("airpod") || normalized.contains("tai nghe") || normalized.contains("chuot") || normalized.contains("ban phim") || normalized.contains("phu kien") || normalized.contains("bluetooth")) {
            let devs = BluetoothBatteryManager.shared.devices
            if devs.isEmpty {
                return "Hiện chưa thấy phụ kiện Bluetooth nào báo mức pin tới máy Mac."
            }
            let summary = devs.map { "\($0.name) còn \($0.batteryPercent)%" }.joined(separator: ", ")
            return "Pin phụ kiện đang kết nối: \(summary)."
        }

        // Mac battery status
        if (normalized.contains("pin") || normalized.contains("sac") || normalized.contains("battery")) &&
            (normalized.contains("bao nhieu") || normalized.contains("con may") || normalized.contains("chai") || normalized.contains("tinh trang") || normalized.contains("day chua") || normalized.contains("dang sac")) &&
            !normalized.contains("khoa sac") {
            let b = BatteryManager.shared
            guard b.hasBattery else {
                return "Máy Mac này dùng nguồn điện trực tiếp, không có pin tích hợp."
            }
            let status = b.isCharging ? "đang sạc" : (b.isPluggedIn ? "đang cắm nguồn (dừng sạc ở \(b.chargeLimit)%)" : "đang dùng pin")
            let healthPart = b.healthPercent > 0 ? " Độ khỏe pin còn \(b.healthPercent)% (\(b.cycleCount) chu kỳ)." : ""
            return "Pin máy hiện còn \(b.currentLevel)%, \(status).\(healthPart)"
        }

        // Temperature / Fan
        if normalized.contains("nong khong") || normalized.contains("nhiet do may") || normalized.contains("nhiet do cpu") || normalized.contains("quat quay") {
            let cpuT = FanManager.shared.cpuTempC
            let batT = BatteryManager.shared.temperatureC
            let fans = FanManager.shared.fanCount
            if let cpuT, cpuT > 5 {
                let feel = cpuT < 50 ? "khá mát mẻ" : (cpuT < 72 ? "ở mức bình thường" : "đang hơi nóng đấy")
                return String(format: "Nhiệt độ CPU hiện tại là %.0f°C — %@ (máy có %d quạt tản nhiệt).", cpuT, feel, fans)
            } else if batT > 5 {
                return String(format: "Nhiệt độ pin hiện tại là %.1f°C. Để đọc nhiệt độ CPU chi tiết, bạn có thể cài Helper phần cứng trong tab Hệ thống.", batT)
            }
            return "Hiện máy đang hoạt động ổn định (CPU \(Int(SystemMonitorManager.shared.cpuUsagePercent.rounded()))%)."
        }

        // CPU / RAM / Heavy apps
        if normalized.contains("ngon ram") || normalized.contains("ngon cpu") || normalized.contains("app nao nang") || normalized.contains("chay nang") ||
            ((normalized.contains("ram") || normalized.contains("cpu") || normalized.contains("hieu nang")) && (normalized.contains("bao nhieu") || normalized.contains("the nao") || normalized.contains("kiem tra") || normalized.contains("xem"))) {
            let sys = SystemMonitorManager.shared
            let cpu = Int(sys.cpuUsagePercent.rounded())
            let usedGB = String(format: "%.1f", sys.ramUsedGB)
            let totalGB = String(format: "%.0f", sys.ramTotalGB)
            let ramPct = Int(sys.ramUsagePercent.rounded())
            let topProcs = ProcessMonitorManager.shared.processes
                .sorted { $0.memoryMB > $1.memoryMB }
                .prefix(3)
                .map { "\($0.name) (\(Int($0.memoryMB)) MB)" }
            if !topProcs.isEmpty {
                return "CPU đang dùng \(cpu)%, RAM \(usedGB)/\(totalGB) GB (\(ramPct)%). Ứng dụng tốn RAM nhất: \(topProcs.joined(separator: ", "))."
            }
            return "CPU hiện đang dùng \(cpu)%, RAM đã dùng \(usedGB)/\(totalGB) GB (\(ramPct)%)."
        }

        // Wi-Fi / Network
        if (normalized.contains("wifi") || normalized.contains("wi-fi") || normalized.contains("mang")) &&
            (normalized.contains("ten gi") || normalized.contains("nao") || normalized.contains("toc do") || normalized.contains("on khong")) {
            let net = NetworkMonitorManager.shared
            let ssid = net.wifiSSID ?? "mạng có dây/chưa rõ tên Wi-Fi"
            let down = NetworkMonitorManager.formatRate(net.downloadBytesPerSec)
            let up = NetworkMonitorManager.formatRate(net.uploadBytesPerSec)
            return "Máy đang kết nối \(ssid), tốc độ hiện tại tải xuống \(down)/s và tải lên \(up)/s."
        }

        // Currently playing song
        if normalized.contains("dang phat bai") || normalized.contains("bai hat nao") || normalized.contains("nhac gi day") || normalized.contains("what song") {
            let np = DynamicIslandManager.shared.nowPlaying
            if np.hasSession && !np.title.isEmpty {
                let artist = np.artist.isEmpty ? "" : " của \(np.artist)"
                return "Đang phát bài \"\(np.title)\"\(artist) bạn nhé."
            }
            return "Hiện chưa có bài nhạc nào đang phát trên máy."
        }

        return nil
    }

    // MARK: - 5. Spoken Vietnamese Math & Practical Unit Conversion

    public static func trySpokenMathOrUnitConversion(lower: String, normalized: String) -> String? {
        // Percentage: "15% của 2500000" or "20 phan tram cua 500000"
        if let pctMatch = firstRegexMatch(
            pattern: #"(\d+(?:[.,]\d+)?)\s*(?:%|phan tram)\s*cua\s*(\d+(?:[.,]\d+)?)\s*(trieu|nghin|ngan|ty|k)?"#,
            in: normalized
        ) {
            if let pct = Double(pctMatch[1].replacingOccurrences(of: ",", with: ".")),
               let base = Double(pctMatch[2].replacingOccurrences(of: ",", with: ".")) {
                let mult = vietnameseUnitMultiplier(pctMatch.count > 3 ? pctMatch[3] : "")
                let result = (pct / 100.0) * base * mult
                return "\(formatCleanNumber(pct))% của \(formatCleanNumber(base * mult)) là \(formatCleanNumber(result))."
            }
        }

        // Temperature: C <-> F
        if let cMatch = firstRegexMatch(pattern: #"(-?\d+(?:[.,]\d+)?)\s*(?:do\s*c|°c)\b"#, in: normalized),
           (normalized.contains("do f") || normalized.contains("°f") || normalized.contains("fahrenheit")) {
            if let c = Double(cMatch[1].replacingOccurrences(of: ",", with: ".")) {
                let f = c * 9.0 / 5.0 + 32.0
                return "\(formatCleanNumber(c))°C tương đương \(formatCleanNumber(f))°F."
            }
        }
        if let fMatch = firstRegexMatch(pattern: #"(-?\d+(?:[.,]\d+)?)\s*(?:do\s*f|°f)\b"#, in: normalized),
           (normalized.contains("do c") || normalized.contains("°c") || normalized.contains("celsius")) {
            if let f = Double(fMatch[1].replacingOccurrences(of: ",", with: ".")) {
                let c = (f - 32.0) * 5.0 / 9.0
                return "\(formatCleanNumber(f))°F tương đương \(formatCleanNumber(c))°C."
            }
        }

        // Distance: km <-> miles, inch <-> cm
        if let kmMatch = firstRegexMatch(pattern: #"(\d+(?:[.,]\d+)?)\s*(?:km|cay so)\b"#, in: normalized),
           (normalized.contains("dam") || normalized.contains("mile")) {
            if let km = Double(kmMatch[1].replacingOccurrences(of: ",", with: ".")) {
                return "\(formatCleanNumber(km)) km khoảng \(formatCleanNumber(km * 0.621371)) dặm."
            }
        }
        if let inchMatch = firstRegexMatch(pattern: #"(\d+(?:[.,]\d+)?)\s*inch\b"#, in: normalized),
           (normalized.contains("cm") || normalized.contains("xang")) {
            if let inch = Double(inchMatch[1].replacingOccurrences(of: ",", with: ".")) {
                return "\(formatCleanNumber(inch)) inch bằng \(formatCleanNumber(inch * 2.54)) cm."
            }
        }
        if let kgMatch = firstRegexMatch(pattern: #"(\d+(?:[.,]\d+)?)\s*(?:kg|can)\b"#, in: normalized),
           (normalized.contains("pound") || normalized.contains("lb")) {
            if let kg = Double(kgMatch[1].replacingOccurrences(of: ",", with: ".")) {
                return "\(formatCleanNumber(kg)) kg khoảng \(formatCleanNumber(kg * 2.20462)) pound."
            }
        }

        return nil
    }

    private static func vietnameseUnitMultiplier(_ unit: String) -> Double {
        switch unit {
        case "ty": return 1_000_000_000
        case "trieu": return 1_000_000
        case "nghin", "ngan", "k": return 1_000
        default: return 1
        }
    }

    // MARK: - 6. Free Online: Quick Translate Intent

    private static func tryQuickTranslateIntent(raw: String, lower: String, normalized: String) async -> SkyAIZeroKeyReply? {
        let prefixes = [
            "dịch sang tiếng anh:", "dịch sang tiếng anh ", "dịch tiếng anh:", "dịch tiếng anh ",
            "dịch sang tiếng việt:", "dịch sang tiếng việt ", "dịch tiếng việt:", "dịch tiếng việt ",
            "dịch giúp mình:", "dịch giúp mình ", "dịch giúp tôi:", "dịch giúp tôi ", "dịch câu này:", "dịch: ",
            "translate to english:", "translate to vietnamese:", "translate "
        ]
        var targetLang = "vi"
        var payload: String?
        for prefix in prefixes {
            if lower.hasPrefix(prefix) {
                payload = String(raw.dropFirst(prefix.count)).trimmingCharacters(in: CharacterSet(charactersIn: " :\"'"))
                if prefix.contains("tiếng anh") || prefix.contains("english") {
                    targetLang = "en"
                }
                break
            }
        }
        guard let textToTranslate = payload, !textToTranslate.isEmpty else { return nil }
        if let res = await QuickTranslateManager.shared.translate(textToTranslate, preferredTarget: targetLang) {
            return SkyAIZeroKeyReply(
                text: res.translatedText,
                badge: await tr("Dịch nhanh miễn phí", "Free Instant Translate")
            )
        }
        return nil
    }

    // MARK: - 7. Free Online: Live Weather via Open-Meteo (Zero API Key)

    private static func isWeatherQuery(normalized: String) -> Bool {
        let keys = ["thoi tiet", "co mua khong", "troi mua", "troi nang", "may do", "nhiet do o", "nhiet do tai", "nhiet do hom nay", "nhiet do ngay mai", "weather", "forecast"]
        if normalized.contains("nhiet do cpu") || normalized.contains("nhiet do may") || normalized.contains("nhiet do pin") {
            return false
        }
        return keys.contains(where: { normalized.contains($0) })
    }

    private static let builtInCityCoords: [(aliases: [String], display: String, lat: Double, lon: Double)] = [
        (["ha noi", "hanoi"], "Hà Nội", 21.0285, 105.8542),
        (["sai gon", "saigon", "tp hcm", "tphcm", "ho chi minh", "hcm"], "TP. Hồ Chí Minh", 10.8231, 106.6297),
        (["da nang", "danang"], "Đà Nẵng", 16.0544, 108.2022),
        (["hai phong", "haiphong"], "Hải Phòng", 20.8449, 106.6881),
        (["can tho", "cantho"], "Cần Thơ", 10.0452, 105.7469),
        (["nha trang", "nhatrang"], "Nha Trang", 12.2388, 109.1967),
        (["da lat", "dalat"], "Đà Lạt", 11.9404, 108.4583),
        (["hue"], "Huế", 16.4637, 107.5909),
        (["vung tau", "vungtau"], "Vũng Tàu", 10.4114, 107.1362),
        (["phu quoc", "phuquoc"], "Phú Quốc", 10.2899, 103.9840),
        (["quy nhon", "quynhon"], "Quy Nhơn", 13.7830, 109.2197),
        (["ha long", "halong", "quang ninh"], "Hạ Long", 20.9712, 107.0448),
        (["vinh", "nghe an"], "Vinh", 18.6796, 105.6813),
        (["thanh hoa"], "Thanh Hóa", 19.8067, 105.7852),
        (["bien hoa", "dong nai"], "Biên Hòa", 10.9574, 106.8427),
        (["binh duong", "thu dau mot"], "Thủ Dầu Một", 10.9804, 106.6519),
        (["bac ninh"], "Bắc Ninh", 21.1861, 106.0763),
        (["thai nguyen"], "Thái Nguyên", 21.5942, 105.8482),
        (["nam dinh"], "Nam Định", 20.4388, 106.1621),
        (["tokyo"], "Tokyo", 35.6762, 139.6503),
        (["seoul"], "Seoul", 37.5665, 126.9780),
        (["singapore"], "Singapore", 1.3521, 103.8198),
        (["bangkok"], "Bangkok", 13.7563, 100.5018),
        (["london"], "London", 51.5072, -0.1276),
        (["new york"], "New York", 40.7128, -74.0060),
        (["paris"], "Paris", 48.8566, 2.3522),
        (["sydney"], "Sydney", -33.8688, 151.2093)
    ]

    private static func fetchLiveWeather(raw: String, normalized: String, defaultCity: String) async -> SkyAIZeroKeyReply? {
        var resolvedCity: (name: String, lat: Double, lon: Double)?
        for entry in builtInCityCoords {
            if entry.aliases.contains(where: { normalized.contains($0) }) {
                resolvedCity = (entry.display, entry.lat, entry.lon)
                break
            }
        }

        // Try Open-Meteo geocoding if the user named another city (e.g. "thời tiết ở Bắc Giang" / "weather in Osaka")
        if resolvedCity == nil,
           let extracted = extractCityAfterPreposition(raw: raw),
           let geo = await geocodeCity(extracted) {
            resolvedCity = geo
        }

        // Fall back to configured default city
        if resolvedCity == nil {
            let defNorm = foldVietnamese(defaultCity.lowercased())
            if let hit = builtInCityCoords.first(where: { $0.aliases.contains(where: { defNorm.contains($0) }) }) {
                resolvedCity = (hit.display, hit.lat, hit.lon)
            } else if !defaultCity.trimmingCharacters(in: .whitespaces).isEmpty,
                      let geo = await geocodeCity(defaultCity) {
                resolvedCity = geo
            } else {
                resolvedCity = ("Hà Nội", 21.0285, 105.8542)
            }
        }

        guard let city = resolvedCity else { return nil }
        let urlStr = String(
            format: "https://api.open-meteo.com/v1/forecast?latitude=%.4f&longitude=%.4f&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max&timezone=auto&forecast_days=2",
            city.lat, city.lon
        )
        guard let url = URL(string: urlStr) else { return nil }
        let req = URLRequest(url: url, timeoutInterval: 8.0)
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let current = json["current"] as? [String: Any],
              let daily = json["daily"] as? [String: Any] else { return nil }

        let temp = (current["temperature_2m"] as? Double) ?? 0
        let feels = (current["apparent_temperature"] as? Double) ?? temp
        let humidity = (current["relative_humidity_2m"] as? Int) ?? Int((current["relative_humidity_2m"] as? Double) ?? 0)
        let wmo = (current["weather_code"] as? Int) ?? 0
        let maxTemps = (daily["temperature_2m_max"] as? [Double]) ?? []
        let minTemps = (daily["temperature_2m_min"] as? [Double]) ?? []
        let rainProbs = (daily["precipitation_probability_max"] as? [Int]) ?? []
        let dailyCodes = (daily["weather_code"] as? [Int]) ?? []

        let wantsTomorrow = normalized.contains("ngay mai") || normalized.contains("tomorrow")
        if wantsTomorrow && maxTemps.count >= 2 && minTemps.count >= 2 {
            let desc = describeWMOCode(dailyCodes.count >= 2 ? dailyCodes[1] : wmo)
            let rain = rainProbs.count >= 2 ? rainProbs[1] : 0
            let advice = rain >= 50 ? " Khả năng mưa khoảng \(rain)%, ra ngoài nhớ mang áo mưa hoặc ô nhé." : " Khả năng mưa thấp (\(rain)%)."
            let reply = String(
                format: "Ngày mai tại %@ dự báo %@, nhiệt độ từ %.0f°C đến %.0f°C.%@",
                city.name, desc, minTemps[1], maxTemps[1], advice
            )
            return SkyAIZeroKeyReply(
                text: reply,
                badge: await tr("Thời tiết thực tế (Open-Meteo)", "Live Weather (Open-Meteo)")
            )
        }

        let desc = describeWMOCode(wmo)
        let todayMin = minTemps.first ?? temp
        let todayMax = maxTemps.first ?? temp
        let rainToday = rainProbs.first ?? 0
        let rainNote = rainToday >= 45
            ? " Xác suất mưa hôm nay khoảng \(rainToday)%, bạn nhớ mang theo ô nhé."
            : " Xác suất mưa hôm nay thấp (\(rainToday)%)."

        let reply = String(
            format: "Thời tiết %@ hiện tại khoảng %.0f°C (cảm giác như %.0f°C), %@, độ ẩm %d%%. Trong ngày dao động %.0f–%.0f°C.%@",
            city.name, temp, feels, desc, humidity, todayMin, todayMax, rainNote
        )
        return SkyAIZeroKeyReply(
            text: reply,
            badge: await tr("Thời tiết thực tế (Open-Meteo)", "Live Weather (Open-Meteo)")
        )
    }

    private static func extractCityAfterPreposition(raw: String) -> String? {
        let patterns = [
            #"(?:ở|tại|in)\s+([A-Za-zÀ-ỹ\s]{2,28})"#,
            #"(?:thời tiết|weather)\s+([A-Za-zÀ-ỹ\s]{2,24})"#
        ]
        let stopWords = ["hôm nay", "ngày mai", "thế nào", "ra sao", "có mưa", "mấy độ", "không", "today", "tomorrow"]
        for pat in patterns {
            if let m = firstRegexMatch(pattern: pat, in: raw), m.count > 1 {
                var candidate = m[1].trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces))
                for sw in stopWords {
                    if let r = candidate.range(of: sw, options: .caseInsensitive) {
                        candidate = String(candidate[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
                    }
                }
                if candidate.count >= 2 && candidate.count <= 26 {
                    return candidate
                }
            }
        }
        return nil
    }

    private static func geocodeCity(_ name: String) async -> (name: String, lat: Double, lon: Double)? {
        var comps = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        comps?.queryItems = [
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "count", value: "1"),
            URLQueryItem(name: "language", value: "vi"),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = comps?.url else { return nil }
        guard let (data, resp) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 6.0)),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]],
              let first = results.first,
              let lat = first["latitude"] as? Double,
              let lon = first["longitude"] as? Double,
              let label = first["name"] as? String else { return nil }
        return (label, lat, lon)
    }

    private static func describeWMOCode(_ code: Int) -> String {
        switch code {
        case 0: return "trời quang đãng"
        case 1, 2: return "ít mây, nắng nhẹ"
        case 3: return "nhiều mây"
        case 45, 48: return "có sương mù"
        case 51, 53, 55: return "mưa phùn nhẹ"
        case 61, 63: return "có mưa rào"
        case 65: return "mưa to"
        case 80, 81, 82: return "mưa rào rải rác"
        case 95, 96, 99: return "có mưa dông"
        default: return "trời nhiều mây"
        }
    }

    // MARK: - 8. Free Online: Live Exchange Rate via open.er-api.com (Zero API Key)

    private static func isExchangeRateQuery(normalized: String) -> Bool {
        let cues = ["ty gia", "doi tien", "bao nhieu tien viet", "sang vnd", "ra vnd", "ra tien viet", "usd", "euro", "yen nhat", "won han", "bang anh", "nhan dan te", "baht thai", "do la"]
        let hasCue = cues.contains(where: { normalized.contains($0) })
        guard hasCue else { return false }
        return normalized.contains("ty gia") || normalized.contains("bao nhieu") || normalized.contains("doi") || normalized.contains("sang") || normalized.contains("ra") || normalized.contains("hom nay")
    }

    private static func fetchLiveExchangeRate(raw: String, normalized: String) async -> SkyAIZeroKeyReply? {
        let currencyMap: [(keys: [String], code: String, label: String)] = [
            (["usd", "do la", "do my", "do "], "USD", "Đô la Mỹ (USD)"),
            (["eur", "euro"], "EUR", "Euro (EUR)"),
            (["jpy", "yen", "man"], "JPY", "Yên Nhật (JPY)"),
            (["krw", "won"], "KRW", "Won Hàn Quốc (KRW)"),
            (["gbp", "bang anh"], "GBP", "Bảng Anh (GBP)"),
            (["cny", "nhan dan te", "te "], "CNY", "Nhân dân tệ (CNY)"),
            (["aud", "do uc"], "AUD", "Đô la Úc (AUD)"),
            (["sgd", "do sing"], "SGD", "Đô la Singapore (SGD)"),
            (["thb", "baht", "bat thai"], "THB", "Baht Thái (THB)")
        ]

        var target = (code: "USD", label: "Đô la Mỹ (USD)")
        for item in currencyMap {
            if item.keys.contains(where: { normalized.contains($0) }) {
                target = (item.code, item.label)
                break
            }
        }

        // Detect amount (default 1; handle "1 man" = 10,000 JPY)
        var amount: Double = 1.0
        if let m = firstRegexMatch(pattern: #"(\d+(?:[.,]\d+)?)\s*(man|trieu|nghin|ngan|k)?"#, in: normalized),
           let parsed = Double(m[1].replacingOccurrences(of: ",", with: ".")) {
            let unit = m.count > 2 ? m[2] : ""
            if unit == "man" && target.code == "JPY" {
                amount = parsed * 10_000
            } else {
                amount = parsed * vietnameseUnitMultiplier(unit)
            }
        }

        guard let url = URL(string: "https://open.er-api.com/v6/latest/\(target.code)") else { return nil }
        guard let (data, resp) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 8.0)),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rates = json["rates"] as? [String: Double],
              let vndPerUnit = rates["VND"] else { return nil }

        let vndToForeign = normalized.contains("vnd sang") || normalized.contains("tien viet sang") || normalized.contains("dong sang") || normalized.contains("doi duoc bao nhieu")
        if vndToForeign && amount > 100 {
            let converted = amount / vndPerUnit
            return SkyAIZeroKeyReply(
                text: "\(formatCleanNumber(amount)) đồng hôm nay đổi được khoảng \(formatCleanNumber(converted)) \(target.code) (tỷ giá 1 \(target.code) ≈ \(formatCleanNumber(vndPerUnit.rounded())) đồng).",
                badge: await tr("Tỷ giá thực tế", "Live FX Rate")
            )
        }

        let totalVND = (amount * vndPerUnit).rounded()
        if amount == 1 {
            return SkyAIZeroKeyReply(
                text: "Tỷ giá tham khảo hôm nay: 1 \(target.label) khoảng \(formatCleanNumber(totalVND)) đồng.",
                badge: await tr("Tỷ giá thực tế", "Live FX Rate")
            )
        }
        return SkyAIZeroKeyReply(
            text: "\(formatCleanNumber(amount)) \(target.code) hôm nay khoảng \(formatCleanNumber(totalVND)) đồng (1 \(target.code) ≈ \(formatCleanNumber(vndPerUnit.rounded())) đồng).",
            badge: await tr("Tỷ giá thực tế", "Live FX Rate")
        )
    }

    // MARK: - 9. Free Online: Latest Vietnamese News RSS (Zero API Key)

    private static func isNewsQuery(normalized: String) -> Bool {
        normalized.contains("tin tuc") || normalized.contains("tin moi") || normalized.contains("tin gi hot") || normalized.contains("diem tin") || normalized.contains("co tin gi")
    }

    private static func fetchLatestVietnameseNews() async -> SkyAIZeroKeyReply? {
        guard let url = URL(string: "https://vnexpress.net/rss/tin-moi-nhat.rss") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 8.0)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let xml = String(data: data, encoding: .utf8) else { return nil }

        let items = parseRSSTitlesAndLinks(xml: xml, maxItems: 4)
        guard !items.isEmpty else { return nil }
        let numbered = items.enumerated().map { "\($0.offset + 1). \($0.element.title)" }.joined(separator: "\n")
        let sources = items.map { SkyAISourceLink(title: String($0.title.prefix(34)), urlString: $0.link) }
        return SkyAIZeroKeyReply(
            text: "Điểm nhanh tin mới nhất hôm nay:\n\(numbered)",
            badge: await tr("Tin tức VnExpress", "VnExpress News"),
            sources: sources
        )
    }

    public static func parseRSSTitlesAndLinks(xml: String, maxItems: Int = 4) -> [(title: String, link: String)] {
        parseRSSTitlesLinksAndDates(xml: xml, maxItems: maxItems).map { ($0.title, $0.link) }
    }

    public static func parseRSSTitlesLinksAndDates(xml: String, maxItems: Int = 5) -> [(title: String, link: String, pubDate: String)] {
        guard let itemRx = try? NSRegularExpression(pattern: #"(?s)<item>(.*?)</item>"#),
              let titleRx = try? NSRegularExpression(pattern: #"(?s)<title>(?:<!\[CDATA\[)?(.*?)(?:\]\]>)?</title>"#),
              let linkRx = try? NSRegularExpression(pattern: #"(?s)<link>(.*?)</link>"#) else { return [] }
        let dateRx = try? NSRegularExpression(pattern: #"(?s)<pubDate>(.*?)</pubDate>"#)
        let ns = xml as NSString
        let matches = itemRx.matches(in: xml, range: NSRange(location: 0, length: ns.length))
        var out: [(String, String, String)] = []
        for m in matches {
            let block = ns.substring(with: m.range(at: 1))
            let bNS = block as NSString
            guard let tm = titleRx.firstMatch(in: block, range: NSRange(location: 0, length: bNS.length)),
                  let lm = linkRx.firstMatch(in: block, range: NSRange(location: 0, length: bNS.length)) else { continue }
            let rawTitle = bNS.substring(with: tm.range(at: 1))
                .replacingOccurrences(of: "&amp;", with: "&")
                .replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&#39;", with: "'")
                .replacingOccurrences(of: "&apos;", with: "'")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let link = bNS.substring(with: lm.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            var pubDate = ""
            if let dm = dateRx?.firstMatch(in: block, range: NSRange(location: 0, length: bNS.length)) {
                pubDate = bNS.substring(with: dm.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if !rawTitle.isEmpty && link.hasPrefix("http") {
                out.append((rawTitle, link, pubDate))
                if out.count >= maxItems { break }
            }
        }
        return out
    }

    // MARK: - 10. Free Online: Quick Knowledge via Vietnamese Wikipedia REST API

    public static func extractKnowledgeTopic(raw: String, normalized: String) -> String? {
        // Avoid triggering wiki lookup on long creative/writing requests
        guard raw.count <= 90 else { return nil }
        let creativeRejects = ["viet giup", "viet cho", "soan email", "tom tat", "dich ", "code ", "lap trinh", "sua loi", "tao ", "ke chuyen"]
        if creativeRejects.contains(where: { normalized.contains($0) }) { return nil }

        let patterns = [
            #"(.+?)\s+(?:là ai|là gì|ở đâu|nghĩa là gì|có nghĩa là gì)\??$"#,
            #"^(?:cho mình hỏi|hỏi chút|giải thích|tìm hiểu về|thông tin về)\s+(.+?)\??$"#,
            #"^(?:who is|what is|where is)\s+(.+?)\??$"#
        ]
        for pat in patterns {
            if let m = firstRegexMatch(pattern: pat, in: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
               m.count > 1 {
                let cleaned = m[1]
                    .replacingOccurrences(of: #"^(?:cho mình hỏi|cho hỏi|hãy giải thích|giải thích)\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
                    .trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces))
                if cleaned.count >= 2 && cleaned.count <= 60 {
                    return cleaned
                }
            }
        }
        return nil
    }

    private static func fetchVietnameseWikipediaSummary(topic: String) async -> SkyAIZeroKeyReply? {
        var searchComps = URLComponents(string: "https://vi.wikipedia.org/w/api.php")
        searchComps?.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "list", value: "search"),
            URLQueryItem(name: "srsearch", value: topic),
            URLQueryItem(name: "srlimit", value: "1"),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let searchURL = searchComps?.url else { return nil }
        var req = URLRequest(url: searchURL, timeoutInterval: 7.0)
        req.setValue("SkyMyMac/2.3 (https://github.com/fast4gvpn/SKYMYMAC)", forHTTPHeaderField: "User-Agent")
        guard let (sData, sResp) = try? await URLSession.shared.data(for: req),
              let sHttp = sResp as? HTTPURLResponse, (200...299).contains(sHttp.statusCode),
              let sJson = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
              let queryObj = sJson["query"] as? [String: Any],
              let hits = queryObj["search"] as? [[String: Any]],
              let title = hits.first?["title"] as? String else { return nil }

        let encodedTitle = title.replacingOccurrences(of: " ", with: "_")
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? title
        guard let sumURL = URL(string: "https://vi.wikipedia.org/api/rest_v1/page/summary/\(encodedTitle)") else { return nil }
        var sumReq = URLRequest(url: sumURL, timeoutInterval: 7.0)
        sumReq.setValue("SkyMyMac/2.3 (https://github.com/fast4gvpn/SKYMYMAC)", forHTTPHeaderField: "User-Agent")
        guard let (sumData, sumResp) = try? await URLSession.shared.data(for: sumReq),
              let sumHttp = sumResp as? HTTPURLResponse, (200...299).contains(sumHttp.statusCode),
              let sumJson = try? JSONSerialization.jsonObject(with: sumData) as? [String: Any],
              let extract = sumJson["extract"] as? String,
              !extract.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        let concise = keepFirstSentences(extract, count: 3)
        let pageURL = ((sumJson["content_urls"] as? [String: Any])?["desktop"] as? [String: Any])?["page"] as? String
            ?? "https://vi.wikipedia.org/wiki/\(encodedTitle)"
        return SkyAIZeroKeyReply(
            text: concise,
            badge: "Wikipedia Tiếng Việt",
            sources: [SkyAISourceLink(title: "Wikipedia: \(title)", urlString: pageURL)]
        )
    }

    // MARK: - String & Regex Helpers

    public static func foldVietnamese(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
    }

    private static func firstRegexMatch(pattern: String, in text: String) -> [String]? {
        guard let rx = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let m = rx.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        var groups: [String] = []
        for i in 0..<m.numberOfRanges {
            let r = m.range(at: i)
            groups.append(r.location != NSNotFound ? ns.substring(with: r) : "")
        }
        return groups
    }

    private static func formatCleanNumber(_ val: Double) -> String {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.locale = Locale(identifier: "vi_VN")
        nf.maximumFractionDigits = abs(val.rounded() - val) < 0.005 ? 0 : 2
        return nf.string(from: NSNumber(value: val)) ?? String(format: "%.2f", val)
    }

    private static func keepFirstSentences(_ text: String, count: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var splits: [String] = []
        var current = ""
        for ch in trimmed {
            current.append(ch)
            if ".!?".contains(ch) && current.count >= 25 {
                splits.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
                if splits.count >= count { break }
            }
        }
        if splits.isEmpty { return String(trimmed.prefix(380)) }
        return splits.joined(separator: " ")
    }
}
