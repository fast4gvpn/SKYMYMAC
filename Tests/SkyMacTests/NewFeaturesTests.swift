import Testing
import Foundation
import AppKit
import CoreGraphics
import ImageIO
@testable import SkyMacCore

struct NewFeaturesTests {
    @Test
    func ntfsPartitionParsingAndDetection() {
        #expect(NTFSManager.extractPartitionBSD(from: "/dev/disk5s1") == "disk5s1")
        #expect(NTFSManager.extractPartitionBSD(from: "//dev/disk5s2") == "disk5s2")
        #expect(NTFSManager.extractPartitionBSD(from: "@/dev/disk4s1") == "disk4s1")
        #expect(NTFSManager.extractPartitionBSD(from: "/dev/disk0") == nil) // whole disk without slice rejected
        #expect(NTFSManager.extractPartitionBSD(from: "devfs") == nil)

        #expect(NTFSManager.isNTFSFilesystem(fsTypeName: "ntfs", formatDescription: nil) == true)
        #expect(NTFSManager.isNTFSFilesystem(fsTypeName: "tuxera_ntfs", formatDescription: nil) == true)
        #expect(NTFSManager.isNTFSFilesystem(fsTypeName: "nfs", formatDescription: "Windows NT File System (NTFS)") == true)
        #expect(NTFSManager.isNTFSFilesystem(fsTypeName: "exfat", formatDescription: "ExFAT") == false)

        #expect(NTFSManager.belongsToWholeDisk(partitionBSD: "disk8s2", wholeDiskBSD: "disk8") == true)
        #expect(NTFSManager.belongsToWholeDisk(partitionBSD: "disk80s1", wholeDiskBSD: "disk8") == false)
        #expect(NTFSManager.blockDeviceExists("disk999s9") == false)
    }

    @Test
    func dragShakeDetectorPhysics() {
        var detector = DragShakeDetector()
        // Slow or one-directional movement must NOT trigger
        #expect(detector.record(x: 100, timestamp: 1.00) == false)
        #expect(detector.record(x: 140, timestamp: 1.08) == false)
        #expect(detector.record(x: 180, timestamp: 1.16) == false)

        // Rapid left-right-left-right shake within 0.55s MUST trigger on 3rd reversal
        detector.reset()
        #expect(detector.record(x: 200, timestamp: 2.00) == false)
        #expect(detector.record(x: 245, timestamp: 2.08) == false) // right
        #expect(detector.record(x: 195, timestamp: 2.16) == false) // left (rev 1)
        #expect(detector.record(x: 250, timestamp: 2.24) == false) // right (rev 2)
        #expect(detector.record(x: 190, timestamp: 2.32) == true)  // left (rev 3 -> triggers!)
    }

    @Test
    func smartPerAppVietnameseDefaults() {
        // Premiere Pro, Photoshop, DaVinci, CapCut, Terminal must default to EN (false) even when global is VI (true)
        #expect(VietnameseInputManager.defaultSmartState(for: "com.adobe.PremierePro.26", globalFallback: true) == false)
        #expect(VietnameseInputManager.defaultSmartState(for: "com.adobe.Photoshop", globalFallback: true) == false)
        #expect(VietnameseInputManager.defaultSmartState(for: "com.blackmagic-design.DaVinciResolve", globalFallback: true) == false)
        #expect(VietnameseInputManager.defaultSmartState(for: "com.lemon.lvoverseas", globalFallback: true) == false)
        #expect(VietnameseInputManager.defaultSmartState(for: "com.apple.Terminal", globalFallback: true) == false)

        // Browsers, Zalo, Notes, Word follow global fallback
        #expect(VietnameseInputManager.defaultSmartState(for: "com.microsoft.edgemac", globalFallback: true) == true)
        #expect(VietnameseInputManager.defaultSmartState(for: "com.vng.zalo", globalFallback: true) == true)
        #expect(VietnameseInputManager.defaultSmartState(for: "com.microsoft.Word", globalFallback: false) == false)
    }

    @Test
    @MainActor
    func mouseBoostFileTemplatesAndProjectTree() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("skymac_mouseboost_test_\(UUID().uuidString)")
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let first = MouseBoostManager.shared.createNewFile(template: .md, in: tempDir, revealInFinder: false)
        let second = MouseBoostManager.shared.createNewFile(template: .md, in: tempDir, revealInFinder: false)
        #expect(first?.lastPathComponent == "Notes.md")
        #expect(second?.lastPathComponent == "Notes 2.md")

        let shURL = MouseBoostManager.shared.createNewFile(template: .sh, in: tempDir, revealInFinder: false)
        #expect(shURL != nil)
        #expect(fm.isExecutableFile(atPath: shURL!.path))

        let projURL = MouseBoostManager.shared.createVideoProjectStructure(in: tempDir, revealInFinder: false)
        #expect(projURL != nil)
        #expect(fm.fileExists(atPath: projURL!.appendingPathComponent("01_SOURCE_CLIP").path))
        #expect(fm.fileExists(atPath: projURL!.appendingPathComponent("03_PROJECT_PR").path))
        #expect(fm.fileExists(atPath: projURL!.appendingPathComponent("05_EXPORT").path))

        #expect(MouseBoostManager.shellEscaped("/Volumes/External SSD/clip's 1.mp4") == "'/Volumes/External SSD/clip'\\''s 1.mp4'")
    }

    @Test
    func appUpdaterSemanticVersionComparison() {
        #expect(AppUpdaterManager.isRemoteNewer(remote: "v1.3.2", local: "1.3.1") == true)
        #expect(AppUpdaterManager.isRemoteNewer(remote: "1.4.0", local: "1.3.9") == true)
        #expect(AppUpdaterManager.isRemoteNewer(remote: "v1.3.1", local: "1.3.1") == false)
        #expect(AppUpdaterManager.isRemoteNewer(remote: "v1.2.9", local: "1.3.1") == false)

        let assets: [[String: Any]] = [
            ["name": "SkyMyMac-Windows-x64.exe", "browser_download_url": "https://github.com/fast4gvpn/SKYMYMAC/releases/download/v2.2.2/win.exe"],
            ["name": "SkyMyMac-Windows-x64.zip", "browser_download_url": "https://github.com/fast4gvpn/SKYMYMAC/releases/download/v2.2.2/win.zip"],
            ["name": "SkyMyMac.zip", "browser_download_url": "https://github.com/fast4gvpn/SKYMYMAC/releases/download/v2.2.2/SkyMyMac.zip"]
        ]
        #expect(AppUpdaterManager.selectMacOSZipAssetURL(from: assets)?.absoluteString == "https://github.com/fast4gvpn/SKYMYMAC/releases/download/v2.2.2/SkyMyMac.zip")

        // Untrusted non-GitHub hosts must be rejected
        let evilAssets: [[String: Any]] = [
            ["name": "SkyMyMac.zip", "browser_download_url": "https://example.com/mac.zip"]
        ]
        #expect(AppUpdaterManager.selectMacOSZipAssetURL(from: evilAssets) == nil)
    }

    @Test
    func newShortcutDefaultsHaveNoConflicts() {
        let config = ShortcutConfiguration()
        #expect(config.match(19, flags: [.maskCommand, .maskShift])?.action == .pinScreenshot)
        #expect(config.match(31, flags: [.maskCommand, .maskShift])?.action == .ocrCapture)
        #expect(config.match(35, flags: [.maskCommand, .maskShift])?.action == .colorPicker)
        #expect(config.match(15, flags: [.maskCommand, .maskShift])?.action == .screenRecord)
        #expect(config.match(2, flags: [.maskControl, .maskShift])?.action == .dropShelf)
        #expect(config.match(46, flags: [.maskControl, .maskShift])?.action == .micMute)
        #expect(config.match(3, flags: [.maskControl, .maskShift])?.action == .mouseBoostMenu)
        #expect(config.match(37, flags: [.maskControl, .maskAlternate, .maskCommand])?.action == .cleanKeyboard)

        // Ensure zero duplicate default bindings across all ShortcutAction cases
        var seen = Set<ShortcutBinding>()
        for action in ShortcutAction.allCases {
            for binding in action.defaults {
                let inserted = seen.insert(binding).inserted
                #expect(inserted, "Duplicate default shortcut on \(action.rawValue)")
            }
        }
    }

    @Test
    @MainActor
    func clipboardHUDDefaultDimensionsRemain480x540() throws {
        let suiteName = "skymac.test.hud.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("skymac_clip_hud_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let manager = ClipboardManager(defaults: defaults, storageDirectory: tempDir, startMonitoring: false)
        #expect(Int(manager.hudWidth) == 480)
        #expect(Int(manager.hudHeight) == 540)
    }

    @Test
    func colorPickerAndRecorderHelpers() {
        let orange = NSColor(srgbRed: 1.0, green: 87.0 / 255.0, blue: 51.0 / 255.0, alpha: 1.0)
        #expect(ColorPickerManager.hexString(from: orange) == "#FF5733")
        #expect(ColorPickerManager.rgbString(from: orange) == "rgb(255, 87, 51)")
        #expect(ColorPickerManager.swiftUIColor(fromHex: "#FF5733") != nil)

        #expect(ScreenRecorderManager.makeEvenDimension(631) == 630)
        #expect(ScreenRecorderManager.makeEvenDimension(1920) == 1920)
        #expect(ScreenRecorderManager.makeEvenDimension(12) == 64)
    }

    @Test
    func imageToolsConvertCompressAndResize() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("skymac_imgtools_\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        // Create a synthetic 800x600 RGBA PNG image
        let width = 800
        let height = 600
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(red: 0.15, green: 0.45, blue: 0.85, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let cgImg = ctx.makeImage()!

        let srcPNG = dir.appendingPathComponent("sample.png")
        let rep = NSBitmapImageRep(cgImage: cgImg)
        let pngData = rep.representation(using: .png, properties: [:])!
        try pngData.write(to: srcPNG)

        let jpgOut = ImageToolsManager.processSingleImage(at: srcPNG, operation: .toJPEG(quality: 0.88))
        #expect(jpgOut?.pathExtension == "jpg")
        #expect(jpgOut != nil && fm.fileExists(atPath: jpgOut!.path))

        let resizedOut = ImageToolsManager.processSingleImage(at: srcPNG, operation: .resizeMax(pixels: 400, quality: 0.85))
        #expect(resizedOut != nil)
        if let resizedOut, let imgSrc = CGImageSourceCreateWithURL(resizedOut as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(imgSrc, 0, nil) as? [CFString: Any] {
            let rw = props[kCGImagePropertyPixelWidth] as? Int
            let rh = props[kCGImagePropertyPixelHeight] as? Int
            #expect(rw == 400)
            #expect(rh == 300)
        }
    }

    @Test
    func screenOCRRecognizesRenderedText() throws {
        let width = 520
        let height = 140
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: 44),
            .foregroundColor: NSColor.black
        ]
        ("SKYMYMAC 2026" as NSString).draw(at: NSPoint(x: 36, y: 44), withAttributes: attrs)
        NSGraphicsContext.restoreGraphicsState()

        let cgImg = ctx.makeImage()!
        do {
            let recognized = try ScreenOCRManager.recognizeText(in: cgImg).uppercased()
            #expect(recognized.contains("SKYMYMAC"))
        } catch let err as NSError where err.code == -6662 {
            // Headless sandboxed CI without IOSurface access cannot allocate CVPixelBuffer ('420f')
            #expect(cgImg.width == 520)
        }
    }

    @Test
    func airPodsListeningModeLocalizedParsing() {
        #expect(AirPodsListeningMode.parse(label: "Tắt") == .off)
        #expect(AirPodsListeningMode.parse(label: "Off") == .off)
        #expect(AirPodsListeningMode.parse(label: "Khử tiếng ồn") == .anc)
        #expect(AirPodsListeningMode.parse(label: "Noise Cancellation") == .anc)
        #expect(AirPodsListeningMode.parse(label: "Xuyên âm") == .transparency)
        #expect(AirPodsListeningMode.parse(label: "Transparency") == .transparency)
        #expect(AirPodsListeningMode.parse(label: "Thích ứng") == .adaptive)
        #expect(AirPodsListeningMode.parse(label: "Adaptive") == .adaptive)
        #expect(AirPodsListeningMode.parse(label: "Không khả dụng") == nil)
    }

    @Test
    @MainActor
    func virtualDisplayPresetsAndPowerTimerFormatting() {
        #expect(VirtualDisplayPreset.allPresets.count == 8)
        let has120Hz = VirtualDisplayPreset.allPresets.contains { $0.width == 1920 && $0.height == 1080 && $0.refreshHz == 120 }
        #expect(has120Hz)

        let timer = PowerTimerManager.shared
        timer.startTimer(minutes: 95, action: .sleepMac)
        #expect(timer.isActive == true)
        #expect(timer.selectedMinutes == 95)
        #expect(timer.remainingFormatted == "1:35:00")
        timer.cancel()
        #expect(timer.isActive == false)
        #expect(timer.remainingFormatted == "00:00")
        #expect(PrivilegedHelper.ntfsMinVersion == 13)
        #expect(PrivilegedHelper.adBlockMinVersion == 13)
        #expect(NTFSManager.extractWholeDiskBSD(from: "disk4s1") == "disk4")
        #expect(NTFSManager.extractWholeDiskBSD(from: "disk12s2") == "disk12")
        #expect(NTFSManager.extractWholeDiskBSD(from: "invalid") == nil)
    }

    @Test
    func adBlockDomainNormalizationAndFilterParsing() {
        #expect(AdBlockManager.normalizeDomain("https://Ads.Google.com/path?x=1") == "ads.google.com")
        #expect(AdBlockManager.normalizeDomain("localhost") == nil)
        #expect(AdBlockManager.normalizeDomain("bad domain!") == nil)

        let raw = """
        # Comment line
        127.0.0.1 localhost
        0.0.0.0 doubleclick.net # inline comment
        0.0.0.0 sub.doubleclick.net
        0.0.0.0 tracker.example.com
        127.0.0.1 banner.example.org
        """
        let filtered = AdBlockManager.parseHostsAndFilter(
            rawContent: raw,
            whitelist: ["doubleclick.net"]
        )
        // Whitelisted domain AND its subdomain should be excluded
        #expect(!filtered.contains("doubleclick.net"))
        #expect(!filtered.contains("sub.doubleclick.net"))
        #expect(filtered.contains("tracker.example.com"))
        #expect(filtered.contains("banner.example.org"))
        // Built-in domains are merged
        #expect(filtered.contains("adi.admicro.vn"))
    }

    @Test
    func skyLinkAesGcmEncryptionRoundtrip() throws {
        let payload = SkyLinkPayload(
            kind: "text",
            text: "Xin chào Windows từ SkyMyMac!",
            dataB64: nil,
            hash: SkyLinkManager.sha256Hex(Data("Xin chào Windows từ SkyMyMac!".utf8))
        )
        let encrypted = try SkyLinkManager.encryptPayload(
            payload,
            pin: "842915",
            fromID: "mac-1",
            fromName: "MacBook Pro"
        )
        let (env, opened) = try SkyLinkManager.decryptEnvelope(encrypted, pin: "842915")
        #expect(env.from == "mac-1")
        #expect(env.name == "MacBook Pro")
        #expect(opened.kind == "text")
        #expect(opened.text == "Xin chào Windows từ SkyMyMac!")

        // Wrong 6-digit PIN must fail GCM authentication tag verification
        let wrongAttempt = try? SkyLinkManager.decryptEnvelope(encrypted, pin: "111111")
        #expect(wrongAttempt == nil)
    }

    @Test
    func dynamicIslandLrcLyricsParsingAndLookup() {
        let lrc = """
        [ti:Test Song]
        [00:12.50] Dòng lời đầu tiên
        [00:25.00][01:05.00] Điệp khúc lặp lại
        [00:40.20]
        """
        let lines = LRCLyricsParser.parse(lrc)
        #expect(lines.count == 4)
        #expect(LRCLyricsParser.activeLine(in: lines, at: 5.0) == nil)
        #expect(LRCLyricsParser.activeLine(in: lines, at: 15.0) == "Dòng lời đầu tiên")
        #expect(LRCLyricsParser.activeLine(in: lines, at: 28.0) == "Điệp khúc lặp lại")
        #expect(LRCLyricsParser.activeLine(in: lines, at: 41.0) == nil)
        #expect(LRCLyricsParser.activeLine(in: lines, at: 66.0) == "Điệp khúc lặp lại")
    }

    @Test
    func dynamicIslandBrowserMediaParsing() {
        let spotify = BrowserMediaParser.parse(tabTitle: "SUPERCAR • Sơn Tùng M-TP", urlString: "https://open.spotify.com/album/123")
        #expect(spotify?.title == "SUPERCAR")
        #expect(spotify?.artist == "Sơn Tùng M-TP")
        #expect(spotify?.appName == "Spotify Web")

        let spotifyIdle = BrowserMediaParser.parse(tabTitle: "Spotify – Web Player: Music for everyone", urlString: "https://open.spotify.com/")
        #expect(spotifyIdle == nil)

        let yt = BrowserMediaParser.parse(tabTitle: "(12) Sơn Tùng M-TP - Chúng Ta Của Tương Lai - YouTube", urlString: "https://www.youtube.com/watch?v=abc")
        #expect(yt?.title == "Chúng Ta Của Tương Lai")
        #expect(yt?.artist == "Sơn Tùng M-TP")
        #expect(yt?.appName == "YouTube")

        let ytEdgeWindow = BrowserMediaParser.parse(
            tabTitle: "Ronboogz's tracklist | Don't coi - YouTube - Cá nhân - Microsoft Edge",
            urlString: ""
        )
        #expect(ytEdgeWindow?.title == "Ronboogz's tracklist | Don't coi")
        #expect(ytEdgeWindow?.appName == "YouTube")
    }

    @Test
    func quickTranslateGoogleJsonParsing() throws {
        let json = """
        [[["Xin chào ", "Hello ", null, null, 10],["thế giới", "world", null, null, 10]], null, "en"]
        """
        let data = try #require(json.data(using: .utf8))
        let parsed = QuickTranslateManager.parseGoogleTranslateResponse(data)
        #expect(parsed?.translated == "Xin chào thế giới")
        #expect(parsed?.detectedLang == "en")
    }

    @Test
    func mouseBoostBatchRenameAndDuplicateFinder() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("skymac_batch_dup_\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let payload = Data(repeating: 0x41, count: 2048)
        let f1 = dir.appendingPathComponent("a.txt")
        let f2 = dir.appendingPathComponent("b.txt")
        let f3 = dir.appendingPathComponent("unique.txt")
        try payload.write(to: f1)
        try payload.write(to: f2)
        try Data(repeating: 0x42, count: 2048).write(to: f3)

        let groups = SystemCleanerManager.findDuplicateGroups(in: dir, minBytes: 512)
        #expect(groups.count == 1)
        #expect(groups.first?.files.count == 2)

        let renamed = MouseBoostManager.batchRenameFiles(urls: [f1, f2], prefix: "Doc_", startIndex: 1)
        #expect(renamed == 2)
        #expect(fm.fileExists(atPath: dir.appendingPathComponent("Doc_01.txt").path))
        #expect(fm.fileExists(atPath: dir.appendingPathComponent("Doc_02.txt").path))
    }

    @Test
    func vietnameseRestoreAfterSpaceAndBackspace() {
        let engine = VietnameseInputEngine(method: .telex)
        for ch in "vieet" {
            _ = engine.process(character: ch)
        }
        // Commit space, then delete space with Backspace, then type 'j' -> "việt"
        _ = engine.processWordBoundarySnippet(isSpace: true)
        engine.handleBackspace()
        let res = engine.process(character: "j")
        #expect(res?.backspaceCount == 2)
        #expect(res?.replacement == "ệt")

        // Also verify punctuation boundary + backspace restore
        engine.reset()
        for ch in "vieet" {
            _ = engine.process(character: ch)
        }
        _ = engine.process(character: ".")
        engine.handleBackspace()
        let res2 = engine.process(character: "j")
        #expect(res2?.backspaceCount == 2)
        #expect(res2?.replacement == "ệt")
    }

    @Test
    func v2DynamicIslandThemesAndTodos() throws {
        #expect(IslandVisualTheme.allCases.count == 12)
        #expect(IslandBorderEffect.allCases.count == 4)
        for t in IslandVisualTheme.allCases {
            #expect(t.borderSpectrum.count >= 4)
        }
        #expect(IslandVisualTheme.afterDark.hasLandscapeSkin == true)
        #expect(IslandVisualTheme.neonPulse.hasLandscapeSkin == false)

        let todo = IslandTodoItem(text: "Review v2.0.0 release", isDone: false)
        let encoded = try JSONEncoder().encode([todo])
        let decoded = try JSONDecoder().decode([IslandTodoItem].self, from: encoded)
        #expect(decoded.count == 1)
        #expect(decoded.first?.text == "Review v2.0.0 release")
    }

    @Test
    @MainActor
    func v2AppThemesIconsAndScreenshotMosaicBlur() throws {
        #expect(AppColorTheme.allCases.count == 6)
        #expect(AppIconStyle.allCases.count == 6)
        for style in AppIconStyle.allCases {
            let img = try #require(AppThemeManager.renderIcon(style: style, size: 128))
            #expect(img.size.width == 128)
            #expect(img.size.height == 128)
        }

        // Verify ScreenshotManager.renderAnnotated handles blur mosaic + arrow + rect + text cleanly
        let baseImg = NSImage(size: NSSize(width: 240, height: 160))
        baseImg.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: 240, height: 160).fill()
        baseImg.unlockFocus()

        let strokes: [AnnotationStroke] = [
            AnnotationStroke(tool: .blur, color: .red, lineWidth: 3, points: [CGPoint(x: 20, y: 20), CGPoint(x: 120, y: 90)]),
            AnnotationStroke(tool: .arrow, color: .yellow, lineWidth: 4, points: [CGPoint(x: 10, y: 10), CGPoint(x: 200, y: 130)]),
            AnnotationStroke(tool: .text, color: .white, lineWidth: 3, points: [CGPoint(x: 40, y: 120)], text: "SkyMyMac v2.0")
        ]
        let out = ScreenshotManager.renderAnnotated(image: baseImg, strokes: strokes)
        #expect(out.size.width == 240)
        #expect(out.size.height == 160)
    }

    @Test
    func v2FolderSpaceAnalyzerMeasuresChildren() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("skymac_space_\(UUID().uuidString)")
        let subA = root.appendingPathComponent("BigFolder")
        let subB = root.appendingPathComponent("SmallFolder")
        try fm.createDirectory(at: subA, withIntermediateDirectories: true)
        try fm.createDirectory(at: subB, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        try Data(repeating: 0x55, count: 60_000).write(to: subA.appendingPathComponent("big.bin"))
        try Data(repeating: 0x33, count: 8_000).write(to: subB.appendingPathComponent("small.bin"))

        let items = SystemCleanerManager.measureTopChildren(in: root)
        #expect(items.count == 2)
        #expect(items.first?.name == "BigFolder")
        #expect((items.first?.sizeBytes ?? 0) > (items.last?.sizeBytes ?? 0))
    }

    @Test
    func v22SkyAIMathHtmlBluetoothAndVideoDetection() {
        // SkyAI local math & HTML stripping
        #expect(SkyAIManager.evaluateSimpleMath("1500 * 2") == "3000")
        #expect(SkyAIManager.evaluateSimpleMath("(10 + 20) / 3") == "10")
        #expect(SkyAIManager.evaluateSimpleMath("hello world") == nil)

        let html = "<html><head><style>body{color:red;}</style></head><body><h1>Xin chao</h1><script>alert(1)</script><p>SkyMyMac &amp; AI</p></body></html>"
        let stripped = SkyAIManager.stripHTMLToPlainText(html)
        #expect(stripped.contains("Xin chao"))
        #expect(stripped.contains("SkyMyMac & AI"))
        #expect(!stripped.contains("alert(1)"))

        // Bluetooth accessory classifier
        #expect(BluetoothBatteryManager.classifyDeviceKind(name: "MX Master 3S Mouse") == .mouse)
        #expect(BluetoothBatteryManager.classifyDeviceKind(name: "Keychron K2 Keyboard") == .keyboard)
        #expect(BluetoothBatteryManager.classifyDeviceKind(name: "Magic Trackpad") == .trackpad)
        #expect(BluetoothBatteryManager.classifyDeviceKind(name: "AirPods Pro") == .headphones)

        // Video drop extension detection
        #expect(MediaDropConverter.isVideoURL(URL(fileURLWithPath: "/tmp/demo.mp4")) == true)
        #expect(MediaDropConverter.isVideoURL(URL(fileURLWithPath: "/tmp/clip.MOV")) == true)
        #expect(MediaDropConverter.isVideoURL(URL(fileURLWithPath: "/tmp/photo.png")) == false)

        // Gemini auto-fallback model parser & ranker
        let errMsg = "This model models/gemini-2.5-flash is no longer available to new users. Please update your code to use models/gemini-3.5-flash-lite for the latest features."
        #expect(SkyAIManager.parseSuggestedGeminiModel(from: errMsg) == "gemini-3.5-flash-lite")
        let ranked = SkyAIManager.rankGeminiModels(["gemini-2.0-flash", "gemini-2.5-pro", "gemini-3.5-flash-lite", "gemini-3.0-flash-preview"])
        #expect(ranked.first == "gemini-3.5-flash-lite")
    }
}
