import Foundation
import AppKit
import Combine

public enum AdBlockLevel: Int, CaseIterable, Codable, Sendable {
    case basic = 0
    case standard = 1
    case strict = 2

    @MainActor
    public var title: String {
        switch self {
        case .basic: return tr("Cơ bản", "Basic")
        case .standard: return tr("Chuẩn", "Standard")
        case .strict: return tr("Mạnh", "Strict")
        }
    }

    @MainActor
    public var subtitle: String {
        switch self {
        case .basic: return tr("Chặn QC & tracking phổ biến (nhẹ, 0 cần tải)", "Built-in top ads & trackers (instant, offline)")
        case .standard: return tr("Cơ bản + StevenBlack + QC Việt Nam (~80k+)", "Basic + StevenBlack + VN ads (~80k+ domains)")
        case .strict: return tr("Chặn tối đa QC, popup, tracker & mã độc (~150k+)", "Maximum ads, popups, trackers & malware (~150k+)")
        }
    }

    public var filterURLs: [URL] {
        switch self {
        case .basic:
            return []
        case .standard:
            return [
                URL(string: "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts")!
            ]
        case .strict:
            return [
                URL(string: "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/hosts/pro.txt")!,
                URL(string: "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts")!
            ]
        }
    }
}

public enum AdBlockDNSMode: String, CaseIterable, Codable, Sendable {
    case system = "system"
    case adguard = "adguard"
    case cloudflareSecurity = "cloudflare_sec"

    @MainActor
    public var title: String {
        switch self {
        case .system: return tr("Mặc định", "Default")
        case .adguard: return "AdGuard DNS"
        case .cloudflareSecurity: return tr("Cloudflare An toàn", "Cloudflare Safe")
        }
    }

    public var dnsIPs: [String] {
        switch self {
        case .system: return ["empty"]
        case .adguard: return ["94.140.14.14", "94.140.15.15"]
        case .cloudflareSecurity: return ["1.1.1.2", "1.0.0.2"]
        }
    }
}

/// System-wide AdBlocker using atomic `/etc/hosts` blocklist filtering + optional 1-click AdGuard/Cloudflare DNS.
@MainActor
public final class AdBlockManager: ObservableObject, SkyModule {
    public static let shared = AdBlockManager()
    public let moduleID = "adblock"

    @Published public private(set) var isEnabled: Bool = false
    @Published public var level: AdBlockLevel {
        didSet {
            UserDefaults.standard.set(level.rawValue, forKey: "skymymac_adblock_level")
        }
    }
    @Published public var dnsMode: AdBlockDNSMode {
        didSet {
            UserDefaults.standard.set(dnsMode.rawValue, forKey: "skymymac_adblock_dns")
        }
    }
    @Published public private(set) var whitelist: [String] = []
    @Published public private(set) var blockedCount: Int = 0
    @Published public private(set) var lastUpdated: Date?
    @Published public private(set) var isBusy: Bool = false
    @Published public private(set) var statusMessage: String?
    @Published public private(set) var statusIsError: Bool = false

    private static let whitelistKey = "skymymac_adblock_whitelist"
    private static let lastUpdatedKey = "skymymac_adblock_updated"

    /// Built-in curated high-impact Global & Vietnam ad/tracker domains (works 100% offline instantly).
    public nonisolated static let builtInAdDomains: [String] = [
        // Google / DoubleClick / YouTube Ads
        "pagead2.googlesyndication.com",
        "tpc.googlesyndication.com",
        "googleads.g.doubleclick.net",
        "adservice.google.com",
        "adservice.google.com.vn",
        "ads.google.com",
        "www.googleadservices.com",
        "googleadservices.com",
        "static.doubleclick.net",
        "m.doubleclick.net",
        "mediavisor.doubleclick.net",
        "pubads.g.doubleclick.net",
        "securepubads.g.doubleclick.net",
        "ad.doubleclick.net",
        "cm.g.doubleclick.net",
        "stats.g.doubleclick.net",
        "partnerad.l.doubleclick.net",
        "fundingchoicesmessages.google.com",
        // Google Analytics / Tag / Telemetry
        "www.google-analytics.com",
        "ssl.google-analytics.com",
        "analytics.google.com",
        // Meta / TikTok / ByteDance Ads & Trackers
        "an.facebook.com",
        "pixel.facebook.com",
        "ads.tiktok.com",
        "analytics.tiktok.com",
        "ads-sg.tiktok.com",
        "business-api.tiktok.com",
        "log-va.tiktokv.com",
        // Native / Display Ad Networks (Global)
        "cdn.taboola.com",
        "trc.taboola.com",
        "api.taboola.com",
        "jsc.mgid.com",
        "servicer.mgid.com",
        "c.mgid.com",
        "widgets.outbrain.com",
        "odb.outbrain.com",
        "static.criteo.net",
        "bidder.criteo.com",
        "gum.criteo.com",
        "cas.criteo.com",
        "adnxs.com",
        "ib.adnxs.com",
        "ads.pubmatic.com",
        "hbopenbid.pubmatic.com",
        "fastlane.rubiconproject.com",
        "pixel.rubiconproject.com",
        "ads.yahoo.com",
        "gemini.yahoo.com",
        "advertising.com",
        "ads.linkedin.com",
        "px.ads.linkedin.com",
        "ads-api.twitter.com",
        "static.ads-twitter.com",
        "analytics.twitter.com",
        "ads.pinterest.com",
        "ct.pinterest.com",
        "bat.bing.com",
        "c.bing.com",
        // Popups / Video / Redirect Ad Networks
        "popads.net",
        "serve.popads.net",
        "c1.popads.net",
        "popcash.net",
        "cdn.popcash.net",
        "exoclick.com",
        "main.exoclick.com",
        "syndication.exoclick.com",
        "a.realsrv.com",
        "juicyads.com",
        "adserver.juicyads.com",
        "propellerads.com",
        "admaven.com",
        "imasdk.googleapis.com",
        // Vietnam Ad Networks & News/Media Ads (AdMicro, PolyAd, Ants, Ambient, Eclick...)
        "lg1.logging.admicro.vn",
        "media1.admicro.vn",
        "adi.admicro.vn",
        "admicro1.vcmedia.vn",
        "admicro2.vcmedia.vn",
        "admicro4.vcmedia.vn",
        "admicro6.vcmedia.vn",
        "s.eclick.vn",
        "eclick.vn",
        "static.eclick.vn",
        "delivery.ants.vn",
        "e-vcdn.anthill.vn",
        "adx.kul.vn",
        "polyad.net",
        "a.polyad.net",
        "adserver.polyad.net",
        "delivery.ambientplatform.vn",
        "track.ambientplatform.vn",
        "static.novanet.vn",
        "tracking.novanet.vn",
        "ads.zaloapp.com",
        "za.zalo.me",
        "log.zaloapp.com",
        "ads.geniee.jp",
        "js.genieessp.com",
        "c.yomedia.vn",
        "delivery.yomedia.vn",
        "tracking.vietnamnet.vn",
        // App & OS Telemetry
        "app-measurement.com",
        "analytics.yahoo.com",
        "telemetry.sdk.inmobi.com",
        "api.branch.io",
        "app.adjust.com",
        "app.appsflyer.com",
        "events.appsflyer.com",
        "data.flurry.com",
        "api.mixpanel.com",
        "api.segment.io",
        "sentry.io",
        "browser.sentry-cdn.com"
    ]

    private init() {
        let savedLevel = UserDefaults.standard.integer(forKey: "skymymac_adblock_level")
        self.level = AdBlockLevel(rawValue: savedLevel) ?? .standard

        if let rawDNS = UserDefaults.standard.string(forKey: "skymymac_adblock_dns"),
           let mode = AdBlockDNSMode(rawValue: rawDNS) {
            self.dnsMode = mode
        } else {
            self.dnsMode = .system
        }

        if let savedWL = UserDefaults.standard.stringArray(forKey: Self.whitelistKey) {
            self.whitelist = savedWL
        }
        if let ts = UserDefaults.standard.object(forKey: Self.lastUpdatedKey) as? Date {
            self.lastUpdated = ts
        }
        syncStateFromHostsFile()
    }

    public func start() {
        syncStateFromHostsFile()
    }

    public func stop() {}

    public func setPopoverVisible(_ visible: Bool) {
        if visible {
            syncStateFromHostsFile()
        }
    }

    public func syncStateFromHostsFile() {
        let count = Self.readActiveHostsBlockCount()
        blockedCount = count
        isEnabled = count > 0
    }

    // MARK: - Toggle & Level Management

    public func setEnabled(_ enable: Bool) {
        guard !isBusy else { return }
        if enable {
            applyCurrentBlocklist(forceDownload: false)
        } else {
            clearBlocklist()
        }
    }

    public func setLevel(_ newLevel: AdBlockLevel) {
        guard !isBusy else { return }
        level = newLevel
        if isEnabled {
            applyCurrentBlocklist(forceDownload: false)
        }
    }

    public func refreshFilters() {
        guard !isBusy else { return }
        applyCurrentBlocklist(forceDownload: true)
    }

    public func addWhitelistDomain(_ raw: String) {
        guard !isBusy else { return }
        guard let domain = Self.normalizeDomain(raw), !whitelist.contains(domain) else { return }
        whitelist.append(domain)
        whitelist.sort()
        UserDefaults.standard.set(whitelist, forKey: Self.whitelistKey)
        if isEnabled {
            applyCurrentBlocklist(forceDownload: false)
        }
    }

    public func removeWhitelistDomain(_ domain: String) {
        guard !isBusy else { return }
        whitelist.removeAll { $0 == domain }
        UserDefaults.standard.set(whitelist, forKey: Self.whitelistKey)
        if isEnabled {
            applyCurrentBlocklist(forceDownload: false)
        }
    }

    // MARK: - DNS Switching

    public func setDNSMode(_ mode: AdBlockDNSMode) {
        guard !isBusy else { return }
        dnsMode = mode
        isBusy = true
        statusIsError = false
        statusMessage = tr("Đang áp dụng DNS \(mode.title)...", "Applying \(mode.title) DNS...")

        let ips = mode.dnsIPs
        DispatchQueue.global(qos: .userInitiated).async {
            if !PrivilegedHelper.isInstalled || PrivilegedHelper.installedVersion() < PrivilegedHelper.adBlockMinVersion {
                _ = PrivilegedHelper.install()
            }
            guard let service = Self.detectPrimaryNetworkService() else {
                Task { @MainActor [weak self] in
                    self?.isBusy = false
                    self?.statusIsError = true
                    self?.statusMessage = tr("Không tìm thấy kết nối mạng đang hoạt động.", "No active network service found.")
                }
                return
            }
            let res = PrivilegedHelper.runPowerCommand(["dns-set", service] + ips)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isBusy = false
                if res.exitCode == 0 {
                    self.statusIsError = false
                    self.statusMessage = (mode == .system)
                        ? tr("Đã trả DNS về mặc định của mạng (\(service)).", "Restored default DNS on \(service).")
                        : tr("Đã bật \(mode.title) trên \(service)!", "Enabled \(mode.title) on \(service)!")
                } else {
                    self.statusIsError = true
                    self.statusMessage = res.output
                }
            }
        }
    }

    public func flushDNSCache() {
        DispatchQueue.global(qos: .userInitiated).async {
            let p1 = Process()
            p1.executableURL = URL(fileURLWithPath: "/usr/bin/dscacheutil")
            p1.arguments = ["-flushcache"]
            try? p1.run()
            p1.waitUntilExit()
        }
        statusIsError = false
        statusMessage = tr("Đã làm mới bộ nhớ đệm DNS.", "Flushed DNS cache.")
    }

    // MARK: - Blocklist Download, Filter & Atomic Apply

    private func applyCurrentBlocklist(forceDownload: Bool) {
        isBusy = true
        statusIsError = false
        let chosenLevel = level
        let wl = Set(whitelist)

        statusMessage = (chosenLevel == .basic || (!forceDownload && Self.hasCachedFilter(for: chosenLevel)))
            ? tr("Đang kích hoạt bộ lọc chặn quảng cáo...", "Applying AdBlock filter...")
            : tr("Đang tải bộ lọc \(chosenLevel.title) mới nhất...", "Downloading \(chosenLevel.title) filter list...")

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                var rawDownloaded = ""
                if chosenLevel != .basic {
                    if !forceDownload, let cached = Self.loadCachedFilter(for: chosenLevel) {
                        rawDownloaded = cached
                    } else {
                        rawDownloaded = try await Self.fetchFirstReachableFilter(urls: chosenLevel.filterURLs)
                        Self.saveCachedFilter(rawDownloaded, for: chosenLevel)
                        let now = Date()
                        self.lastUpdated = now
                        UserDefaults.standard.set(now, forKey: Self.lastUpdatedKey)
                    }
                }

                let domains = Self.parseHostsAndFilter(rawContent: rawDownloaded, whitelist: wl)
                let payload = domains.map { "0.0.0.0 \($0)" }.joined(separator: "\n") + "\n"
                let payloadData = Data(payload.utf8)

                let res: (exitCode: Int32, output: String) = await withCheckedContinuation { continuation in
                    DispatchQueue.global(qos: .userInitiated).async {
                        if !PrivilegedHelper.isInstalled || PrivilegedHelper.installedVersion() < PrivilegedHelper.adBlockMinVersion {
                            guard PrivilegedHelper.install() else {
                                continuation.resume(returning: (-1, "Đã huỷ hoặc cài Helper AdBlock thất bại."))
                                return
                            }
                        }
                        // Stream directly over stdin — zero /tmp staging file, zero TOCTOU risk
                        let r = PrivilegedHelper.runPowerCommand(["adblock-apply"], stdinData: payloadData)
                        continuation.resume(returning: r)
                    }
                }

                self.isBusy = false
                if res.exitCode == 0 {
                    self.syncStateFromHostsFile()
                    self.statusIsError = false
                    self.statusMessage = tr(
                        "Đang chặn \(Self.formattedCount(domains.count)) tên miền quảng cáo trên toàn máy!",
                        "Blocking \(Self.formattedCount(domains.count)) ad domains system-wide!"
                    )
                } else {
                    self.syncStateFromHostsFile()
                    self.statusIsError = true
                    self.statusMessage = res.output.isEmpty
                        ? tr("Không thể ghi bộ lọc vào /etc/hosts.", "Failed to apply /etc/hosts filter.")
                        : res.output
                }
            } catch {
                self.isBusy = false
                self.syncStateFromHostsFile()
                self.statusIsError = true
                self.statusMessage = tr(
                    "Lỗi tải bộ lọc: \(error.localizedDescription)",
                    "Filter download failed: \(error.localizedDescription)"
                )
            }
        }
    }

    private func clearBlocklist() {
        isBusy = true
        statusIsError = false
        statusMessage = tr("Đang tắt chặn quảng cáo hệ thống...", "Disabling system AdBlock...")

        DispatchQueue.global(qos: .userInitiated).async {
            if !PrivilegedHelper.isInstalled || PrivilegedHelper.installedVersion() < PrivilegedHelper.adBlockMinVersion {
                _ = PrivilegedHelper.install()
            }
            let res = PrivilegedHelper.runPowerCommand(["adblock-clear"])
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isBusy = false
                self.syncStateFromHostsFile()
                if res.exitCode == 0 {
                    self.statusIsError = false
                    self.statusMessage = tr("Đã tắt chặn quảng cáo (/etc/hosts sạch sẽ).", "AdBlock disabled (/etc/hosts restored).")
                } else {
                    self.statusIsError = true
                    self.statusMessage = res.output
                }
            }
        }
    }

    // MARK: - Pure Parsing & Helpers (Unit-testable)

    public nonisolated static func normalizeDomain(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.hasPrefix("http://") { s.removeFirst(7) }
        if s.hasPrefix("https://") { s.removeFirst(8) }
        if let slash = s.firstIndex(of: "/") {
            s = String(s[..<slash])
        }
        if let colon = s.firstIndex(of: ":") {
            s = String(s[..<colon])
        }
        guard !s.isEmpty,
              s.contains("."),
              s != "localhost",
              s != "localhost.localdomain",
              !s.hasPrefix("."),
              !s.hasSuffix(".") else {
            return nil
        }
        let validChars = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-_")
        guard s.unicodeScalars.allSatisfy({ validChars.contains($0) }) else {
            return nil
        }
        return s
    }

    /// Parses standard hosts / domain-list text, merges built-in domains, deduplicates, and removes whitelisted domains.
    public nonisolated static func parseHostsAndFilter(rawContent: String, whitelist: Set<String>) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        result.reserveCapacity(4096)

        @inline(__always)
        func accept(_ rawDomain: String) {
            guard let domain = normalizeDomain(rawDomain) else { return }
            if whitelist.contains(domain) { return }
            // Also skip subdomains if parent domain is whitelisted
            if whitelist.contains(where: { domain.hasSuffix(".\($0)") }) { return }
            if seen.insert(domain).inserted {
                result.append(domain)
            }
        }

        for d in builtInAdDomains {
            accept(d)
        }

        for lineSub in rawContent.split(whereSeparator: \.isNewline) {
            var line = lineSub.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("!") { continue }
            if let commentIdx = line.firstIndex(of: "#") {
                line = String(line[..<commentIdx]).trimmingCharacters(in: .whitespaces)
            }
            if line.isEmpty { continue }

            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if parts.count >= 2, (parts[0] == "0.0.0.0" || parts[0] == "127.0.0.1" || parts[0] == "::") {
                accept(String(parts[1]))
            } else if parts.count == 1 {
                accept(String(parts[0]))
            }
        }

        return result
    }

    public nonisolated static func readActiveHostsBlockCount() -> Int {
        guard let content = try? String(contentsOfFile: "/etc/hosts", encoding: .utf8) else { return 0 }
        var inBlock = false
        var count = 0
        for line in content.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("# >>> SKYMYMAC ADBLOCK START") {
                inBlock = true
                continue
            }
            if line.hasPrefix("# <<< SKYMYMAC ADBLOCK END") {
                break
            }
            if inBlock && line.hasPrefix("0.0.0.0 ") {
                count += 1
            }
        }
        return count
    }

    public nonisolated static func formattedCount(_ count: Int) -> String {
        if count >= 1000 {
            return String(format: "%.1fk", Double(count) / 1000.0)
        }
        return "\(count)"
    }

    private nonisolated static func cacheURL(for level: AdBlockLevel) -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("SkyMyMac", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("adblock_cache_\(level.rawValue).txt")
    }

    private nonisolated static func hasCachedFilter(for level: AdBlockLevel) -> Bool {
        FileManager.default.fileExists(atPath: cacheURL(for: level).path)
    }

    private nonisolated static func loadCachedFilter(for level: AdBlockLevel) -> String? {
        try? String(contentsOf: cacheURL(for: level), encoding: .utf8)
    }

    private nonisolated static func saveCachedFilter(_ content: String, for level: AdBlockLevel) {
        try? content.write(to: cacheURL(for: level), atomically: true, encoding: .utf8)
    }

    private nonisolated static func fetchFirstReachableFilter(urls: [URL]) async throws -> String {
        var lastError: Error?
        for url in urls {
            do {
                var req = URLRequest(url: url, timeoutInterval: 20)
                req.cachePolicy = .reloadIgnoringLocalCacheData
                let (data, resp) = try await URLSession.shared.data(for: req)
                if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    throw NSError(domain: "SkyMyMac.AdBlock", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])
                }
                if let text = String(data: data, encoding: .utf8), !text.isEmpty {
                    return text
                }
            } catch {
                lastError = error
            }
        }
        throw lastError ?? NSError(domain: "SkyMyMac.AdBlock", code: -1, userInfo: [NSLocalizedDescriptionKey: "No reachable filter source"])
    }

    private nonisolated static func detectPrimaryNetworkService() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
        p.arguments = ["-listallnetworkservices"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let services = out
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("An asterisk") && !$0.hasPrefix("*") }
        // Prefer Wi-Fi or Ethernet / USB LAN if present
        return services.first(where: { $0 == "Wi-Fi" })
            ?? services.first(where: { $0.localizedCaseInsensitiveContains("Ethernet") || $0.localizedCaseInsensitiveContains("LAN") })
            ?? services.first
    }
}
