import Foundation
import AppKit
import SwiftUI
import Combine
import UniformTypeIdentifiers
import CoreAudio
import AudioToolbox

public struct LyricLineItem: Equatable, Sendable {
    public let timeSecs: Double
    public let text: String
}

public struct NowPlayingState: Equatable, Sendable {
    public var hasSession: Bool = false
    public var isPlaying: Bool = false
    public var title: String = ""
    public var artist: String = ""
    public var album: String = ""
    public var appName: String = ""
    public var durationSecs: Double = 0
    public var positionSecs: Double = 0
    public var artURL: String = ""
    public var artBase64: String = ""

    public var trackKey: String {
        "\(title)|\(artist)"
    }
}

public enum DynamicIslandDisplayMode: Int, CaseIterable, Sendable {
    case alwaysVisible = 0
    case mediaOrHoverOnly = 1

    @MainActor
    public var title: String {
        switch self {
        case .alwaysVisible: return tr("Luôn hiện", "Always On")
        case .mediaOrHoverOnly: return tr("Khi có nhạc", "On Media")
        }
    }
}

public enum LRCLyricsParser {
    /// Parses standard `[mm:ss.xx]` or `[mm:ss]` LRC text into sorted `LyricLineItem`s.
    public static func parse(_ lrc: String) -> [LyricLineItem] {
        var result: [LyricLineItem] = []
        for rawLine in lrc.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("[") else { continue }
            var cursor = line.startIndex
            var timestamps: [Double] = []

            while cursor < line.endIndex, line[cursor] == "[" {
                guard let closeIdx = line[cursor...].firstIndex(of: "]") else { break }
                let tag = String(line[line.index(after: cursor)..<closeIdx])
                if let t = parseTimestamp(tag) {
                    timestamps.append(t)
                }
                cursor = line.index(after: closeIdx)
            }

            guard !timestamps.isEmpty else { continue }
            let text = String(line[cursor...]).trimmingCharacters(in: .whitespaces)
            for t in timestamps {
                result.append(LyricLineItem(timeSecs: t, text: text))
            }
        }
        return result.sorted { $0.timeSecs < $1.timeSecs }
    }

    private static func parseTimestamp(_ tag: String) -> Double? {
        let parts = tag.split(separator: ":")
        guard parts.count == 2,
              let mins = Double(parts[0]),
              let secs = Double(parts[1].replacingOccurrences(of: ",", with: ".")) else {
            return nil
        }
        return max(0, mins * 60.0 + secs)
    }

    /// Converts plain (unsynced) lyrics into evenly spaced `LyricLineItem`s across the track duration.
    public static func parsePlainLyrics(_ plain: String, durationSecs: Double) -> [LyricLineItem] {
        let lines = plain
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return [] }
        let total = max(30.0, durationSecs)
        let startOffset = min(4.0, total * 0.04)
        let usable = max(10.0, total - startOffset * 2.0)
        let step = usable / Double(lines.count)
        return lines.enumerated().map { idx, text in
            LyricLineItem(timeSecs: startOffset + Double(idx) * step, text: text)
        }
    }

    public static func activeLine(in lines: [LyricLineItem], at positionSecs: Double) -> String? {
        guard !lines.isEmpty else { return nil }
        var lo = 0
        var hi = lines.count - 1
        var best = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].timeSecs <= positionSecs + 0.15 {
                best = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        guard best >= 0 else { return nil }
        let txt = lines[best].text
        return txt.isEmpty ? nil : txt
    }
}

public enum BrowserMediaParser {
    /// Parses active media info from a browser tab title and URL (Spotify Web, YouTube, YouTube Music, SoundCloud, ZingMP3).
    public static func parse(tabTitle: String, urlString: String) -> NowPlayingState? {
        let rawTitle = stripBrowserSuffix(tabTitle.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !rawTitle.isEmpty else { return nil }
        let urlLower = urlString.lowercased()

        // 1. Spotify Web: playing tab title uses "Track • Artist"
        if urlLower.contains("open.spotify.com") || rawTitle.contains(" • ") {
            if rawTitle.hasPrefix("Spotify") || rawTitle.hasSuffix("| Spotify") {
                return nil
            }
            if let dotRange = rawTitle.range(of: " • ") {
                let track = String(rawTitle[..<dotRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let artist = String(rawTitle[dotRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !track.isEmpty else { return nil }
                return NowPlayingState(
                    hasSession: true,
                    isPlaying: true,
                    title: track,
                    artist: artist,
                    album: "",
                    appName: "Spotify Web",
                    durationSecs: 0,
                    positionSecs: 0,
                    artURL: "",
                    artBase64: ""
                )
            }
        }

        // 2. YouTube Music
        if urlLower.contains("music.youtube.com") || rawTitle.hasSuffix(" - YouTube Music") {
            let cleaned = stripNotificationPrefix(rawTitle)
                .replacingOccurrences(of: " - YouTube Music", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty, cleaned != "YouTube Music" else { return nil }
            let (track, artist) = splitArtistTrack(cleaned)
            return NowPlayingState(
                hasSession: true,
                isPlaying: true,
                title: track,
                artist: artist,
                album: "",
                appName: "YouTube Music",
                durationSecs: 0,
                positionSecs: 0,
                artURL: "",
                artBase64: ""
            )
        }

        // 3. YouTube
        if urlLower.contains("youtube.com/watch") || rawTitle.hasSuffix(" - YouTube") {
            let cleaned = stripNotificationPrefix(rawTitle)
                .replacingOccurrences(of: " - YouTube", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty, cleaned != "YouTube" else { return nil }
            let (track, artist) = splitArtistTrack(cleaned)
            return NowPlayingState(
                hasSession: true,
                isPlaying: true,
                title: track,
                artist: artist,
                album: "",
                appName: "YouTube",
                durationSecs: 0,
                positionSecs: 0,
                artURL: "",
                artBase64: ""
            )
        }

        // 4. SoundCloud / ZingMP3
        if urlLower.contains("soundcloud.com") {
            let cleaned = rawTitle
                .replacingOccurrences(of: " | Listen online for free on SoundCloud", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty, !cleaned.hasPrefix("SoundCloud") else { return nil }
            return NowPlayingState(hasSession: true, isPlaying: true, title: cleaned, artist: "", album: "", appName: "SoundCloud")
        }
        if urlLower.contains("zingmp3.vn") {
            let cleaned = rawTitle
                .replacingOccurrences(of: " | Zing MP3", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty, !cleaned.hasPrefix("Zing MP3") else { return nil }
            return NowPlayingState(hasSession: true, isPlaying: true, title: cleaned, artist: "", album: "", appName: "Zing MP3")
        }

        return nil
    }

    private static func stripBrowserSuffix(_ title: String) -> String {
        var result = title
        let suffixes = [
            " - Microsoft Edge",
            " - Microsoft\u{200B} Edge",
            " - Google Chrome",
            " - Brave",
            " - Arc",
            " - Safari",
            " - Cốc Cốc"
        ]
        for suffix in suffixes {
            if let range = result.range(of: suffix, options: [.caseInsensitive, .backwards]) {
                result = String(result[..<range.lowerBound])
                // Also strip Edge/Chrome profile suffix like " - Personal" or " - Cá nhân"
                for prof in [" - Personal", " - Cá nhân", " - Work", " - Profile 1", " - Profile 2"] {
                    if result.hasSuffix(prof) {
                        result = String(result.dropLast(prof.count))
                    }
                }
                break
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripNotificationPrefix(_ title: String) -> String {
        if title.hasPrefix("("), let closeIdx = title.firstIndex(of: ")"),
           title.distance(from: title.startIndex, to: closeIdx) <= 6 {
            let inner = title[title.index(after: title.startIndex)..<closeIdx]
            if inner.allSatisfy(\.isNumber) {
                return String(title[title.index(after: closeIdx)...]).trimmingCharacters(in: .whitespaces)
            }
        }
        return title
    }

    private static func splitArtistTrack(_ text: String) -> (track: String, artist: String) {
        if let range = text.range(of: " - ") {
            let left = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            let right = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !left.isEmpty && !right.isEmpty {
                return (right, left)
            }
        }
        return (text, "")
    }
}

/// Liquid Glass Dynamic Island around the MacBook Notch (inspired by DynamicRust) with Live Synced Lyrics, Media Controls, Clock, System Telemetry, and SkyMyMac Quick Actions.
@MainActor
public final class DynamicIslandManager: ObservableObject, SkyModule {
    public static let shared = DynamicIslandManager()
    public let moduleID = "dynamic_island"

    @Published public var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "skymymac_island_enabled")
            if isEnabled {
                showIsland()
            } else {
                hideIsland()
            }
        }
    }

    @Published public var displayMode: DynamicIslandDisplayMode {
        didSet {
            UserDefaults.standard.set(displayMode.rawValue, forKey: "skymymac_island_mode")
            updateWindowGeometry(animated: true)
        }
    }

    @Published public var showLyrics: Bool {
        didSet {
            UserDefaults.standard.set(showLyrics, forKey: "skymymac_island_lyrics")
            if showLyrics && nowPlaying.hasSession {
                fetchLyricsIfNeeded(for: nowPlaying)
            }
        }
    }

    @Published public var expandOnHover: Bool {
        didSet {
            UserDefaults.standard.set(expandOnHover, forKey: "skymymac_island_hover")
        }
    }

    @Published public var hideInFullscreen: Bool {
        didSet {
            UserDefaults.standard.set(hideInFullscreen, forKey: "skymymac_island_hide_fs")
        }
    }

    @Published public var glassOpacity: Double {
        didSet {
            let clamped = max(0.0, min(0.90, glassOpacity))
            if abs(clamped - glassOpacity) > 0.001 { glassOpacity = clamped; return }
            UserDefaults.standard.set(clamped, forKey: "skymymac_island_glass_opacity")
        }
    }

    @Published public var islandScale: Double {
        didSet {
            let clamped = max(0.75, min(1.70, islandScale))
            if abs(clamped - islandScale) > 0.001 { islandScale = clamped; return }
            UserDefaults.standard.set(clamped, forKey: "skymymac_island_scale")
            updateWindowGeometry(animated: true)
        }
    }

    @Published public var collapsedWidthScale: Double {
        didSet {
            let clamped = max(0.75, min(2.20, collapsedWidthScale))
            if abs(clamped - collapsedWidthScale) > 0.001 { collapsedWidthScale = clamped; return }
            UserDefaults.standard.set(clamped, forKey: "skymymac_island_collapsed_scale")
            updateWindowGeometry(animated: true)
        }
    }

    @Published public var isExpanded: Bool = false {
        didSet {
            updateWindowGeometry(animated: true)
        }
    }

    @Published public var visualTheme: IslandVisualTheme {
        didSet {
            UserDefaults.standard.set(visualTheme.rawValue, forKey: "skymymac_island_theme")
        }
    }

    @Published public var isLockScreenActivityEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isLockScreenActivityEnabled, forKey: "skymymac_island_lock_activity")
            applyPanelLevel()
        }
    }

    @Published public var calendarMeetingEnabled: Bool {
        didSet {
            UserDefaults.standard.set(calendarMeetingEnabled, forKey: "skymymac_island_calendar")
            if calendarMeetingEnabled {
                CalendarMeetingReader.requestAccessIfNeeded { [weak self] granted in
                    Task { @MainActor [weak self] in
                        if granted { self?.refreshCalendarMeeting() }
                    }
                }
            } else {
                upcomingMeeting = nil
            }
        }
    }

    @Published public var hydrationReminderEnabled: Bool {
        didSet {
            UserDefaults.standard.set(hydrationReminderEnabled, forKey: "skymymac_island_hydration")
            lastHydrationPromptDate = Date()
        }
    }

    @Published public var quickNoteText: String {
        didSet {
            UserDefaults.standard.set(quickNoteText, forKey: "skymymac_island_note")
        }
    }

    @Published public var todos: [IslandTodoItem] = [] {
        didSet {
            if let data = try? JSONEncoder().encode(todos) {
                UserDefaults.standard.set(data, forKey: "skymymac_island_todos")
            }
        }
    }

    @Published public var showQuickNotes: Bool = false {
        didSet {
            if showQuickNotes {
                isExpanded = true
                panel?.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: false)
            }
            updateWindowGeometry(animated: true)
        }
    }

    @Published public var showSkyAI: Bool = false {
        didSet {
            if showSkyAI {
                isExpanded = true
                panel?.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: false)
                scheduleAutoCollapseSkyAIIfIdle(delay: 30.0)
            } else {
                aiAutoCloseWork?.cancel()
                aiAutoCloseWork = nil
                SkyAIManager.shared.stopListening()
            }
            updateWindowGeometry(animated: true)
        }
    }

    @Published public var showMirror: Bool = false {
        didSet {
            if showMirror {
                isExpanded = true
            }
            updateWindowGeometry(animated: true)
        }
    }

    @Published public var showDashboard: Bool = false {
        didSet {
            if showDashboard {
                isExpanded = true
                NotchWaterTracker.shared.resetIfNewDay()
                NotchWeatherManager.shared.refreshIfStale()
            }
            updateWindowGeometry(animated: true)
        }
    }

    @Published public var showLunarOnCollapsed: Bool {
        didSet {
            UserDefaults.standard.set(showLunarOnCollapsed, forKey: "skymymac_island_lunar_collapsed")
        }
    }

    @Published public var mascotKind: NotchMascotKind {
        didSet {
            UserDefaults.standard.set(mascotKind.rawValue, forKey: "skymymac_island_mascot_kind")
        }
    }

    @Published public var volumeBrightnessHudEnabled: Bool {
        didSet {
            UserDefaults.standard.set(volumeBrightnessHudEnabled, forKey: "skymymac_island_vol_bright_hud")
        }
    }

    @Published public private(set) var activeHudKind: String? = nil // "volume" | "brightness"
    @Published public private(set) var activeHudValue: Double = 0.0
    @Published public private(set) var activeHudMuted: Bool = false

    @Published public var borderEffect: IslandBorderEffect {
        didSet {
            UserDefaults.standard.set(borderEffect.rawValue, forKey: "skymymac_island_border_effect")
        }
    }

    @Published public private(set) var targetContentSize: CGSize = CGSize(width: 280, height: 34)
    @Published public private(set) var nowPlaying = NowPlayingState()
    @Published public private(set) var albumArtImage: NSImage?
    @Published public private(set) var lyricLines: [LyricLineItem] = []
    @Published public private(set) var currentLyricText: String?
    @Published public var lyricOffsetSecs: Double = 0.0
    @Published public private(set) var currentTimeLabel: String = ""
    @Published public private(set) var cpuUsagePercent: Int = 0
    @Published public private(set) var eqHeights: [CGFloat] = [0.35, 0.75, 0.55, 0.85, 0.45]
    @Published public private(set) var beatEnergy: Double = 0.0
    @Published public private(set) var karaokeProgress: Double = 0.0
    @Published public private(set) var livePlaybackSecs: Double = 0
    @Published public private(set) var timerRemainingSecs: Int = 0
    @Published public private(set) var timerRunning: Bool = false
    @Published public private(set) var isPomodoroBreak: Bool = false
    @Published public private(set) var timerTitle: String = ""
    @Published public private(set) var isAlarmTimer: Bool = false
    private var isPomodoroSession: Bool = false
    @Published public private(set) var activeTranslation: TranslationResult?
    @Published public private(set) var activeBanner: IslandBannerEvent?
    @Published public private(set) var upcomingMeeting: UpcomingMeetingInfo?
    @Published public private(set) var droppedFiles: [URL] = []
    @Published public private(set) var hasPhysicalNotch: Bool = false
    @Published public private(set) var notchGapWidth: CGFloat = 0
    @Published public private(set) var notchTopClearance: CGFloat = 0
    @Published public private(set) var isHiddenIdle: Bool = false
    @Published public private(set) var isScreenLocked: Bool = false

    /// Hides stale paused YouTube / browser tabs on the compact notch after 10s of pause.
    public var shouldShowCompactMedia: Bool {
        guard nowPlaying.hasSession else { return false }
        if nowPlaying.isPlaying { return true }
        if let pausedAt = pausedSince, Date().timeIntervalSince(pausedAt) >= 10.0 {
            return false
        }
        return true
    }

    private var panel: NSPanel?
    private var hostingView: NSHostingView<DynamicIslandRootView>?
    private var pollTimer: Timer?
    private var animTimer: Timer?
    private var hoverExpandWork: DispatchWorkItem?
    private var hoverCollapseWork: DispatchWorkItem?
    private var aiAutoCloseWork: DispatchWorkItem?
    private var isHoveringIsland: Bool = false
    private var bannerDismissWork: DispatchWorkItem?
    private var hudDismissWork: DispatchWorkItem?
    private var lastObservedVolume: Float = -1
    private var lastObservedMuted: Bool = false
    private var lastObservedBrightness: Float = -1
    private var hudPollTickCount: Int = 0
    private var lastPositionAnchorDate: Date = Date()
    private var pausedSince: Date?
    private var lastHydrationPromptDate: Date = Date()
    private var lastCalendarCheckDate: Date = .distantPast
    private var beatPhase: Double = 0.0
    private var cancellables: Set<AnyCancellable> = []
    private var screenLockObserver: NSObjectProtocol?
    private var screenUnlockObserver: NSObjectProtocol?
    private var lastKnownPluggedIn: Bool?
    private var lastKnownAirPodsConnected: Bool?
    private var lastArtKey: String = ""
    private var lastLyricsKey: String = ""
    private var lyricsCache: [String: [LyricLineItem]] = [:]
    private var isQueryingMedia = false
    private var mediaStreamProcess: Process?
    private var mediaStreamPipe: Pipe?
    private var mediaStreamBuffer = Data()

    private static let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return df
    }()

    private init() {
        if UserDefaults.standard.object(forKey: "skymymac_island_enabled") != nil {
            self.isEnabled = UserDefaults.standard.bool(forKey: "skymymac_island_enabled")
        } else {
            self.isEnabled = true
        }
        let rawMode = UserDefaults.standard.integer(forKey: "skymymac_island_mode")
        self.displayMode = DynamicIslandDisplayMode(rawValue: rawMode) ?? .alwaysVisible

        if UserDefaults.standard.object(forKey: "skymymac_island_lyrics") != nil {
            self.showLyrics = UserDefaults.standard.bool(forKey: "skymymac_island_lyrics")
        } else {
            self.showLyrics = true
        }
        if UserDefaults.standard.object(forKey: "skymymac_island_hover") != nil {
            self.expandOnHover = UserDefaults.standard.bool(forKey: "skymymac_island_hover")
        } else {
            self.expandOnHover = true
        }
        if UserDefaults.standard.object(forKey: "skymymac_island_hide_fs") != nil {
            self.hideInFullscreen = UserDefaults.standard.bool(forKey: "skymymac_island_hide_fs")
        } else {
            self.hideInFullscreen = true
        }
        if UserDefaults.standard.object(forKey: "skymymac_island_glass_opacity") != nil {
            self.glassOpacity = max(0.0, min(0.90, UserDefaults.standard.double(forKey: "skymymac_island_glass_opacity")))
        } else {
            self.glassOpacity = 0.42
        }
        if UserDefaults.standard.object(forKey: "skymymac_island_scale") != nil {
            self.islandScale = max(0.75, min(1.70, UserDefaults.standard.double(forKey: "skymymac_island_scale")))
        } else {
            self.islandScale = 1.0
        }
        if UserDefaults.standard.object(forKey: "skymymac_island_collapsed_scale") != nil {
            self.collapsedWidthScale = max(0.75, min(2.20, UserDefaults.standard.double(forKey: "skymymac_island_collapsed_scale")))
        } else {
            self.collapsedWidthScale = 1.0
        }
        let rawTheme = UserDefaults.standard.string(forKey: "skymymac_island_theme") ?? ""
        self.visualTheme = IslandVisualTheme(rawValue: rawTheme) ?? .neonPulse
        let rawBorder = UserDefaults.standard.string(forKey: "skymymac_island_border_effect") ?? ""
        self.borderEffect = IslandBorderEffect(rawValue: rawBorder) ?? .liquidPrism
        if UserDefaults.standard.object(forKey: "skymymac_island_lunar_collapsed") != nil {
            self.showLunarOnCollapsed = UserDefaults.standard.bool(forKey: "skymymac_island_lunar_collapsed")
        } else {
            self.showLunarOnCollapsed = true
        }
        let rawMascot = UserDefaults.standard.string(forKey: "skymymac_island_mascot_kind") ?? ""
        self.mascotKind = NotchMascotKind(rawValue: rawMascot) ?? .bolitas
        if UserDefaults.standard.object(forKey: "skymymac_island_vol_bright_hud") != nil {
            self.volumeBrightnessHudEnabled = UserDefaults.standard.bool(forKey: "skymymac_island_vol_bright_hud")
        } else {
            self.volumeBrightnessHudEnabled = true
        }
        if UserDefaults.standard.object(forKey: "skymymac_island_lock_activity") != nil {
            self.isLockScreenActivityEnabled = UserDefaults.standard.bool(forKey: "skymymac_island_lock_activity")
        } else {
            self.isLockScreenActivityEnabled = true
        }
        self.calendarMeetingEnabled = UserDefaults.standard.bool(forKey: "skymymac_island_calendar")
        self.hydrationReminderEnabled = UserDefaults.standard.bool(forKey: "skymymac_island_hydration")
        self.quickNoteText = UserDefaults.standard.string(forKey: "skymymac_island_note") ?? ""
        if let todoData = UserDefaults.standard.data(forKey: "skymymac_island_todos"),
           let decoded = try? JSONDecoder().decode([IslandTodoItem].self, from: todoData) {
            self.todos = decoded
        }
        currentTimeLabel = Self.timeFormatter.string(from: Date())
    }

    public func start() {
        setupAccessoryAndLockObservers()
        if isEnabled {
            showIsland()
        }
    }

    public func stop() {
        cancellables.removeAll()
        let dnc = DistributedNotificationCenter.default()
        if let o = screenLockObserver { dnc.removeObserver(o); screenLockObserver = nil }
        if let o = screenUnlockObserver { dnc.removeObserver(o); screenUnlockObserver = nil }
        hideIsland()
    }

    private func setupAccessoryAndLockObservers() {
        cancellables.removeAll()
        lastKnownPluggedIn = BatteryManager.shared.isPluggedIn
        lastKnownAirPodsConnected = AirPodsManager.shared.hasConnectedAirPods

        BatteryManager.shared.$isPluggedIn
            .dropFirst()
            .sink { [weak self] plugged in
                guard let self, self.isEnabled, self.lastKnownPluggedIn != plugged else { return }
                self.lastKnownPluggedIn = plugged
                let lvl = BatteryManager.shared.currentLevel
                self.showBanner(IslandBannerEvent(
                    icon: plugged ? "bolt.fill" : "battery.75",
                    title: plugged
                        ? tr("Đã cắm sạc • \(lvl)%", "Charger Connected • \(lvl)%")
                        : tr("Đã rút sạc • \(lvl)%", "Unplugged • \(lvl)%"),
                    tintName: plugged ? "green" : "orange"
                ))
            }
            .store(in: &cancellables)

        AirPodsManager.shared.$hasConnectedAirPods
            .dropFirst()
            .sink { [weak self] connected in
                guard let self, self.isEnabled, self.lastKnownAirPodsConnected != connected else { return }
                self.lastKnownAirPodsConnected = connected
                if connected {
                    let ap = AirPodsManager.shared
                    let batText = [
                        ap.leftBattery.map { "L \($0)%" },
                        ap.rightBattery.map { "R \($0)%" },
                        ap.caseBattery.map { "Hộp \($0)%" }
                    ].compactMap { $0 }.joined(separator: " • ")
                    let name = ap.deviceName.isEmpty ? "AirPods" : ap.deviceName
                    self.showBanner(IslandBannerEvent(
                        icon: "airpodspro",
                        title: name,
                        subtitle: batText.isEmpty ? tr("Đã kết nối", "Connected") : batText,
                        tintName: "cyan"
                    ))
                }
            }
            .store(in: &cancellables)

        let dnc = DistributedNotificationCenter.default()
        screenLockObserver = dnc.addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isScreenLocked = true
                if self.isLockScreenActivityEnabled && (self.nowPlaying.isPlaying || self.timerRunning) {
                    self.applyPanelLevel()
                    self.panel?.orderFrontRegardless()
                }
            }
        }
        screenUnlockObserver = dnc.addObserver(forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isScreenLocked = false
                self.applyPanelLevel()
                if self.isLockScreenActivityEnabled && (self.nowPlaying.isPlaying || self.timerRunning) {
                    self.showBanner(IslandBannerEvent(
                        icon: self.nowPlaying.isPlaying ? "music.note" : "timer",
                        title: self.nowPlaying.isPlaying ? self.nowPlaying.title : tr("Đếm ngược \(self.timerLabel)", "Timer \(self.timerLabel)"),
                        subtitle: self.nowPlaying.isPlaying ? self.nowPlaying.artist : nil,
                        tintName: "purple"
                    ))
                }
            }
        }
    }

    private func applyPanelLevel() {
        guard let panel else { return }
        if isLockScreenActivityEnabled && isScreenLocked {
            panel.level = .screenSaver
        } else {
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        }
    }

    public func showBanner(_ event: IslandBannerEvent, duration: TimeInterval = 4.2) {
        bannerDismissWork?.cancel()
        activeBanner = event
        updateWindowGeometry(animated: true)
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.activeBanner?.id == event.id else { return }
                self.activeBanner = nil
                self.updateWindowGeometry(animated: true)
            }
        }
        bannerDismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    public func dismissBanner() {
        bannerDismissWork?.cancel()
        activeBanner = nil
        updateWindowGeometry(animated: true)
    }

    public func addTodo(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        todos.insert(IslandTodoItem(text: trimmed), at: 0)
        if todos.count > 20 { todos = Array(todos.prefix(20)) }
        updateWindowGeometry(animated: true)
    }

    public func toggleTodo(_ id: UUID) {
        guard let idx = todos.firstIndex(where: { $0.id == id }) else { return }
        todos[idx].isDone.toggle()
    }

    public func removeTodo(_ id: UUID) {
        todos.removeAll { $0.id == id }
        updateWindowGeometry(animated: true)
    }

    public func setDroppedFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        droppedFiles = urls
        isExpanded = true
        updateWindowGeometry(animated: true)
    }

    public func clearDroppedFiles() {
        droppedFiles = []
        updateWindowGeometry(animated: true)
    }

    public func performDroppedFileAction(_ action: String) {
        let urls = droppedFiles
        guard !urls.isEmpty else { return }
        clearDroppedFiles()
        switch action {
        case "jpg":
            ImageToolsManager.shared.processFiles(urls, operation: .toJPEG(quality: 0.88))
            showBanner(IslandBannerEvent(icon: "photo", title: tr("Đã đổi \(urls.count) ảnh → JPG", "Converted \(urls.count) → JPG"), tintName: "green"))
        case "png":
            ImageToolsManager.shared.processFiles(urls, operation: .toPNG)
            showBanner(IslandBannerEvent(icon: "photo", title: tr("Đã đổi \(urls.count) ảnh → PNG", "Converted \(urls.count) → PNG"), tintName: "green"))
        case "webp":
            ImageToolsManager.shared.processFiles(urls, operation: .resizeMax(pixels: 1920, quality: 0.78))
            showBanner(IslandBannerEvent(icon: "photo", title: tr("Đã tối ưu \(urls.count) ảnh (1920px)", "Optimized \(urls.count) images (1920px)"), tintName: "green"))
        case "compress":
            ImageToolsManager.shared.processFiles(urls, operation: .compress(quality: 0.72))
            showBanner(IslandBannerEvent(icon: "arrow.down.right.and.arrow.up.left", title: tr("Đã nén \(urls.count) ảnh", "Compressed \(urls.count) images"), tintName: "cyan"))
        case "zip":
            let dir = urls.first?.deletingLastPathComponent() ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
            MouseBoostManager.shared.compressItems(urls: urls, in: dir, format: "zip")
            showBanner(IslandBannerEvent(icon: "archivebox.fill", title: tr("Đang nén .ZIP...", "Compressing .ZIP..."), tintName: "orange"))
        case "vid_compress", "vid_gif", "vid_audio":
            guard let videoURL = urls.first(where: { MediaDropConverter.isVideoURL($0) }) else { return }
            let op: VideoDropOperation = (action == "vid_gif") ? .toGif : (action == "vid_audio" ? .extractAudio : .compress720p)
            let startTitle = (op == .toGif)
                ? tr("🎞 Đang xuất GIF từ \(videoURL.lastPathComponent)...", "🎞 Exporting GIF...")
                : (op == .extractAudio
                    ? tr("🎵 Đang tách nhạc từ \(videoURL.lastPathComponent)...", "🎵 Extracting audio...")
                    : tr("🗜 Đang nén nhẹ video \(videoURL.lastPathComponent)...", "🗜 Compressing video..."))
            showBanner(IslandBannerEvent(icon: "film.fill", title: startTitle, tintName: "purple"), duration: 12.0)
            MediaDropConverter.processVideo(url: videoURL, operation: op) { [weak self] result in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch result {
                    case .success(let outURL):
                        let sizeMB = (try? FileManager.default.attributesOfItem(atPath: outURL.path)[.size] as? Int64).map { String(format: "%.1f MB", Double($0) / (1024 * 1024)) } ?? ""
                        self.showBanner(IslandBannerEvent(
                            icon: "checkmark.circle.fill",
                            title: tr("Xong: \(outURL.lastPathComponent) (\(sizeMB))", "Done: \(outURL.lastPathComponent) (\(sizeMB))"),
                            subtitle: tr("Đã lưu cạnh tệp gốc & hiện trong Finder", "Saved next to original"),
                            tintName: "green"
                        ), duration: 5.5)
                        NSWorkspace.shared.activateFileViewerSelecting([outURL])
                    case .failure(let err):
                        self.showBanner(IslandBannerEvent(
                            icon: "exclamationmark.triangle.fill",
                            title: tr("Lỗi xử lý video", "Video Error"),
                            subtitle: err.localizedDescription,
                            tintName: "orange"
                        ), duration: 5.0)
                    }
                }
            }
        case "shelf":
            DropShelfManager.shared.addFiles(urls, showPanel: true)
        default:
            break
        }
    }

    public func openSkyAI(startVoice: Bool = false) {
        if !isEnabled { isEnabled = true }
        showSkyAI = true
        isExpanded = true
        if startVoice {
            SkyAIManager.shared.startListening()
        }
        updateWindowGeometry(animated: true)
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
    }

    public func updateWindowGeometryPublic(animated: Bool) {
        updateWindowGeometry(animated: animated)
    }

    public func refreshCalendarMeeting() {
        guard calendarMeetingEnabled else {
            upcomingMeeting = nil
            return
        }
        DispatchQueue.global(qos: .utility).async {
            let next = CalendarMeetingReader.nextMeetingWithinHours(8.0)
            Task { @MainActor [weak self] in
                self?.upcomingMeeting = next
            }
        }
    }

    public func startPomodoro() {
        isPomodoroSession = true
        isPomodoroBreak = false
        startCountdown(seconds: 25 * 60, label: tr("Pomodoro 25p", "Pomodoro 25m"), isAlarm: false, keepPomodoro: true)
        showBanner(IslandBannerEvent(icon: "flame.fill", title: tr("Pomodoro 25 phút bắt đầu!", "Pomodoro 25m started!"), tintName: "orange"))
    }

    public func cycleVisualTheme() {
        let all = IslandVisualTheme.allCases
        if let idx = all.firstIndex(of: visualTheme) {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
                visualTheme = all[(idx + 1) % all.count]
            }
        }
    }

    public func cycleBorderEffect() {
        let all = IslandBorderEffect.allCases
        if let idx = all.firstIndex(of: borderEffect) {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) {
                borderEffect = all[(idx + 1) % all.count]
            }
        }
    }

    public func setHovered(_ hovering: Bool) {
        hoverCollapseWork?.cancel()
        hoverCollapseWork = nil
        isHoveringIsland = hovering
        if hovering {
            aiAutoCloseWork?.cancel()
            aiAutoCloseWork = nil
            if expandOnHover && !isExpanded && hoverExpandWork == nil {
                let work = DispatchWorkItem { [weak self] in
                    Task { @MainActor [weak self] in
                        self?.hoverExpandWork = nil
                        guard let self, self.expandOnHover, !self.isExpanded else { return }
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) {
                            self.isExpanded = true
                        }
                    }
                }
                hoverExpandWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
            }
        } else {
            hoverExpandWork?.cancel()
            hoverExpandWork = nil
            if showSkyAI {
                let ai = SkyAIManager.shared
                let isEmpty = ai.lastResponse.isEmpty && ai.promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                scheduleAutoCollapseSkyAIIfIdle(delay: isEmpty ? 10.0 : 22.0)
            }
            // Keep expanded while user is typing notes, using SkyAI, checking mirror/dashboard, or picking a dropped-file action
            if isExpanded && !showQuickNotes && !showSkyAI && !showMirror && !showDashboard && droppedFiles.isEmpty {
                let work = DispatchWorkItem { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self, !self.showQuickNotes, !self.showSkyAI, !self.showMirror, !self.showDashboard, self.droppedFiles.isEmpty else { return }
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
                            self.isExpanded = false
                        }
                    }
                }
                hoverCollapseWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
            }
        }
    }

    /// Automatically closes the SkyAI panel and collapses the notch after inactivity when the cursor is away.
    public func scheduleAutoCollapseSkyAIIfIdle(delay: TimeInterval = 22.0) {
        aiAutoCloseWork?.cancel()
        aiAutoCloseWork = nil
        guard showSkyAI else { return }

        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.showSkyAI else { return }
                let ai = SkyAIManager.shared
                if self.isHoveringIsland || ai.isThinking || ai.isListening || ai.isSpeaking || ai.voiceConversationMode {
                    self.scheduleAutoCollapseSkyAIIfIdle(delay: 18.0)
                    return
                }
                withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
                    self.showSkyAI = false
                    if !self.showQuickNotes && !self.showMirror && !self.showDashboard && self.droppedFiles.isEmpty {
                        self.isExpanded = false
                    }
                }
            }
        }
        aiAutoCloseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    public func toggleExpanded() {
        hoverCollapseWork?.cancel()
        withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
            isExpanded.toggle()
        }
    }

    // MARK: - Media Controls (AppleScript + Hardware Media Key Fallback)

    public func togglePlayPause() {
        if !sendAppleScriptMediaCommand("playpause") {
            Self.postMediaKey(nxKeyType: 16) // NX_KEYTYPE_PLAY
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.pollMediaAndClock()
        }
    }

    public func nextTrack() {
        if !sendAppleScriptMediaCommand("next track") {
            Self.postMediaKey(nxKeyType: 17) // NX_KEYTYPE_NEXT
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.pollMediaAndClock()
        }
    }

    public func previousTrack() {
        if !sendAppleScriptMediaCommand("previous track") {
            Self.postMediaKey(nxKeyType: 18) // NX_KEYTYPE_PREVIOUS
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.pollMediaAndClock()
        }
    }

    public func seek(to seconds: Double) {
        guard nowPlaying.hasSession, nowPlaying.durationSecs > 0 else { return }
        let clamped = max(0, min(seconds, nowPlaying.durationSecs))

        // Optimistically update local clock & lyric immediately for zero-lag UI
        nowPlaying.positionSecs = clamped
        livePlaybackSecs = clamped
        lastPositionAnchorDate = Date()
        if showLyrics, let line = LRCLyricsParser.activeLine(in: lyricLines, at: max(0, clamped + lyricOffsetSecs)) {
            currentLyricText = line
        }

        let appName = nowPlaying.appName
        if appName == "Spotify" || appName == "Apple Music" {
            let targetApp = (appName == "Apple Music") ? "Music" : "Spotify"
            let secStr = String(format: "%.2f", clamped)
            let script = "tell application \"\(targetApp)\" to set player position to \(secStr)"
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                p.arguments = ["-e", script]
                try? p.run()
            }
        } else {
            Self.setMediaRemoteElapsedTime(clamped)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.pollMediaAndClock()
        }
    }

    private typealias MRSetElapsedFn = @convention(c) (Double) -> Void
    private nonisolated static let mrSetElapsedFn: MRSetElapsedFn? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY),
              let sym = dlsym(handle, "MRMediaRemoteSetElapsedTime") else { return nil }
        return unsafeBitCast(sym, to: MRSetElapsedFn.self)
    }()

    private nonisolated static func setMediaRemoteElapsedTime(_ seconds: Double) {
        mrSetElapsedFn?(seconds)
    }

    private func sendAppleScriptMediaCommand(_ cmd: String) -> Bool {
        let appName = nowPlaying.appName
        guard appName == "Spotify" || appName == "Apple Music" else { return false }
        let targetApp = (appName == "Apple Music") ? "Music" : "Spotify"
        let script = "tell application \"\(targetApp)\" to \(cmd)"
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", script]
            try? p.run()
        }
        return true
    }

    private nonisolated static func postMediaKey(nxKeyType: Int32) {
        func doKey(down: Bool) {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
            let data1 = Int((nxKeyType << 16) | (down ? 0xa00 : 0xb00))
            let ev = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            )
            ev?.cgEvent?.post(tap: .cghidEventTap)
        }
        doKey(down: true)
        doKey(down: false)
    }

    // MARK: - Window Lifecycle & Notch Geometry

    private func showIsland() {
        if panel == nil {
            let rootView = DynamicIslandRootView(manager: self)
            let host = NSHostingView(rootView: rootView)
            host.wantsLayer = true
            host.layer?.backgroundColor = NSColor.clear.cgColor

            let p = SkyIslandPanel(
                contentRect: computeTargetRect(),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.becomesKeyOnlyIfNeeded = false
            p.isFloatingPanel = true
            p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = false
            p.hidesOnDeactivate = false
            p.contentView = host
            self.hostingView = host
            self.panel = p
        }
        updateWindowGeometry(animated: false)
        panel?.orderFrontRegardless()
        startMediaStream()
        startTimers()
        pollMediaAndClock()
    }

    private func hideIsland() {
        hoverExpandWork?.cancel()
        hoverExpandWork = nil
        hoverCollapseWork?.cancel()
        hoverCollapseWork = nil
        aiAutoCloseWork?.cancel()
        aiAutoCloseWork = nil
        bannerDismissWork?.cancel()
        bannerDismissWork = nil
        hudDismissWork?.cancel()
        hudDismissWork = nil
        stopMediaStream()
        pollTimer?.invalidate()
        pollTimer = nil
        animTimer?.invalidate()
        animTimer = nil
        if showMirror { showMirror = false }
        if showSkyAI { showSkyAI = false }
        if showQuickNotes { showQuickNotes = false }
        if showDashboard { showDashboard = false }
        if isExpanded { isExpanded = false }
        panel?.orderOut(nil)
    }

    public func willSleep() {
        if showMirror { showMirror = false }
        if showSkyAI { showSkyAI = false }
        pollTimer?.invalidate()
        pollTimer = nil
        animTimer?.invalidate()
        animTimer = nil
    }

    public func didWake(sleepDuration: TimeInterval) {
        guard isEnabled else { return }
        startMediaStream()
        startTimers()
        pollMediaAndClock()
    }

    private func measureNotch(for screen: NSScreen) -> (hasNotch: Bool, notchWidth: CGFloat, notchCenterX: CGFloat, topInset: CGFloat) {
        let topInset = screen.safeAreaInsets.top
        guard topInset > 0 else {
            return (false, 0, screen.frame.midX, 0)
        }
        if let leftArea = screen.auxiliaryTopLeftArea,
           let rightArea = screen.auxiliaryTopRightArea,
           leftArea != .zero,
           rightArea != .zero,
           rightArea.minX > leftArea.maxX {
            let rawGap = max(140, rightArea.minX - leftArea.maxX)
            let centerX = leftArea.maxX + rawGap / 2.0
            return (true, rawGap, centerX, topInset)
        }
        return (true, 184, screen.frame.midX, topInset)
    }

    private static let shadowPadX: CGFloat = 28
    private static let shadowPadBottom: CGFloat = 28

    /// Computes both the fixed transparent canvas frame (centered on notch, zero resize jitter)
    /// and the animated inner island content size so SwiftUI morphs at native 60–120 FPS ProMotion!
    private func computeLayoutMetrics() -> (canvasRect: NSRect, contentSize: CGSize, shouldHideIdle: Bool) {
        let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else {
            return (NSRect(x: 400, y: 600, width: 580, height: 420), CGSize(width: 280, height: 34), false)
        }

        let frame = screen.frame
        let geom = measureNotch(for: screen)
        let hasNotch = geom.hasNotch
        let s = CGFloat(islandScale)
        let cw = CGFloat(collapsedWidthScale)
        let gapW: CGFloat = hasNotch ? (geom.notchWidth + 8) : 0
        let topClearance: CGFloat = hasNotch ? max(6, (geom.topInset - 22) * 0.35) : 0

        if hasPhysicalNotch != hasNotch { hasPhysicalNotch = hasNotch }
        if abs(notchGapWidth - gapW) > 0.5 { notchGapWidth = gapW }
        if abs(notchTopClearance - topClearance) > 0.5 { notchTopClearance = topClearance }

        let leftWingW: CGFloat = 104 * (1.0 + (cw - 1.0) * 1.15)
        let rightWingW: CGFloat = 64 * (1.0 + (cw - 1.0) * 1.15)
        let collapsedW: CGFloat = hasNotch ? (leftWingW + gapW + rightWingW) : (236 * (1.0 + (cw - 1.0) * 1.15))
        let baseCollapsedH: CGFloat = hasNotch ? max(28, min(38, geom.topInset - 2)) : 32
        let collapsedH: CGFloat = max(26, min(54, baseCollapsedH + (cw - 1.0) * 16.0))
        let expandedW: CGFloat = max(424 * s, gapW + 236 * s)
        var baseExpandedH: CGFloat = 160
        if nowPlaying.hasSession && nowPlaying.durationSecs > 0 { baseExpandedH += 20 }
        if showLyrics && currentLyricText != nil { baseExpandedH += 34 }
        if activeTranslation != nil { baseExpandedH += 108 }
        if activeBanner != nil { baseExpandedH += 38 }
        if upcomingMeeting != nil { baseExpandedH += 26 }
        if !droppedFiles.isEmpty { baseExpandedH += 64 }
        if showQuickNotes { baseExpandedH += 132 }
        if showMirror { baseExpandedH += 164 }
        if showDashboard { baseExpandedH += 174 }
        if showSkyAI {
            let ai = SkyAIManager.shared
            var aiH: CGFloat = 136
            if ai.attachedContextLabel != nil { aiH += 24 }
            if !ai.messages.isEmpty || !ai.lastResponse.isEmpty || ai.isThinking { aiH += 136 }
            if !ai.lastSources.isEmpty { aiH += 24 }
            if ai.needsApiKeyHint { aiH += 30 }
            baseExpandedH += aiH
        }
        let expandedH: CGFloat = (baseExpandedH * s) + topClearance

        let shouldHide = (displayMode == .mediaOrHoverOnly && !shouldShowCompactMedia && !timerRunning && activeTranslation == nil && activeBanner == nil && activeHudKind == nil && !isExpanded)
        let contentW = shouldHide ? max(150, gapW) : (isExpanded ? expandedW : collapsedW)
        let contentH = shouldHide ? max(22, collapsedH - 6) : (isExpanded ? expandedH : collapsedH)

        // Fixed generous transparent canvas eliminates AppKit window-frame resize stutter
        // and guarantees outer neon bloom shadows are never clipped on any side!
        let maxCanvasW = max(collapsedW, expandedW) + Self.shadowPadX * 2
        let maxCanvasH = max(collapsedH, expandedH) + Self.shadowPadBottom + 24
        let x = geom.notchCenterX - maxCanvasW / 2.0
        let y = frame.maxY - maxCanvasH - (hasNotch ? 0 : 4)
        return (NSRect(x: x, y: y, width: maxCanvasW, height: maxCanvasH), CGSize(width: contentW, height: contentH), shouldHide)
    }

    private func computeTargetRect() -> NSRect {
        computeLayoutMetrics().canvasRect
    }

    private func updateWindowGeometry(animated: Bool) {
        guard isEnabled, let panel else { return }

        if hideInFullscreen, let screen = NSScreen.main {
            let isLikelyFullscreen = (screen.visibleFrame.height >= screen.frame.height - 2) && (NSApp.isActive == false)
            if isLikelyFullscreen && !isExpanded {
                if animated {
                    NSAnimationContext.runAnimationGroup { ctx in
                        ctx.duration = 0.25
                        panel.animator().alphaValue = 0
                    }
                } else {
                    panel.alphaValue = 0
                }
                return
            }
        }

        let metrics = computeLayoutMetrics()
        // Only resize the transparent backing canvas if needed (never animate NSWindow frame during hover morph!)
        if abs(panel.frame.width - metrics.canvasRect.width) > 2 ||
           abs(panel.frame.height - metrics.canvasRect.height) > 2 ||
           abs(panel.frame.origin.x - metrics.canvasRect.origin.x) > 2 ||
           abs(panel.frame.origin.y - metrics.canvasRect.origin.y) > 2 {
            panel.setFrame(metrics.canvasRect, display: false)
        }
        panel.alphaValue = 1.0

        let springAnim: Animation = isExpanded
            ? .spring(response: 0.42, dampingFraction: 0.72, blendDuration: 0.12)
            : .spring(response: 0.35, dampingFraction: 0.80, blendDuration: 0.10)

        if animated {
            withAnimation(springAnim) {
                if isHiddenIdle != metrics.shouldHideIdle { isHiddenIdle = metrics.shouldHideIdle }
                targetContentSize = metrics.contentSize
            }
        } else {
            if isHiddenIdle != metrics.shouldHideIdle { isHiddenIdle = metrics.shouldHideIdle }
            targetContentSize = metrics.contentSize
        }
    }

    // MARK: - Polling, Clock, EQ & Live Lyrics

    private func startTimers() {
        pollTimer?.invalidate()
        let pTimer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollMediaAndClock()
            }
        }
        RunLoop.main.add(pTimer, forMode: .common)
        pollTimer = pTimer

        animTimer?.invalidate()
        lastAnimFastMode = nowPlaying.isPlaying
        let interval: TimeInterval = nowPlaying.isPlaying ? 0.10 : 0.50
        let aTimer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickPlaybackAndEQ()
            }
        }
        RunLoop.main.add(aTimer, forMode: .common)
        animTimer = aTimer
    }

    private var lastAnimFastMode: Bool = false
    private var lastTimerSecondTick: Date = Date()

    public var timerLabel: String {
        let hrs = timerRemainingSecs / 3600
        let mins = (timerRemainingSecs % 3600) / 60
        let secs = timerRemainingSecs % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }

    public func startCountdown(minutes: Int) {
        startCountdown(seconds: max(1, minutes) * 60, label: tr("Hẹn giờ \(minutes)p", "Timer \(minutes)m"), isAlarm: false)
    }

    public func startCountdown(seconds: Int, label: String = "", isAlarm: Bool = false, keepPomodoro: Bool = false) {
        if !keepPomodoro {
            isPomodoroSession = false
            isPomodoroBreak = false
        }
        timerRemainingSecs = max(1, seconds)
        timerTitle = label.isEmpty ? (isAlarm ? tr("Báo thức", "Alarm") : tr("Đếm ngược", "Timer")) : label
        isAlarmTimer = isAlarm
        timerRunning = true
        lastTimerSecondTick = Date()
        updateWindowGeometry(animated: true)
    }

    /// Schedules a real alarm for the next occurrence of `hour:minute` (today if still ahead, otherwise tomorrow).
    @discardableResult
    public func scheduleAlarm(hour: Int, minute: Int, label: String = "", now: Date = Date()) -> (targetDate: Date, secondsFromNow: Int) {
        let cal = Calendar.current
        var comps = cal.dateComponents([.year, .month, .day], from: now)
        comps.hour = max(0, min(23, hour))
        comps.minute = max(0, min(59, minute))
        comps.second = 0
        var target = cal.date(from: comps) ?? now.addingTimeInterval(60)
        if target.timeIntervalSince(now) <= 5 {
            target = cal.date(byAdding: .day, value: 1, to: target) ?? target.addingTimeInterval(86_400)
        }
        let secs = max(1, Int(ceil(target.timeIntervalSince(now))))
        let timeStr = String(format: "%02d:%02d", comps.hour ?? hour, comps.minute ?? minute)
        let title = label.isEmpty ? tr("Báo thức \(timeStr)", "Alarm \(timeStr)") : "\(timeStr) • \(label)"
        startCountdown(seconds: secs, label: title, isAlarm: true)
        showBanner(IslandBannerEvent(
            icon: "alarm.fill",
            title: tr("⏰ Đã đặt \(title)", "⏰ Alarm set: \(title)"),
            tintName: "orange"
        ), duration: 4.0)
        return (target, secs)
    }

    public func stopCountdown() {
        timerRunning = false
        timerRemainingSecs = 0
        timerTitle = ""
        isAlarmTimer = false
        isPomodoroSession = false
        isPomodoroBreak = false
        updateWindowGeometry(animated: true)
    }

    private func ringAlarmSound(times: Int) {
        for i in 0..<max(1, times) {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 1.15) {
                (NSSound(named: "Alarm") ?? NSSound(named: "Glass") ?? NSSound(named: "Ping"))?.play()
            }
        }
    }

    public func showTranslationResult(_ res: TranslationResult) {
        activeTranslation = res
        isExpanded = true
        updateWindowGeometry(animated: true)
    }

    public func dismissTranslation() {
        activeTranslation = nil
        updateWindowGeometry(animated: true)
    }

    public func nudgeLyricOffset(by delta: Double) {
        let updated = max(-10.0, min(10.0, ((lyricOffsetSecs + delta) * 10.0).rounded() / 10.0))
        lyricOffsetSecs = updated
        if showLyrics, let line = LRCLyricsParser.activeLine(in: lyricLines, at: max(0, livePlaybackSecs + lyricOffsetSecs)) {
            currentLyricText = line
        }
    }

    private func tickPlaybackAndEQ() {
        guard isEnabled else { return }
        // Dynamically switch timer cadence: 10Hz only during active music playback, 2Hz when idle (saves ~5% CPU!)
        if nowPlaying.isPlaying != lastAnimFastMode {
            lastAnimFastMode = nowPlaying.isPlaying
            animTimer?.invalidate()
            let nextInterval: TimeInterval = nowPlaying.isPlaying ? 0.10 : 0.50
            let nextTimer = Timer(timeInterval: nextInterval, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.tickPlaybackAndEQ()
                }
            }
            RunLoop.main.add(nextTimer, forMode: .common)
            animTimer = nextTimer
        }
        if volumeBrightnessHudEnabled {
            hudPollTickCount += 1
            let hudStep = lastAnimFastMode ? 5 : 1
            if hudPollTickCount % hudStep == 0 {
                pollVolumeAndBrightnessHUD()
            }
        }
        if timerRunning {
            let now = Date()
            let delta = Int(now.timeIntervalSince(lastTimerSecondTick))
            if delta >= 1 {
                lastTimerSecondTick = now
                if timerRemainingSecs > delta {
                    timerRemainingSecs -= delta
                } else {
                    timerRemainingSecs = 0
                    if isPomodoroSession && !isPomodoroBreak {
                        NSSound(named: "Glass")?.play()
                        isPomodoroBreak = true
                        timerRemainingSecs = 5 * 60
                        timerTitle = tr("Nghỉ 5p", "Break 5m")
                        showBanner(IslandBannerEvent(
                            icon: "cup.and.saucer.fill",
                            title: tr("Hết giờ tập trung! Nghỉ 5 phút", "Focus done! Take a 5m break"),
                            tintName: "green"
                        ), duration: 6.0)
                    } else {
                        let finishedTitle = timerTitle
                        let wasAlarm = isAlarmTimer
                        isPomodoroSession = false
                        isPomodoroBreak = false
                        isAlarmTimer = false
                        timerRunning = false
                        timerTitle = ""
                        ringAlarmSound(times: wasAlarm ? 3 : 2)
                        let bannerTitle = wasAlarm
                            ? tr("⏰ Đến giờ rồi! \(finishedTitle)", "⏰ Alarm! \(finishedTitle)")
                            : tr("⏱ Đã hết giờ! \(finishedTitle)", "⏱ Time's up! \(finishedTitle)")
                        showBanner(IslandBannerEvent(
                            icon: wasAlarm ? "alarm.fill" : "timer",
                            title: bannerTitle,
                            tintName: wasAlarm ? "orange" : "green"
                        ), duration: 10.0)
                        HUDToastManager.shared.show(
                            icon: wasAlarm ? "alarm.fill" : "timer",
                            title: bannerTitle,
                            tint: wasAlarm ? Tone.warn : Tone.good,
                            duration: 5.0
                        )
                        if SkyAIManager.shared.autoSpeakVoiceReplies {
                            let spoken = wasAlarm
                                ? "Đến giờ báo thức \(finishedTitle) rồi bạn ơi!"
                                : "Đã hết giờ hẹn \(finishedTitle) rồi bạn nhé!"
                            SkyAIManager.shared.speakText(spoken)
                        }
                    }
                    updateWindowGeometry(animated: true)
                }
            }
        }
        // Hydration reminder check (every 45 min)
        if hydrationReminderEnabled, Date().timeIntervalSince(lastHydrationPromptDate) >= 45 * 60 {
            lastHydrationPromptDate = Date()
            showBanner(IslandBannerEvent(
                icon: "drop.fill",
                title: tr("💧 Đến giờ uống nước rồi!", "💧 Time to drink water!"),
                subtitle: tr("Uống 1 ngụm nước giúp tỉnh táo & bảo vệ mắt", "Stay hydrated & refreshed"),
                tintName: "cyan"
            ), duration: 7.0)
        }
        // Refresh calendar meeting every 3 minutes
        if calendarMeetingEnabled, Date().timeIntervalSince(lastCalendarCheckDate) >= 180 {
            lastCalendarCheckDate = Date()
            refreshCalendarMeeting()
        }
        // Check if paused media exceeded 10s idle threshold on compact notch
        if nowPlaying.hasSession && !nowPlaying.isPlaying, let pausedAt = pausedSince {
            let pausedDur = Date().timeIntervalSince(pausedAt)
            if pausedDur >= 10.0 && pausedDur < 10.4 && !isExpanded {
                updateWindowGeometry(animated: true)
            }
        }

        if nowPlaying.hasSession && nowPlaying.isPlaying {
            let elapsed = Date().timeIntervalSince(lastPositionAnchorDate)
            let estimatedPos = nowPlaying.positionSecs + elapsed
            if abs(livePlaybackSecs - estimatedPos) >= 0.08 {
                livePlaybackSecs = estimatedPos
            }
            let adjPos = max(0, estimatedPos + lyricOffsetSecs)
            if let line = LRCLyricsParser.activeLine(in: lyricLines, at: adjPos) {
                if currentLyricText != line {
                    currentLyricText = line
                    karaokeProgress = 0.08
                    if isExpanded { updateWindowGeometry(animated: true) }
                } else {
                    karaokeProgress = min(1.0, karaokeProgress + 0.045)
                }
            }
            if !AppThemeManager.shared.reduceEffectsMode {
                beatPhase += 0.48
                let bass = 0.5 + 0.5 * sin(beatPhase * 1.45)
                let drop = 0.5 + 0.5 * sin(beatPhase * 0.65 + 1.1)
                beatEnergy = min(1.0, max(0.15, bass * 0.65 + drop * 0.35))
                eqHeights = [
                    CGFloat(max(0.22, min(1.0, 0.25 + bass * 0.55 + Double.random(in: -0.10...0.15)))),
                    CGFloat(max(0.28, min(1.0, 0.35 + drop * 0.60 + Double.random(in: -0.10...0.12)))),
                    CGFloat(max(0.32, min(1.0, 0.40 + beatEnergy * 0.58 + Double.random(in: -0.08...0.12)))),
                    CGFloat(max(0.26, min(1.0, 0.32 + bass * 0.58 + Double.random(in: -0.10...0.14)))),
                    CGFloat(max(0.20, min(1.0, 0.24 + drop * 0.50 + Double.random(in: -0.10...0.14))))
                ]
            } else if beatEnergy != 0.0 {
                beatEnergy = 0.0
            }
        } else {
            // Avoid firing objectWillChange 10x/sec when idle!
            if beatEnergy != 0.0 { beatEnergy = 0.0 }
            if abs(livePlaybackSecs - nowPlaying.positionSecs) > 0.05 {
                livePlaybackSecs = nowPlaying.positionSecs
            }
        }
    }

    private func pollVolumeAndBrightnessHUD() {
        let (vol, muted) = Self.readDefaultOutputVolume()
        if lastObservedVolume < 0 {
            lastObservedVolume = vol
            lastObservedMuted = muted
        } else if abs(vol - lastObservedVolume) >= 0.015 || muted != lastObservedMuted {
            lastObservedVolume = vol
            lastObservedMuted = muted
            showLiveHUD(kind: "volume", value: Double(vol), muted: muted)
        }

        if let bright = Self.readBuiltInDisplayBrightness() {
            if lastObservedBrightness < 0 {
                lastObservedBrightness = bright
            } else if abs(bright - lastObservedBrightness) >= 0.015 {
                lastObservedBrightness = bright
                showLiveHUD(kind: "brightness", value: Double(bright), muted: false)
            }
        }
    }

    private func showLiveHUD(kind: String, value: Double, muted: Bool) {
        hudDismissWork?.cancel()
        activeHudKind = kind
        activeHudValue = max(0, min(1, value))
        activeHudMuted = muted
        updateWindowGeometry(animated: true)
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.activeHudKind = nil
                self.updateWindowGeometry(animated: true)
            }
        }
        hudDismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }

    private nonisolated static func readDefaultOutputVolume() -> (volume: Float, muted: Bool) {
        var devID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devID) == noErr,
              devID != 0 else { return (0, false) }

        var vol: Float32 = 0
        var volSize = UInt32(MemoryLayout<Float32>.size)
        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        _ = AudioObjectGetPropertyData(devID, &volAddr, 0, nil, &volSize, &vol)

        var muted: UInt32 = 0
        var muteSize = UInt32(MemoryLayout<UInt32>.size)
        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        _ = AudioObjectGetPropertyData(devID, &muteAddr, 0, nil, &muteSize, &muted)
        return (vol, muted != 0)
    }

    private typealias DSGetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private nonisolated static let dsGetBrightnessFn: DSGetBrightnessFn? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let sym = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(sym, to: DSGetBrightnessFn.self)
    }()

    private nonisolated static func readBuiltInDisplayBrightness() -> Float? {
        guard let fn = dsGetBrightnessFn else { return nil }
        var b: Float = 0
        let mainID = CGMainDisplayID()
        guard fn(mainID, &b) == 0, b >= 0, b <= 1 else { return nil }
        return b
    }

    private var nativePosSyncCounter: Int = 0

    private func pollMediaAndClock() {
        let nextTime = Self.timeFormatter.string(from: Date())
        if currentTimeLabel != nextTime { currentTimeLabel = nextTime }
        let nextCPU = Int(SystemMonitorManager.shared.cpuUsagePercent.rounded())
        if cpuUsagePercent != nextCPU { cpuUsagePercent = nextCPU }

        // Real-time MediaRemote stream handles instant track/play/pause/seek updates without spawning osascript every 1.5s.
        // Only run an occasional drift sync (every ~12s) when playing Spotify/Apple Music with missing metadata.
        if let proc = mediaStreamProcess, proc.isRunning {
            guard nowPlaying.hasSession, nowPlaying.isPlaying, !isQueryingMedia else { return }
            nativePosSyncCounter += 1
            guard nativePosSyncCounter % 8 == 0 || nowPlaying.durationSecs <= 0 else { return }
            let runningIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
            guard runningIDs.contains("com.spotify.client") || runningIDs.contains("com.apple.Music") else { return }
            isQueryingMedia = true
            DispatchQueue.global(qos: .utility).async {
                let native = Self.querySpotifyOrAppleMusic()
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isQueryingMedia = false
                    guard let native,
                          native.title.caseInsensitiveCompare(self.nowPlaying.title) == .orderedSame else { return }
                    if self.nowPlaying.appName == "Now Playing" {
                        self.nowPlaying.appName = native.appName
                    }
                    if native.durationSecs > 0 {
                        self.nowPlaying.durationSecs = native.durationSecs
                    }
                    self.nowPlaying.isPlaying = native.isPlaying
                    if abs(native.positionSecs - self.livePlaybackSecs) > 0.7 {
                        self.nowPlaying.positionSecs = native.positionSecs
                        self.livePlaybackSecs = native.positionSecs
                        self.lastPositionAnchorDate = Date()
                        if self.showLyrics,
                           let line = LRCLyricsParser.activeLine(in: self.lyricLines, at: max(0, native.positionSecs + self.lyricOffsetSecs)) {
                            self.currentLyricText = line
                        }
                    }
                }
            }
            return
        }

        guard !isQueryingMedia else { return }
        isQueryingMedia = true

        DispatchQueue.global(qos: .utility).async {
            let fetched = Self.queryActiveMediaSession()
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isQueryingMedia = false
                self.applyNowPlayingState(fetched)
            }
        }
    }

    private func applyNowPlayingState(_ fetched: NowPlayingState) {
        let changedTrack = fetched.trackKey != self.nowPlaying.trackKey
        let changedPlaying = fetched.isPlaying != self.nowPlaying.isPlaying || fetched.hasSession != self.nowPlaying.hasSession
        var merged = fetched
        if !changedTrack,
           merged.appName == "Now Playing",
           self.nowPlaying.appName == "Spotify" || self.nowPlaying.appName == "Apple Music" {
            merged.appName = self.nowPlaying.appName
        }
        self.nowPlaying = merged
        self.lastPositionAnchorDate = Date()
        if merged.hasSession && merged.isPlaying {
            self.pausedSince = nil
        } else if merged.hasSession && !merged.isPlaying {
            if self.pausedSince == nil {
                self.pausedSince = Date()
            }
        } else {
            self.pausedSince = nil
        }

        // Always update album art if artKey changed (e.g. Spotify delivers artwork slightly after track title)
        self.updateAlbumArt(for: merged)

        if changedTrack {
            self.lyricOffsetSecs = 0.0
            if self.showLyrics {
                self.fetchLyricsIfNeeded(for: merged)
            } else {
                self.lyricLines = []
                self.currentLyricText = nil
            }
        }
        if changedTrack || changedPlaying {
            self.updateWindowGeometry(animated: true)
        }
    }

    private nonisolated static func resolvedMediaRemoteDylibPath() -> String? {
        let candidates: [String] = [
            Bundle.main.url(forResource: "libSkyMediaRemote", withExtension: "dylib")?.path ?? "",
            "/Applications/SkyMyMac.app/Contents/Resources/libSkyMediaRemote.dylib"
        ]
        return candidates.first { !$0.isEmpty && FileManager.default.fileExists(atPath: $0) }
    }

    private func startMediaStream() {
        stopMediaStream()
        guard let dylibPath = Self.resolvedMediaRemoteDylibPath() else { return }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [
            "-MDynaLoader",
            "-e",
            "my $l = DynaLoader::dl_load_file($ARGV[0], 0) or exit 1; my $s = DynaLoader::dl_find_symbol($l, 'sky_stream_now_playing') or exit 1; DynaLoader::dl_install_xsub('main::sky_stream_now_playing', $s); sky_stream_now_playing();",
            dylibPath
        ]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice

        mediaStreamBuffer.removeAll(keepingCapacity: false)
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.mediaStreamBuffer.append(chunk)
                while let nlIndex = self.mediaStreamBuffer.firstIndex(of: 0x0A) {
                    let lineData = self.mediaStreamBuffer.subdata(in: 0..<nlIndex)
                    self.mediaStreamBuffer.removeSubrange(0...nlIndex)
                    if let parsed = Self.parseMediaRemoteJSONData(lineData) {
                        self.applyNowPlayingState(parsed)
                    } else if !lineData.isEmpty {
                        // Empty `{}` JSON means media stopped
                        if let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any], obj.isEmpty {
                            self.applyNowPlayingState(NowPlayingState())
                        }
                    }
                }
            }
        }

        do {
            try p.run()
            self.mediaStreamProcess = p
            self.mediaStreamPipe = pipe
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
        }
    }

    private func stopMediaStream() {
        mediaStreamPipe?.fileHandleForReading.readabilityHandler = nil
        if let p = mediaStreamProcess, p.isRunning {
            p.terminate()
        }
        mediaStreamProcess = nil
        mediaStreamPipe = nil
        mediaStreamBuffer.removeAll(keepingCapacity: false)
    }

    private nonisolated static func parseMediaRemoteJSONData(_ data: Data) -> NowPlayingState? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawTitle = json["title"] as? String else {
            return nil
        }
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }

        let artist = (json["artist"] as? String) ?? ""
        let album = (json["album"] as? String) ?? ""
        let duration = (json["duration"] as? Double) ?? 0
        let baseElapsed = (json["elapsed"] as? Double) ?? 0
        let rate = (json["rate"] as? Double) ?? 0
        let isPlaying = rate > 0.01

        var liveElapsed = baseElapsed
        if isPlaying, let tsUnix = json["timestamp"] as? Double {
            let delta = Date().timeIntervalSince1970 - tsUnix
            if delta >= 0 {
                liveElapsed = max(0, baseElapsed + delta * rate)
            }
        }
        let artB64 = (json["artworkBase64"] as? String) ?? ""

        return NowPlayingState(
            hasSession: true,
            isPlaying: isPlaying,
            title: title,
            artist: artist,
            album: album,
            appName: "Now Playing",
            durationSecs: max(0, duration),
            positionSecs: max(0, liveElapsed),
            artURL: "",
            artBase64: artB64
        )
    }

    private nonisolated static func queryMediaRemote() -> NowPlayingState? {
        guard let dylibPath = resolvedMediaRemoteDylibPath() else { return nil }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [
            "-MDynaLoader",
            "-e",
            "my $l = DynaLoader::dl_load_file($ARGV[0], 0) or exit 1; my $s = DynaLoader::dl_find_symbol($l, 'sky_print_now_playing') or exit 1; DynaLoader::dl_install_xsub('main::sky_print_now_playing', $s); sky_print_now_playing();",
            dylibPath
        ]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        // CRITICAL: Drain stdout pipe BEFORE waitUntilExit() to prevent 64 KB pipe buffer deadlock!
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        return parseMediaRemoteJSONData(data)
    }

    private nonisolated static func queryActiveMediaSession() -> NowPlayingState {
        // 0. Native macOS MediaRemote.framework (same live source as Control Center: YouTube, Spotify, Music, Safari, Edge, Chrome...)
        if let mrState = queryMediaRemote() {
            return mrState
        }

        // 1. Try `media-control get` if user has media-control CLI installed (supports Chrome/YouTube/all players)
        for mcPath in ["/opt/homebrew/bin/media-control", "/usr/local/bin/media-control"] {
            if FileManager.default.isExecutableFile(atPath: mcPath) {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: mcPath)
                p.arguments = ["get"]
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = FileHandle.nullDevice
                if (try? p.run()) != nil {
                    // Drain stdout pipe BEFORE waitUntilExit() to avoid 64 KB pipe deadlock on large artwork JSON
                    let outData = pipe.fileHandleForReading.readDataToEndOfFile()
                    p.waitUntilExit()
                    if p.terminationStatus == 0,
                       let json = try? JSONSerialization.jsonObject(with: outData) as? [String: Any],
                       let title = (json["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !title.isEmpty {
                        let bundle = (json["bundleIdentifier"] as? String) ?? ""
                        let friendly: String = {
                            if bundle.localizedCaseInsensitiveContains("spotify") { return "Spotify" }
                            if bundle.localizedCaseInsensitiveContains("music") { return "Apple Music" }
                            if bundle.localizedCaseInsensitiveContains("chrome") { return "Chrome" }
                            if bundle.localizedCaseInsensitiveContains("safari") { return "Safari" }
                            return "Media"
                        }()
                        return NowPlayingState(
                            hasSession: true,
                            isPlaying: (json["playing"] as? Bool) ?? false,
                            title: title,
                            artist: (json["artist"] as? String) ?? "",
                            album: (json["album"] as? String) ?? "",
                            appName: friendly,
                            durationSecs: max(0, (json["duration"] as? Double) ?? 0),
                            positionSecs: max(0, (json["elapsedTime"] as? Double) ?? 0),
                            artURL: "",
                            artBase64: (json["artworkData"] as? String) ?? ""
                        )
                    }
                }
            }
        }

        // 2. Native zero-dependency batched AppleScript checking ONLY already-running Spotify / Music
        if let native = querySpotifyOrAppleMusic() {
            return native
        }

        // 3. Browser media tab detection (Spotify Web, YouTube, YouTube Music, SoundCloud, ZingMP3)
        let runningBundleIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        if let browserMedia = queryBrowserMedia(runningBundleIDs: runningBundleIDs) {
            return browserMedia
        }

        return NowPlayingState()
    }

    private nonisolated static func querySpotifyOrAppleMusic() -> NowPlayingState? {
        let runningBundleIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let spotifyRunning = runningBundleIDs.contains("com.spotify.client")
        let musicRunning = runningBundleIDs.contains("com.apple.Music")
        guard spotifyRunning || musicRunning else { return nil }

        let script = #"""
        set TAB to ASCII character 9
        if application "Spotify" is running then
            try
                tell application "Spotify"
                    set st to player state as string
                    if st is "playing" or st is "paused" then
                        return "Spotify" & TAB & st & TAB & (name of current track) & TAB & (artist of current track) & TAB & (album of current track) & TAB & ((duration of current track) / 1000) & TAB & (player position) & TAB & (artwork url of current track)
                    end if
                end tell
            end try
        end if
        if application "Music" is running then
            try
                tell application "Music"
                    set st to player state as string
                    if st is "playing" or st is "paused" then
                        return "Apple Music" & TAB & st & TAB & (name of current track) & TAB & (artist of current track) & TAB & (album of current track) & TAB & (duration of current track) & TAB & (player position) & TAB & ""
                    end if
                end tell
            end try
        end if
        return ""
        """#
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let parts = out.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        if parts.count >= 7, !parts[2].isEmpty {
            let dur = Double(parts[5].replacingOccurrences(of: ",", with: ".")) ?? 0
            let pos = Double(parts[6].replacingOccurrences(of: ",", with: ".")) ?? 0
            return NowPlayingState(
                hasSession: true,
                isPlaying: parts[1] == "playing",
                title: parts[2],
                artist: parts[3],
                album: parts[4],
                appName: parts[0],
                durationSecs: max(0, dur),
                positionSecs: max(0, pos),
                artURL: parts.count >= 8 ? parts[7] : "",
                artBase64: ""
            )
        }
        return nil
    }

    private nonisolated static func queryBrowserMedia(runningBundleIDs: Set<String>) -> NowPlayingState? {
        let chromiumApps: [(bundle: String, name: String)] = [
            ("com.microsoft.edgemac", "Microsoft Edge"),
            ("com.google.Chrome", "Google Chrome"),
            ("company.thebrowser.Browser", "Arc"),
            ("com.brave.Browser", "Brave Browser"),
            ("com.coccoc.Coccoc", "CocCoc")
        ]

        for app in chromiumApps where runningBundleIDs.contains(app.bundle) {
            let script = """
            set TAB to ASCII character 9
            tell application "\(app.name)"
                try
                    set ft to active tab of front window
                    set fu to URL of ft
                    if fu contains "open.spotify.com" or fu contains "music.youtube.com" or fu contains "youtube.com/watch" or fu contains "soundcloud.com" or fu contains "zingmp3.vn" then
                        return (title of ft) & TAB & fu
                    end if
                end try
                repeat with w in windows
                    repeat with t in tabs of w
                        set u to URL of t
                        if u contains "open.spotify.com" or u contains "music.youtube.com" or u contains "youtube.com/watch" or u contains "soundcloud.com" or u contains "zingmp3.vn" then
                            return (title of t) & TAB & u
                        end if
                    end repeat
                end repeat
            end tell
            return ""
            """
            if let state = runBrowserAppleScript(script) {
                return state
            }
        }

        if runningBundleIDs.contains("com.apple.Safari") {
            let script = """
            set TAB to ASCII character 9
            tell application "Safari"
                repeat with w in windows
                    repeat with t in tabs of w
                        set u to URL of t
                        if u contains "open.spotify.com" or u contains "music.youtube.com" or u contains "youtube.com/watch" or u contains "soundcloud.com" or u contains "zingmp3.vn" then
                            return (name of t) & TAB & u
                        end if
                    end repeat
                end repeat
            end tell
            return ""
            """
            if let state = runBrowserAppleScript(script) {
                return state
            }
        }

        // Fallback via CGWindowListCopyWindowInfo if AppleEvents to browser isn't permitted
        let browserNames = Set(chromiumApps.map(\.name) + ["Safari"])
        if let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for info in infoList {
                guard let owner = info[kCGWindowOwnerName as String] as? String,
                      browserNames.contains(where: { owner.localizedCaseInsensitiveContains($0) }),
                      let title = info[kCGWindowName as String] as? String,
                      !title.isEmpty else { continue }
                if let parsed = BrowserMediaParser.parse(tabTitle: title, urlString: "") {
                    return parsed
                }
            }
        }
        return nil
    }

    private nonisolated static func runBrowserAppleScript(_ script: String) -> NowPlayingState? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let parts = out.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2, !parts[0].isEmpty else { return nil }
        return BrowserMediaParser.parse(tabTitle: parts[0], urlString: parts[1])
    }

    private func updateAlbumArt(for state: NowPlayingState) {
        let artKey = "\(state.trackKey)|\(state.artURL)|\(state.artBase64.count)"
        guard artKey != lastArtKey else { return }
        lastArtKey = artKey

        if !state.artBase64.isEmpty, let data = Data(base64Encoded: state.artBase64), let img = NSImage(data: data) {
            albumArtImage = img
            return
        }
        if !state.artURL.isEmpty, let url = URL(string: state.artURL) {
            Task {
                if let (data, _) = try? await URLSession.shared.data(from: url), let img = NSImage(data: data) {
                    await MainActor.run {
                        self.albumArtImage = img
                    }
                }
            }
            return
        }
        albumArtImage = nil
    }

    private func fetchLyricsIfNeeded(for state: NowPlayingState) {
        guard state.hasSession, !state.title.isEmpty else {
            lyricLines = []
            currentLyricText = nil
            return
        }
        let key = state.trackKey
        if let cached = lyricsCache[key] {
            lyricLines = cached
            currentLyricText = LRCLyricsParser.activeLine(in: cached, at: state.positionSecs)
            return
        }
        guard key != lastLyricsKey else { return }
        lastLyricsKey = key
        lyricLines = []
        currentLyricText = nil

        let title = Self.cleanTrackMetadata(state.title)
        let artist = Self.cleanTrackMetadata(state.artist)
        let duration = state.durationSecs

        Task {
            do {
                let parsed = try await Self.lookupLyrics(title: title, artist: artist, durationSecs: duration)
                await MainActor.run {
                    if self.lyricsCache.count >= 50 {
                        self.lyricsCache.removeAll()
                    }
                    self.lyricsCache[key] = parsed
                    if self.nowPlaying.trackKey == key {
                        self.lyricLines = parsed
                        self.currentLyricText = LRCLyricsParser.activeLine(in: parsed, at: self.nowPlaying.positionSecs)
                    }
                }
            } catch {
                await MainActor.run {
                    if self.lastLyricsKey == key {
                        self.lastLyricsKey = ""
                    }
                }
            }
        }
    }

    private nonisolated static func cleanTrackMetadata(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let patterns = [
            #"\s*\((?:feat\.|ft\.|official|lyric|audio|video|mv|remaster|live|ver\.|version)[^)]*\)"#,
            #"\s*\[(?:feat\.|ft\.|official|lyric|audio|video|mv|remaster|live)[^\]]*\]"#
        ]
        for pat in patterns {
            if let regex = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) {
                s = regex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
            }
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func lookupLyrics(title: String, artist: String, durationSecs: Double) async throws -> [LyricLineItem] {
        // 1. Try /api/get without strict album_name (avoids Single vs Album mismatch)
        var getComps = URLComponents(string: "https://lrclib.net/api/get")!
        var getItems = [URLQueryItem(name: "track_name", value: title)]
        if !artist.isEmpty { getItems.append(URLQueryItem(name: "artist_name", value: artist)) }
        if durationSecs >= 15 { getItems.append(URLQueryItem(name: "duration", value: String(Int(durationSecs.rounded())))) }
        getComps.queryItems = getItems

        var plainFallback: String?
        if let getURL = getComps.url {
            let (data, resp) = try await URLSession.shared.data(from: getURL)
            if let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let synced = json["syncedLyrics"] as? String, !synced.isEmpty {
                    let lines = LRCLyricsParser.parse(synced)
                    if !lines.isEmpty { return lines }
                }
                if let plain = json["plainLyrics"] as? String, !plain.isEmpty {
                    plainFallback = plain
                }
            }
        }

        // 2. Fallback to /api/search (handles slight duration/title/artist differences across editions)
        let queries: [[URLQueryItem]] = [
            artist.isEmpty
                ? [URLQueryItem(name: "q", value: title)]
                : [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)],
            [URLQueryItem(name: "q", value: artist.isEmpty ? title : "\(title) \(artist)")]
        ]
        for qItems in queries {
            var searchComps = URLComponents(string: "https://lrclib.net/api/search")!
            searchComps.queryItems = qItems
            guard let searchURL = searchComps.url else { continue }
            let (data, resp) = try await URLSession.shared.data(from: searchURL)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  !arr.isEmpty else { continue }

            // Prefer closest duration match with syncedLyrics
            let sorted = arr.sorted { a, b in
                let da = abs(((a["duration"] as? Double) ?? durationSecs) - durationSecs)
                let db = abs(((b["duration"] as? Double) ?? durationSecs) - durationSecs)
                return da < db
            }
            if let syncedMatch = sorted.first(where: { ($0["syncedLyrics"] as? String)?.isEmpty == false }),
               let synced = syncedMatch["syncedLyrics"] as? String {
                let lines = LRCLyricsParser.parse(synced)
                if !lines.isEmpty { return lines }
            }
            if plainFallback == nil,
               let plainMatch = sorted.first(where: { ($0["plainLyrics"] as? String)?.isEmpty == false }),
               let plain = plainMatch["plainLyrics"] as? String {
                plainFallback = plain
            }
        }

        // 3. Fallback to plainLyrics distributed across track duration when synced LRC isn't available
        if let plainFallback {
            return LRCLyricsParser.parsePlainLyrics(plainFallback, durationSecs: durationSecs)
        }
        return []
    }
}

// MARK: - SwiftUI Liquid Glass Notch View

struct VisualEffectGlassView: NSViewRepresentable {
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.wantsLayer = true
        nsView.layer?.cornerRadius = cornerRadius
        nsView.layer?.cornerCurve = .continuous
        nsView.layer?.masksToBounds = true
    }
}

private struct MarqueeText: View {
    let text: String
    let font: Font
    let color: Color
    var speed: Double = 28.0
    var gap: CGFloat = 26.0

    @State private var textWidth: CGFloat = 0
    @State private var containerWidth: CGFloat = 0
    @State private var offset: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let avail = geo.size.width
            let needsScroll = textWidth > avail + 2

            ZStack(alignment: .leading) {
                Text(text)
                    .font(font)
                    .foregroundColor(.clear)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .background(
                        GeometryReader { tg in
                            Color.clear
                                .onAppear {
                                    textWidth = tg.size.width
                                    containerWidth = avail
                                    restartScrollIfNeeded()
                                }
                                .onChange(of: text) { _, _ in
                                    textWidth = tg.size.width
                                    containerWidth = avail
                                    offset = 0
                                    restartScrollIfNeeded()
                                }
                        }
                    )

                if needsScroll {
                    HStack(spacing: gap) {
                        Text(text)
                            .font(font)
                            .foregroundColor(color)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Text(text)
                            .font(font)
                            .foregroundColor(color)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .offset(x: offset)
                } else {
                    Text(text)
                        .font(font)
                        .foregroundColor(color)
                        .lineLimit(1)
                        .frame(width: avail, alignment: .leading)
                }
            }
            .frame(width: avail, alignment: .leading)
            .clipped()
            .mask(
                Group {
                    if needsScroll {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .black, location: 0.06),
                                .init(color: .black, location: 0.92),
                                .init(color: .clear, location: 1)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    } else {
                        Color.black
                    }
                }
            )
            .onChange(of: geo.size.width) { _, newW in
                containerWidth = newW
                restartScrollIfNeeded()
            }
        }
        .frame(height: 16)
    }

    private func restartScrollIfNeeded() {
        let cycle = textWidth + gap
        guard textWidth > containerWidth + 2, cycle > 0 else {
            offset = 0
            return
        }
        offset = 0
        let duration = Double(cycle) / speed
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            withAnimation(.linear(duration: duration).repeatForever(autoreverses: false)) {
                offset = -cycle
            }
        }
    }
}

private struct IslandTactileButtonStyle: ButtonStyle {
    var hoverColor: Color = .white
    func makeBody(configuration: Configuration) -> some View {
        IslandTactileBody(configuration: configuration, hoverColor: hoverColor)
    }

    private struct IslandTactileBody: View {
        let configuration: Configuration
        let hoverColor: Color
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.91 : (isHovered ? 1.05 : 1.0))
                .brightness(isHovered ? 0.08 : 0)
                .shadow(color: isHovered ? hoverColor.opacity(0.42) : .clear, radius: isHovered ? 6 : 0)
                .animation(.spring(response: 0.24, dampingFraction: 0.68), value: isHovered)
                .animation(.spring(response: 0.18, dampingFraction: 0.62), value: configuration.isPressed)
                .onHover { isHovered = $0 }
        }
    }
}

private struct DynamicIslandRootView: View {
    @ObservedObject var manager: DynamicIslandManager
    @ObservedObject var battery: BatteryManager = .shared
    @ObservedObject var audio: AudioDeviceManager = .shared
    @State private var dragSeekProgress: Double? = nil
    @State private var newTodoText: String = ""
    @State private var isDropTargeted: Bool = false
    @State private var localPointerUnit: CGPoint = CGPoint(x: 0.28, y: 0.18)

    var body: some View {
        let radius: CGFloat = manager.isExpanded ? 26 : 19
        let theme = manager.visualTheme
        let targetW = manager.targetContentSize.width
        let targetH = manager.targetContentSize.height

        ZStack(alignment: .top) {
            // Invisible razor-thin notch hover sensor so hiding when idle can still wake smoothly on hover
            if manager.isHiddenIdle {
                Color.white.opacity(0.005)
                    .frame(width: max(180, manager.notchGapWidth + 40), height: 28)
                    .onHover { manager.setHovered($0) }
                    .onTapGesture { manager.toggleExpanded() }
            }

            // Main Morphing Liquid Glass & Neon Island
            ZStack {
                IslandAnimatedVisualShell(
                    theme: theme,
                    effect: manager.borderEffect,
                    radius: radius,
                    glassOpacity: manager.glassOpacity,
                    isPlaying: manager.nowPlaying.isPlaying || isDropTargeted,
                    isExpanded: manager.isExpanded,
                    isVisible: !manager.isHiddenIdle && !manager.isScreenLocked,
                    beatEnergy: isDropTargeted ? 0.95 : manager.beatEnergy,
                    pointerUnit: localPointerUnit
                )

                if manager.isExpanded {
                    expandedContent
                        .padding(.horizontal, 14)
                        .padding(.top, max(8, manager.notchTopClearance))
                        .padding(.bottom, 10)
                        .transition(
                            .asymmetric(
                                insertion: .opacity.combined(with: .scale(scale: 0.92, anchor: .top)).combined(with: .offset(y: -4)),
                                removal: .opacity.combined(with: .scale(scale: 0.95, anchor: .top))
                            )
                        )
                } else {
                    collapsedContent
                        .padding(.horizontal, 12)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                }
            }
            .frame(width: targetW, height: targetH)
            .shadow(
                color: (manager.nowPlaying.isPlaying ? theme.accentColor : Color.black).opacity(manager.isExpanded ? 0.48 : 0.30),
                radius: manager.isExpanded ? 16 : 8,
                y: manager.isExpanded ? 6 : 3
            )
            .scaleEffect(
                x: manager.isHiddenIdle ? 0.56 : (isDropTargeted ? 1.03 : 1.0),
                y: manager.isHiddenIdle ? 0.38 : (isDropTargeted ? 1.03 : 1.0),
                anchor: .top
            )
            .opacity(manager.isHiddenIdle ? 0.0 : 1.0)
            .blur(radius: manager.isHiddenIdle ? 4 : 0)
            .allowsHitTesting(!manager.isHiddenIdle)
            .onDrop(of: [UTType.fileURL, UTType.utf8PlainText, UTType.plainText, UTType.text], isTargeted: $isDropTargeted) { providers in
                let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
                if !fileProviders.isEmpty {
                    let group = DispatchGroup()
                    var collected: [URL] = []
                    let lock = NSLock()
                    for prov in fileProviders {
                        group.enter()
                        prov.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                            defer { group.leave() }
                            var url: URL?
                            if let data = item as? Data {
                                url = URL(dataRepresentation: data, relativeTo: nil)
                            } else if let u = item as? URL {
                                url = u
                            }
                            if let url {
                                lock.lock()
                                collected.append(url)
                                lock.unlock()
                            }
                        }
                    }
                    group.notify(queue: .main) {
                        Task { @MainActor in
                            manager.setDroppedFiles(collected)
                        }
                    }
                    return true
                }
                guard let provider = providers.first else { return false }
                _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.utf8PlainText.identifier) { data, _ in
                    guard let data, let text = String(data: data, encoding: .utf8), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    Task { @MainActor in
                        if let res = await QuickTranslateManager.shared.translate(text, preferredTarget: "vi") {
                            manager.showTranslationResult(res)
                        }
                    }
                }
                return true
            }
            .onHover { manager.setHovered($0) }
            .onContinuousHover { phase in
                switch phase {
                case .active(let loc):
                    let nx = max(0.0, min(1.0, loc.x / max(1, targetW)))
                    let ny = max(0.0, min(1.0, loc.y / max(1, targetH)))
                    if abs(nx - localPointerUnit.x) >= 0.018 || abs(ny - localPointerUnit.y) >= 0.018 {
                        localPointerUnit = CGPoint(x: nx, y: ny)
                    }
                case .ended:
                    break
                }
            }
            .onTapGesture { manager.toggleExpanded() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.42, dampingFraction: 0.72), value: manager.isExpanded)
        .animation(.spring(response: 0.38, dampingFraction: 0.78), value: manager.isHiddenIdle)
        .animation(.spring(response: 0.36, dampingFraction: 0.76), value: manager.shouldShowCompactMedia)
        .animation(.spring(response: 0.34, dampingFraction: 0.76), value: manager.targetContentSize)
        .animation(.spring(response: 0.30, dampingFraction: 0.74), value: isDropTargeted)
        .animation(.easeInOut(duration: 0.35), value: manager.visualTheme)
    }

    private var collapsedContent: some View {
        HStack(spacing: 0) {
            collapsedLeftWing
                .frame(maxWidth: .infinity, alignment: .leading)

            if manager.hasPhysicalNotch {
                Spacer()
                    .frame(width: manager.notchGapWidth)
            } else {
                Spacer(minLength: 10)
            }

            collapsedRightWing
                .frame(width: manager.hasPhysicalNotch ? CGFloat(58 * manager.collapsedWidthScale) : nil, alignment: .trailing)
        }
    }

    @ViewBuilder
    private var collapsedLeftWing: some View {
        let accent = manager.visualTheme.accentColor
        HStack(spacing: 5) {
            if let hudKind = manager.activeHudKind {
                let isVol = hudKind == "volume"
                Image(systemName: isVol ? (manager.activeHudMuted || manager.activeHudValue <= 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill") : "sun.max.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(isVol ? accent : .yellow)
                    .shadow(color: (isVol ? accent : Color.yellow).opacity(0.75), radius: 4)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.20)).frame(height: 5)
                        Capsule()
                            .fill(LinearGradient(colors: isVol ? [accent, manager.visualTheme.secondaryGlow] : [.yellow, .orange], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(4, g.size.width * (manager.activeHudMuted ? 0 : manager.activeHudValue)), height: 5)
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 12)
            } else if let banner = manager.activeBanner {
                Image(systemName: banner.icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(banner.tintColor)
                    .shadow(color: banner.tintColor.opacity(0.7), radius: 4)
                MarqueeText(
                    text: banner.title,
                    font: .system(size: 10.5, weight: .semibold),
                    color: .white
                )
            } else if manager.shouldShowCompactMedia {
                Button(action: { manager.openSkyAI(startVoice: false) }) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(LinearGradient(colors: [accent, manager.visualTheme.secondaryGlow], startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                .buttonStyle(.plain)
                .help(tr("Mở Trợ lý SkyAI (Giọng nói / Nhìn màn hình / Tóm tắt)", "Open SkyAI Assistant"))
                if let art = manager.albumArtImage {
                    Image(nsImage: art)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 17, height: 17)
                        .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .stroke(accent.opacity(0.65), lineWidth: 0.7)
                        )
                        .shadow(color: accent.opacity(manager.nowPlaying.isPlaying ? 0.55 : 0.15), radius: 4)
                        .scaleEffect(manager.nowPlaying.isPlaying ? (1.0 + manager.beatEnergy * 0.06) : 1.0)
                        .animation(.spring(response: 0.22, dampingFraction: 0.65), value: manager.beatEnergy)
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(accent)
                        .shadow(color: accent.opacity(0.7), radius: 4)
                }
                let compactText: String = {
                    if manager.showLyrics, manager.nowPlaying.isPlaying, let lyric = manager.currentLyricText, !lyric.isEmpty {
                        return "♪ \(lyric)"
                    }
                    return manager.nowPlaying.title
                }()
                MarqueeText(
                    text: compactText,
                    font: .system(size: 10.5, weight: .semibold),
                    color: (manager.showLyrics && manager.nowPlaying.isPlaying && manager.currentLyricText != nil) ? accent : .white
                )
            } else if let meeting = manager.upcomingMeeting {
                Image(systemName: "calendar")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.orange)
                MarqueeText(
                    text: "\(meeting.title) • \(meeting.countdownLabel())",
                    font: .system(size: 10, weight: .semibold),
                    color: .white
                )
            } else {
                HStack(spacing: 4) {
                    if manager.mascotKind != .off {
                        NotchMascotView(
                            kind: manager.mascotKind,
                            pointerUnit: localPointerUnit,
                            beatEnergy: manager.beatEnergy,
                            isPetted: false,
                            isPlaying: manager.nowPlaying.isPlaying,
                            scale: 0.72
                        )
                    }
                    Button(action: { manager.openSkyAI(startVoice: true) }) {
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(LinearGradient(colors: [accent, manager.visualTheme.secondaryGlow], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .shadow(color: accent.opacity(0.75), radius: 4)
                            Text("SkyAI")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white.opacity(0.94))
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                    .help(tr("Bấm để nói chuyện với SkyAI ngay trên Tai Thỏ", "Click to talk to SkyAI on the Notch"))
                }
            }
        }
    }

    @ViewBuilder
    private var collapsedRightWing: some View {
        let accent = manager.visualTheme.accentColor
        let secondary = manager.visualTheme.secondaryGlow
        if let hudKind = manager.activeHudKind {
            let pct = manager.activeHudMuted ? 0 : Int((manager.activeHudValue * 100).rounded())
            Text(hudKind == "volume" && manager.activeHudMuted ? "Mute" : "\(pct)%")
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundColor(hudKind == "volume" ? accent : .yellow)
                .lineLimit(1)
        } else if manager.timerRunning {
            Text(manager.timerLabel)
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundColor(manager.isPomodoroBreak ? .green : .orange)
                .shadow(color: (manager.isPomodoroBreak ? Color.green : Color.orange).opacity(0.6), radius: 4)
                .lineLimit(1)
        } else if manager.shouldShowCompactMedia && manager.nowPlaying.isPlaying {
            HStack(spacing: 2.2) {
                ForEach(0..<5, id: \.self) { idx in
                    let h = idx < manager.eqHeights.count ? manager.eqHeights[idx] : 0.4
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [accent, secondary],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 2.6, height: max(4, 16 * h))
                        .shadow(color: accent.opacity(0.65), radius: 3)
                }
            }
            .frame(height: 16)
            .animation(.spring(response: 0.18, dampingFraction: 0.65), value: manager.eqHeights)
        } else {
            HStack(spacing: 4) {
                if manager.showLunarOnCollapsed && !manager.hasPhysicalNotch {
                    let lunar = VietnameseLunarCalendar.fromDate(Date())
                    Text(lunar.shortLabel)
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundColor(.orange.opacity(0.92))
                        .lineLimit(1)
                }
                Text(manager.currentTimeLabel)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.90))
                    .lineLimit(1)
            }
        }
    }

    private static func formatTime(_ secs: Double) -> String {
        let total = max(0, Int(secs.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private var expandedContent: some View {
        let theme = manager.visualTheme
        return VStack(alignment: .leading, spacing: 7) {
            // Top bar: Brand + 1-Tap Theme & Border Effect Pills + Countdown Timer + Stats
            HStack(spacing: 5) {
                HStack(spacing: 4) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(LinearGradient(colors: [theme.accentColor, theme.secondaryGlow], startPoint: .top, endPoint: .bottom))
                    Button(action: { manager.cycleVisualTheme() }) {
                        HStack(spacing: 3) {
                            Circle()
                                .fill(LinearGradient(colors: [theme.accentColor, theme.secondaryGlow], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 6.5, height: 6.5)
                            Text(theme.displayName)
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(.white.opacity(0.94))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(theme.accentColor.opacity(0.22))
                                .overlay(Capsule().stroke(theme.accentColor.opacity(0.45), lineWidth: 0.6))
                        )
                    }
                    .buttonStyle(IslandTactileButtonStyle(hoverColor: theme.accentColor))
                    .help(tr("Đổi nhanh 12 chủ đề màu & Skin", "Cycle 12 Themes & Skins"))

                    Button(action: { manager.cycleBorderEffect() }) {
                        Image(systemName: manager.borderEffect.icon)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(theme.secondaryGlow)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(Color.white.opacity(0.11))
                                    .overlay(Capsule().stroke(theme.secondaryGlow.opacity(0.35), lineWidth: 0.6))
                            )
                    }
                    .buttonStyle(IslandTactileButtonStyle(hoverColor: theme.secondaryGlow))
                    .help(tr("Hiệu ứng viền: \(manager.borderEffect.displayName) (bấm để đổi)", "Border Effect: \(manager.borderEffect.displayName)"))
                }

                if manager.timerRunning {
                    Button(action: { manager.stopCountdown() }) {
                        Text("⏱ \(manager.timerLabel) ×")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundColor(.orange)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.orange.opacity(0.20)))
                    }
                    .buttonStyle(IslandTactileButtonStyle(hoverColor: .orange))
                } else {
                    HStack(spacing: 3) {
                        ForEach([5, 15, 25], id: \.self) { mins in
                            Button(action: { manager.startCountdown(minutes: mins) }) {
                                Text("\(mins)p")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.80))
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.white.opacity(0.11)))
                            }
                            .buttonStyle(IslandTactileButtonStyle(hoverColor: theme.accentColor))
                        }
                    }
                }
                Spacer(minLength: 2)
                Text("CPU \(manager.cpuUsagePercent)%")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundColor(.white.opacity(0.75))
                if battery.hasBattery {
                    Text("🔋\(battery.currentLevel)%")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundColor(.green)
                }
                Text(manager.currentTimeLabel)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.92))
            }

            // Now Playing Row with Ambient Color Bloom behind Album Art
            HStack(spacing: 11) {
                ZStack {
                    if manager.nowPlaying.isPlaying {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(LinearGradient(colors: [theme.accentColor, theme.secondaryGlow], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 46, height: 46)
                            .blur(radius: 9 + manager.beatEnergy * 5)
                            .opacity(0.55 + manager.beatEnergy * 0.30)
                    }
                    Group {
                        if let art = manager.albumArtImage {
                            Image(nsImage: art)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        } else {
                            ZStack {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(LinearGradient(colors: [theme.accentColor.opacity(0.28), theme.secondaryGlow.opacity(0.18)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                Image(systemName: "music.note.list")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundColor(theme.accentColor)
                            }
                        }
                    }
                    .frame(width: 46, height: 46)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(Color.white.opacity(0.28), lineWidth: 0.8)
                    )
                    .scaleEffect(manager.nowPlaying.isPlaying ? (1.0 + manager.beatEnergy * 0.035) : 0.96)
                    .animation(.spring(response: 0.25, dampingFraction: 0.65), value: manager.beatEnergy)
                }

                VStack(alignment: .leading, spacing: 2.5) {
                    MarqueeText(
                        text: manager.nowPlaying.hasSession ? manager.nowPlaying.title : tr("Chưa phát nhạc", "Nothing Playing"),
                        font: .system(size: 13, weight: .bold),
                        color: .white
                    )
                    MarqueeText(
                        text: manager.nowPlaying.hasSession
                             ? (manager.nowPlaying.artist.isEmpty ? manager.nowPlaying.appName : "\(manager.nowPlaying.artist) • \(manager.nowPlaying.appName)")
                             : tr("Mở Spotify / YouTube / Apple Music", "Open Spotify / YouTube / Apple Music"),
                        font: .system(size: 11),
                        color: .white.opacity(0.72)
                    )
                }

                Spacer(minLength: 4)

                HStack(spacing: 7) {
                    Button(action: { manager.previousTrack() }) {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.92))
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(IslandTactileButtonStyle(hoverColor: theme.accentColor))

                    Button(action: { manager.togglePlayPause() }) {
                        Image(systemName: manager.nowPlaying.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [.white, theme.accentColor.opacity(0.85)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .shadow(color: theme.accentColor.opacity(0.55), radius: 6)
                    }
                    .buttonStyle(IslandTactileButtonStyle(hoverColor: theme.accentColor))

                    Button(action: { manager.nextTrack() }) {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.92))
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(IslandTactileButtonStyle(hoverColor: theme.accentColor))
                }
            }

            // Interactive Neon Progress Bar (tap or drag to seek)
            if manager.nowPlaying.hasSession && manager.nowPlaying.durationSecs > 0 {
                let liveProgress = min(1.0, max(0.0, manager.livePlaybackSecs / manager.nowPlaying.durationSecs))
                let shownProgress = dragSeekProgress ?? liveProgress
                let shownSecs = shownProgress * manager.nowPlaying.durationSecs
                HStack(spacing: 6) {
                    Text(Self.formatTime(min(shownSecs, manager.nowPlaying.durationSecs)))
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundColor(dragSeekProgress != nil ? theme.accentColor : .white.opacity(0.65))
                    GeometryReader { g in
                        let w = max(1, g.size.width)
                        ZStack(alignment: .leading) {
                            Color.clear
                            Capsule()
                                .fill(Color.white.opacity(0.16))
                                .frame(height: dragSeekProgress != nil ? 5.5 : 3.8)
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [theme.accentColor, theme.secondaryGlow],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: max(4, w * shownProgress), height: dragSeekProgress != nil ? 5.5 : 3.8)
                                .shadow(color: theme.accentColor.opacity(0.7), radius: 4)
                            Circle()
                                .fill(Color.white)
                                .frame(width: dragSeekProgress != nil ? 11 : 7.5, height: dragSeekProgress != nil ? 11 : 7.5)
                                .shadow(color: theme.accentColor.opacity(0.9), radius: 4)
                                .offset(x: max(0, min(w - (dragSeekProgress != nil ? 11 : 7.5), w * shownProgress - (dragSeekProgress != nil ? 5.5 : 3.75))))
                        }
                        .frame(height: 14)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { val in
                                    let ratio = min(1.0, max(0.0, val.location.x / w))
                                    dragSeekProgress = ratio
                                }
                                .onEnded { val in
                                    let ratio = min(1.0, max(0.0, val.location.x / w))
                                    let target = ratio * manager.nowPlaying.durationSecs
                                    dragSeekProgress = nil
                                    manager.seek(to: target)
                                }
                        )
                    }
                    .frame(height: 14)
                    Text(Self.formatTime(manager.nowPlaying.durationSecs))
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundColor(.white.opacity(0.65))
                }
            }

            // Live Synced Karaoke Lyric Line with smooth vertical slide transition
            if manager.showLyrics, let lyric = manager.currentLyricText {
                HStack(spacing: 6) {
                    Text("♪ \(lyric)")
                        .id(lyric)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.white, theme.accentColor, theme.secondaryGlow],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .shadow(color: theme.accentColor.opacity(0.45), radius: 4)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.asymmetric(
                            insertion: .move(edge: .bottom).combined(with: .opacity),
                            removal: .move(edge: .top).combined(with: .opacity)
                        ))
                        .animation(.spring(response: 0.34, dampingFraction: 0.78), value: lyric)

                    HStack(spacing: 3) {
                        Button(action: { manager.nudgeLyricOffset(by: -0.5) }) {
                            Text("-0.5s")
                                .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                                .foregroundColor(.white.opacity(0.70))
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.white.opacity(0.11)))
                        }
                        .buttonStyle(IslandTactileButtonStyle(hoverColor: theme.accentColor))
                        if abs(manager.lyricOffsetSecs) >= 0.05 {
                            Text(String(format: "%+.1fs", manager.lyricOffsetSecs))
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .foregroundColor(theme.accentColor)
                        }
                        Button(action: { manager.nudgeLyricOffset(by: 0.5) }) {
                            Text("+0.5s")
                                .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                                .foregroundColor(.white.opacity(0.70))
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.white.opacity(0.11)))
                        }
                        .buttonStyle(IslandTactileButtonStyle(hoverColor: theme.accentColor))
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(theme.accentColor.opacity(0.12))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(theme.accentColor.opacity(0.28), lineWidth: 0.6))
                )
                .clipped()
            }

            // Drop-to-Translate / OCR+Translate Result Card (scrollable)
            if let trans = manager.activeTranslation {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(tr("Dịch nhanh (\(trans.detectedLang.uppercased()))", "Translated (\(trans.detectedLang.uppercased()))"))
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(theme.accentColor)
                        Spacer()
                        Button(tr("Chép", "Copy")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(trans.translatedText, forType: .string)
                        }
                        .buttonStyle(IslandTactileButtonStyle(hoverColor: theme.accentColor))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(.white.opacity(0.88))
                        Button("×") {
                            manager.dismissTranslation()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white.opacity(0.7))
                    }
                    ScrollView(.vertical, showsIndicators: true) {
                        Text(trans.translatedText)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(.white)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 82 * manager.islandScale)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(theme.accentColor.opacity(0.16))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(theme.accentColor.opacity(0.35), lineWidth: 0.7))
                )
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
            }

            // Live Activity Banner (AirPods / Charging / Hydration / Pomodoro)
            if let banner = manager.activeBanner {
                HStack(spacing: 7) {
                    Image(systemName: banner.icon)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(banner.tintColor)
                        .shadow(color: banner.tintColor.opacity(0.75), radius: 4)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(banner.title)
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(.white)
                        if let sub = banner.subtitle {
                            Text(sub)
                                .font(.system(size: 9.5))
                                .foregroundColor(.white.opacity(0.78))
                        }
                    }
                    Spacer()
                    Button("×") { manager.dismissBanner() }
                        .buttonStyle(.plain)
                        .foregroundColor(.white.opacity(0.7))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(banner.tintColor.opacity(0.22))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(banner.tintColor.opacity(0.45), lineWidth: 0.7))
                )
                .transition(.opacity.combined(with: .move(edge: .top)).combined(with: .scale(scale: 0.94, anchor: .top)))
            }

            // Upcoming Calendar Meeting Countdown
            if let meeting = manager.upcomingMeeting {
                HStack(spacing: 6) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 10))
                        .foregroundColor(.orange)
                    Text(meeting.title)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Spacer()
                    Text(meeting.countdownLabel())
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.orange)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.orange.opacity(0.15)))
            }

            // Dropped Files Quick Convert & Compress Bar (Images + Videos + ZIP)
            if !manager.droppedFiles.isEmpty {
                let hasImage = manager.droppedFiles.contains {
                    ["png", "jpg", "jpeg", "heic", "webp", "tiff", "bmp"].contains($0.pathExtension.lowercased())
                }
                let hasVideo = manager.droppedFiles.contains { MediaDropConverter.isVideoURL($0) }
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Image(systemName: hasVideo ? "film.stack" : "wand.and.stars")
                            .font(.system(size: 10))
                            .foregroundColor(theme.accentColor)
                        Text(tr("Đã thả \(manager.droppedFiles.count) tệp — chọn thao tác:", "Dropped \(manager.droppedFiles.count) file(s) — quick action:"))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                        Spacer()
                        Button("×") { manager.clearDroppedFiles() }
                            .buttonStyle(.plain)
                            .foregroundColor(.white.opacity(0.7))
                    }
                    HStack(spacing: 4) {
                        if hasVideo {
                            islandMiniAction(tr("🗜 Nén MP4", "Compress")) { manager.performDroppedFileAction("vid_compress") }
                            islandMiniAction(tr("🎞 Đổi GIF", "To GIF")) { manager.performDroppedFileAction("vid_gif") }
                            islandMiniAction(tr("🎵 Tách nhạc", "Audio")) { manager.performDroppedFileAction("vid_audio") }
                        }
                        if hasImage {
                            islandMiniAction("→ JPG") { manager.performDroppedFileAction("jpg") }
                            islandMiniAction("→ PNG") { manager.performDroppedFileAction("png") }
                            islandMiniAction("1920px") { manager.performDroppedFileAction("webp") }
                            islandMiniAction(tr("Nén ảnh", "Compress")) { manager.performDroppedFileAction("compress") }
                        }
                        islandMiniAction(tr("Nén .ZIP", "Zip")) { manager.performDroppedFileAction("zip") }
                        islandMiniAction(tr("Vào Khay", "Shelf")) { manager.performDroppedFileAction("shelf") }
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(theme.accentColor.opacity(0.18))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(theme.accentColor.opacity(0.42), lineWidth: 0.7))
                )
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
            }

            // Live Notch Mirror (Quick Webcam Preview)
            if manager.showMirror {
                VStack(spacing: 4) {
                    HStack {
                        Image(systemName: "person.crop.rectangle.fill")
                            .font(.system(size: 10))
                            .foregroundColor(theme.accentColor)
                        Text(tr("Gương soi Camera (Notch Mirror)", "Notch Mirror Camera"))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                        Spacer()
                        Button("×") { manager.showMirror = false }
                            .buttonStyle(.plain)
                            .foregroundColor(.white.opacity(0.78))
                    }
                    NotchMirrorCameraView()
                        .frame(height: 138)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.22), lineWidth: 0.8))
                }
                .padding(7)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.08)))
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
            }

            // SkyAI Hybrid Pro Assistant Section (Voice + Vision + Browser Summary + Writing Tools)
            if manager.showSkyAI {
                SkyAIIslandPanelView(theme: theme, onClose: { manager.showSkyAI = false })
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
            }

            // Quick Notes & To-Do Scratchpad inside Dynamic Island
            if manager.showQuickNotes {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Image(systemName: "note.text")
                            .font(.system(size: 10))
                            .foregroundColor(theme.accentColor)
                        Text(tr("Ghi chú nhanh & Việc cần làm", "Quick Notes & To-Do"))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                        Spacer()
                        Button("×") { manager.showQuickNotes = false }
                            .buttonStyle(.plain)
                            .foregroundColor(.white.opacity(0.75))
                    }
                    HStack(spacing: 4) {
                        TextField(tr("Thêm việc cần làm / ghi chú...", "Add task or quick note..."), text: $newTodoText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 10.5))
                            .foregroundColor(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.12)))
                            .onSubmit {
                                manager.addTodo(newTodoText)
                                newTodoText = ""
                            }
                        Button("+") {
                            manager.addTodo(newTodoText)
                            newTodoText = ""
                        }
                        .buttonStyle(IslandTactileButtonStyle(hoverColor: theme.accentColor))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(LinearGradient(colors: [theme.accentColor, theme.secondaryGlow], startPoint: .leading, endPoint: .trailing)))
                    }
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(manager.todos) { item in
                                HStack(spacing: 6) {
                                    Button(action: { manager.toggleTodo(item.id) }) {
                                        Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 11))
                                            .foregroundColor(item.isDone ? .green : .white.opacity(0.65))
                                    }
                                    .buttonStyle(.plain)
                                    Text(item.text)
                                        .font(.system(size: 10.5))
                                        .strikethrough(item.isDone)
                                        .foregroundColor(item.isDone ? .white.opacity(0.45) : .white)
                                        .lineLimit(2)
                                    Spacer()
                                    Button("×") { manager.removeTodo(item.id) }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 10))
                                        .foregroundColor(.white.opacity(0.5))
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 68)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white.opacity(0.09))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.white.opacity(0.16), lineWidth: 0.6))
                )
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
            }

            // NotchNeik 2-Column Dashboard (Weather, Vietnamese Lunar Calendar, Water Tracker, 5 Mascots)
            if manager.showDashboard {
                NotchDashboardPanelView(theme: theme, manager: manager, pointerUnit: localPointerUnit)
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
            }

            // SkyMyMac Tactile Quick Action Strip
            HStack(spacing: 3.5) {
                islandQuickBtn(icon: "square.grid.2x2.fill", title: tr("Tổng", "Dash"), tint: manager.showDashboard ? .cyan : theme.accentColor) {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.76)) {
                        manager.showDashboard.toggle()
                    }
                }
                islandQuickBtn(icon: "sparkles", title: "AI", tint: Color(red: 1.0, green: 0.35, blue: 0.85)) {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.76)) {
                        manager.showSkyAI.toggle()
                    }
                }
                islandQuickBtn(icon: "person.crop.rectangle", title: "Cam", tint: theme.accentColor) {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.76)) {
                        manager.showMirror.toggle()
                    }
                }
                islandQuickBtn(icon: "text.viewfinder", title: "OCR", tint: theme.accentColor) {
                    ScreenOCRManager.shared.captureInteractiveAndRecognize()
                }
                islandQuickBtn(icon: "character.bubble.fill", title: tr("Dịch", "Trans"), tint: theme.secondaryGlow) {
                    ScreenOCRManager.shared.captureInteractiveAndTranslate()
                }
                islandQuickBtn(icon: "note.text", title: "Note", tint: theme.accentColor) {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.76)) {
                        manager.showQuickNotes.toggle()
                    }
                }
                islandQuickBtn(icon: "eyedropper.halffull", title: "HEX", tint: theme.secondaryGlow) {
                    ColorPickerManager.shared.pickScreenColor()
                }
                islandQuickBtn(icon: audio.isMicMuted ? "mic.slash.fill" : "mic.fill", title: "Mic", tint: audio.isMicMuted ? .red : theme.secondaryGlow) {
                    audio.toggleMicMute()
                }
                islandQuickBtn(icon: "record.circle", title: "MP4", tint: .red) {
                    ScreenRecorderManager.shared.toggleRecordingShortcut()
                }
            }
        }
    }

    private func islandMiniAction(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.18))
                        .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.5))
                )
        }
        .buttonStyle(IslandTactileButtonStyle(hoverColor: manager.visualTheme.accentColor))
    }

    private func islandQuickBtn(icon: String, title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(tint.opacity(0.95))
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.white.opacity(0.94))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.white.opacity(0.10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(Color.white.opacity(0.14), lineWidth: 0.6)
                    )
            )
        }
        .buttonStyle(IslandTactileButtonStyle(hoverColor: tint))
    }
}

/// Borderless floating panel for SkyIsland that accepts keyboard focus & routes ⌘V / ⌘C / ⌘X / ⌘A / ⌘Z cleanly.
private final class SkyIslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown {
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags == .command, let chars = event.charactersIgnoringModifiers?.lowercased() {
                switch chars {
                case "v": if NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: self) { return true }
                case "c": if NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: self) { return true }
                case "x": if NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: self) { return true }
                case "a": if NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: self) { return true }
                case "z": if NSApp.sendAction(Selector(("undo:")), to: nil, from: self) { return true }
                default: break
                }
            } else if flags == [.command, .shift], event.charactersIgnoringModifiers?.lowercased() == "z" {
                if NSApp.sendAction(Selector(("redo:")), to: nil, from: self) { return true }
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}
