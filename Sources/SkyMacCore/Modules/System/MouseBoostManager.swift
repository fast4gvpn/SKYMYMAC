import Foundation
import AppKit
import CoreGraphics
import Combine

public enum MouseBoostTrigger: String, CaseIterable, Identifiable, Sendable {
    case optionRightClick = "opt_right"
    case controlRightClick = "ctrl_right"
    case middleClick = "middle"

    public var id: String { rawValue }

    @MainActor
    public var title: String {
        switch self {
        case .optionRightClick: return tr("⌥ + Chuột phải", "⌥ + Right Click")
        case .controlRightClick: return tr("⌃ + Chuột phải", "⌃ + Right Click")
        case .middleClick: return tr("Chuột giữa", "Middle Click")
        }
    }
}

public enum NewFileTemplate: String, CaseIterable, Identifiable, Sendable {
    case txt, md, docx, csv, sh, py, json, html

    public var id: String { rawValue }

    @MainActor
    public var title: String {
        switch self {
        case .txt: return tr("Tệp văn bản (.txt)", "Plain Text (.txt)")
        case .md: return "Markdown (.md)"
        case .docx: return "Microsoft Word (.docx)"
        case .csv: return tr("Bảng tính Excel (.csv)", "Excel CSV (.csv)")
        case .sh: return "Shell Script (.sh)"
        case .py: return "Python Script (.py)"
        case .json: return "JSON (.json)"
        case .html: return "HTML5 (.html)"
        }
    }

    public var baseFilename: String {
        switch self {
        case .txt: return "Untitled.txt"
        case .md: return "Notes.md"
        case .docx: return "Document.docx"
        case .csv: return "Spreadsheet.csv"
        case .sh: return "script.sh"
        case .py: return "main.py"
        case .json: return "config.json"
        case .html: return "index.html"
        }
    }
}

/// MouseBoost Pro-style Finder Right-Click & Services Enhancer.
@MainActor
public final class MouseBoostManager: NSObject, ObservableObject, SkyModule {
    public static let shared = MouseBoostManager()
    public let moduleID = "mouse_boost"

    @Published public var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "skymymac_mouseboost_enabled")
            KeyInterceptor.shared.isMouseBoostRightClickEnabled = isEnabled
        }
    }

    @Published public var trigger: MouseBoostTrigger {
        didSet {
            UserDefaults.standard.set(trigger.rawValue, forKey: "skymymac_mouseboost_trigger")
        }
    }

    @Published public private(set) var cutFileURLs: [URL] = []
    @Published public private(set) var lastActionStatus: String?

    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "webp", "heic", "tif", "tiff", "bmp", "gif"]

    private override init() {
        if UserDefaults.standard.object(forKey: "skymymac_mouseboost_enabled") != nil {
            self.isEnabled = UserDefaults.standard.bool(forKey: "skymymac_mouseboost_enabled")
        } else {
            self.isEnabled = true
        }
        if let raw = UserDefaults.standard.string(forKey: "skymymac_mouseboost_trigger"),
           let saved = MouseBoostTrigger(rawValue: raw) {
            self.trigger = saved
        } else {
            self.trigger = .optionRightClick
        }
        super.init()
    }

    public func start() {
        KeyInterceptor.shared.isMouseBoostRightClickEnabled = isEnabled
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
    }

    public func stop() {
        KeyInterceptor.shared.isMouseBoostRightClickEnabled = false
    }

    // MARK: - Event Interception in Finder

    public func handleRightMouseDown(_ event: CGEvent) -> Bool {
        guard isEnabled, isFinderFrontmost() else { return false }
        let mods = event.flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift])
        switch trigger {
        case .optionRightClick:
            guard mods == .maskAlternate else { return false }
        case .controlRightClick:
            guard mods == .maskControl else { return false }
        case .middleClick:
            return false
        }
        DispatchQueue.main.async { [weak self] in
            self?.presentContextMenuAtCursor()
        }
        return true
    }

    public func handleMiddleMouseDown(_ event: CGEvent) -> Bool {
        guard isEnabled, trigger == .middleClick, isFinderFrontmost() else { return false }
        let btn = event.getIntegerValueField(.mouseEventButtonNumber)
        guard btn == 2 else { return false }
        DispatchQueue.main.async { [weak self] in
            self?.presentContextMenuAtCursor()
        }
        return true
    }

    private func isFinderFrontmost() -> Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"
    }

    // MARK: - macOS NSServices Entrypoints (Finder Native Right-Click -> Services / Quick Actions)

    @objc public func openMouseBoostMenuService(
        _ pboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        let urls = Self.extractFileURLs(from: pboard)
        let dir = Self.resolveTargetDirectory(selectedURLs: urls)
        presentMenu(directory: dir, selectedURLs: urls)
    }

    @objc public func sendToDropShelfService(
        _ pboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        let urls = Self.extractFileURLs(from: pboard)
        guard !urls.isEmpty else { return }
        DropShelfManager.shared.addFiles(urls, showPanel: true)
    }

    @objc public func openTerminalHereService(
        _ pboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        let urls = Self.extractFileURLs(from: pboard)
        let dir = Self.resolveTargetDirectory(selectedURLs: urls)
        openInTerminal(directory: dir)
    }

    private static func extractFileURLs(from pboard: NSPasteboard) -> [URL] {
        (pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    private static func resolveTargetDirectory(selectedURLs: [URL]) -> URL {
        if let first = selectedURLs.first {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: first.path, isDirectory: &isDir), isDir.boolValue {
                return first
            }
            return first.deletingLastPathComponent()
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
    }

    // MARK: - Context Query & Popup NSMenu

    public func presentContextMenuAtCursor() {
        guard let ctx = queryFinderContext() else {
            HUDToastManager.shared.show(
                icon: "exclamationmark.triangle.fill",
                title: tr("Chưa đọc được thư mục Finder", "Could not query Finder window"),
                subtitle: tr("Hãy cấp quyền Automation cho Finder trong Cài đặt Hệ thống.", "Grant Finder Automation permission in System Settings."),
                tint: Tone.warn
            )
            return
        }
        presentMenu(directory: ctx.directory, selectedURLs: ctx.selected)
    }

    private func queryFinderContext() -> (directory: URL, selected: [URL])? {
        let scriptSrc = """
        tell application "Finder"
            set targetDir to ""
            try
                set targetDir to POSIX path of (target of front Finder window as alias)
            on error
                set targetDir to POSIX path of (path to desktop folder)
            end try
            set selPaths to {}
            try
                set selList to selection as alias list
                repeat with anItem in selList
                    set end of selPaths to POSIX path of anItem
                end repeat
            end try
            set AppleScript's text item delimiters to linefeed
            return targetDir & linefeed & (selPaths as text)
        end tell
        """
        var errorDict: NSDictionary?
        if let script = NSAppleScript(source: scriptSrc),
           let desc = script.executeAndReturnError(&errorDict).stringValue {
            let lines = desc.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            if let first = lines.first {
                let dirURL = URL(fileURLWithPath: first)
                let selURLs = lines.dropFirst().map { URL(fileURLWithPath: $0) }
                return (dirURL, selURLs)
            }
        }
        return nil
    }

    private func presentMenu(directory: URL, selectedURLs: [URL]) {
        let menu = NSMenu(title: "SkyMyMac MouseBoost")
        menu.autoenablesItems = false

        let headerTitle = tr("⚡ SkyMyMac • \(directory.lastPathComponent)", "⚡ SkyMyMac • \(directory.lastPathComponent)")
        let header = NSMenuItem(title: headerTitle, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        // 1. New File Submenu
        let newFileItem = NSMenuItem(title: tr("Tạo tệp mới tại đây", "New File Here"), action: nil, keyEquivalent: "")
        newFileItem.image = NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: nil)
        let newFileSub = NSMenu()
        for tpl in NewFileTemplate.allCases {
            let sub = makeItem(tpl.title, symbol: "doc.text") { [weak self] in
                _ = self?.createNewFile(template: tpl, in: directory)
            }
            newFileSub.addItem(sub)
        }
        newFileItem.submenu = newFileSub
        menu.addItem(newFileItem)

        // 2. Quick Video Project Folder Structure (Premiere / CapCut / DaVinci workflow)
        menu.addItem(makeItem(tr("Tạo bộ thư mục dựng phim (Source/PR/Export)", "New Video Edit Folder Tree"), symbol: "film.stack") { [weak self] in
            _ = self?.createVideoProjectStructure(in: directory)
        })

        menu.addItem(.separator())

        // 3. Open Here In Terminal / Installed Editors
        menu.addItem(makeItem(tr("Mở Terminal tại đây", "Open Terminal Here"), symbol: "terminal") { [weak self] in
            self?.openInTerminal(directory: directory)
        })

        let editors = Self.installedDeveloperApps()
        if !editors.isEmpty {
            let openWithItem = NSMenuItem(title: tr("Mở thư mục bằng ứng dụng...", "Open Folder In..."), action: nil, keyEquivalent: "")
            openWithItem.image = NSImage(systemSymbolName: "chevron.left.forwardslash.chevron.right", accessibilityDescription: nil)
            let sub = NSMenu()
            for appURL in editors {
                let name = appURL.deletingPathExtension().lastPathComponent
                let item = makeItem(name, symbol: "app") {
                    let config = NSWorkspace.OpenConfiguration()
                    NSWorkspace.shared.open([directory], withApplicationAt: appURL, configuration: config, completionHandler: nil)
                }
                let icon = NSWorkspace.shared.icon(forFile: appURL.path)
                icon.size = NSSize(width: 16, height: 16)
                item.image = icon
                sub.addItem(item)
            }
            openWithItem.submenu = sub
            menu.addItem(openWithItem)
        }

        // 4. Copy Path Options
        let targetForPath = selectedURLs.first ?? directory
        let copySubItem = NSMenuItem(title: tr("Sao chép đường dẫn", "Copy Path"), action: nil, keyEquivalent: "")
        copySubItem.image = NSImage(systemSymbolName: "link", accessibilityDescription: nil)
        let copySub = NSMenu()
        copySub.addItem(makeItem(tr("Đường dẫn đầy đủ (\(targetForPath.path))", "POSIX Path (\(targetForPath.path))"), symbol: "doc.on.doc") { [weak self] in
            let allPaths = (selectedURLs.isEmpty ? [directory] : selectedURLs).map(\.path).joined(separator: "\n")
            self?.copyString(allPaths)
        })
        copySub.addItem(makeItem(tr("Đường dẫn cho Terminal (escaped)", "Terminal Escaped Path"), symbol: "terminal") { [weak self] in
            let escaped = (selectedURLs.isEmpty ? [directory] : selectedURLs)
                .map { Self.shellEscaped($0.path) }
                .joined(separator: " ")
            self?.copyString(escaped)
        })
        copySub.addItem(makeItem(tr("Chỉ sao chép tên tệp", "Copy Filename Only"), symbol: "textformat") { [weak self] in
            let names = (selectedURLs.isEmpty ? [directory] : selectedURLs).map(\.lastPathComponent).joined(separator: "\n")
            self?.copyString(names)
        })
        copySubItem.submenu = copySub
        menu.addItem(copySubItem)

        menu.addItem(.separator())

        // 5. Selection-specific actions: Send to Drop Shelf, Cut/Move, Pin Image, Unquarantine, Force Delete
        if !selectedURLs.isEmpty {
            menu.addItem(makeItem(
                tr("Đưa \(selectedURLs.count) mục vào Khay kéo-thả (Drop Shelf)", "Send \(selectedURLs.count) Item(s) to Drop Shelf"),
                symbol: "tray.and.arrow.down.fill"
            ) {
                DropShelfManager.shared.addFiles(selectedURLs, showPanel: true)
            })

            menu.addItem(makeItem(
                tr("Cắt \(selectedURLs.count) mục đã chọn (Cut)", "Cut \(selectedURLs.count) Selected Item(s)"),
                symbol: "scissors"
            ) { [weak self] in
                self?.cutFileURLs = selectedURLs
                self?.lastActionStatus = tr("Đã đánh dấu cắt \(selectedURLs.count) mục.", "Marked \(selectedURLs.count) item(s) to move.")
            })

            if let first = selectedURLs.first,
               Self.imageExtensions.contains(first.pathExtension.lowercased()) {
                menu.addItem(makeItem(tr("Ghim ảnh này nổi lên màn hình", "Pin Image Overlay"), symbol: "pin.fill") {
                    if let img = NSImage(contentsOf: first) {
                        PinScreenshotManager.shared.pinImage(img, title: first.lastPathComponent)
                    }
                })

                let imageURLs = ImageToolsManager.filterImageURLs(selectedURLs)
                if !imageURLs.isEmpty {
                    let imgMenuRoot = NSMenuItem(
                        title: tr("Xử lý Ảnh nhanh (\(imageURLs.count) ảnh: Nén / Đổi đuôi / OCR)", "Quick Image Tools (\(imageURLs.count): Compress / Convert / OCR)"),
                        action: nil,
                        keyEquivalent: ""
                    )
                    imgMenuRoot.image = NSImage(systemSymbolName: "photo.stack.fill", accessibilityDescription: nil)
                    let imgSub = NSMenu()
                    imgSub.addItem(makeItem(tr("Bóc chữ trong ảnh (OCR Việt/Anh → Clipboard)", "Extract Text via OCR (VI/EN → Clipboard)"), symbol: "text.viewfinder") {
                        ScreenOCRManager.shared.recognizeImageFile(at: imageURLs[0])
                    })
                    imgSub.addItem(.separator())
                    imgSub.addItem(makeItem(tr("Nén giảm ~70% dung lượng (.jpg)", "Compress ~70% Smaller (.jpg)"), symbol: "arrow.down.right.and.arrow.up.left") {
                        ImageToolsManager.shared.processFiles(imageURLs, operation: .compress(quality: 0.68))
                    })
                    imgSub.addItem(makeItem(tr("Thu nhỏ chuẩn Full HD 1920px (.jpg)", "Resize Max 1920px Full HD (.jpg)"), symbol: "aspectratio") {
                        ImageToolsManager.shared.processFiles(imageURLs, operation: .resizeMax(pixels: 1920, quality: 0.84))
                    })
                    imgSub.addItem(.separator())
                    imgSub.addItem(makeItem(tr("Chuyển sang JPG (.jpg)", "Convert to JPG (.jpg)"), symbol: "photo") {
                        ImageToolsManager.shared.processFiles(imageURLs, operation: .toJPEG(quality: 0.90))
                    })
                    imgSub.addItem(makeItem(tr("Chuyển sang PNG (.png)", "Convert to PNG (.png)"), symbol: "photo.fill") {
                        ImageToolsManager.shared.processFiles(imageURLs, operation: .toPNG)
                    })
                    imgMenuRoot.submenu = imgSub
                    menu.addItem(imgMenuRoot)
                }
            }

            if selectedURLs.contains(where: { ["app", "dmg", "pkg"].contains($0.pathExtension.lowercased()) }) {
                menu.addItem(makeItem(tr("Gỡ chặn Gatekeeper (xattr -cr)", "Remove Gatekeeper Quarantine (xattr -cr)"), symbol: "lock.open.fill") { [weak self] in
                    self?.removeQuarantine(urls: selectedURLs)
                })
            }

            // Archive / Extract Submenu
            let archiveRoot = NSMenuItem(title: tr("Nén & Giải nén", "Compress & Extract"), action: nil, keyEquivalent: "")
            archiveRoot.image = NSImage(systemSymbolName: "archivebox.fill", accessibilityDescription: nil)
            let archSub = NSMenu()
            archSub.addItem(makeItem(tr("Nén thành .zip", "Compress to .zip"), symbol: "doc.zipper") { [weak self] in
                self?.compressItems(urls: selectedURLs, in: directory, format: "zip")
            })
            archSub.addItem(makeItem(tr("Nén thành .tar.gz", "Compress to .tar.gz"), symbol: "doc.zipper") { [weak self] in
                self?.compressItems(urls: selectedURLs, in: directory, format: "targz")
            })
            if Self.find7ZipBinary() != nil {
                archSub.addItem(makeItem(tr("Nén thành .7z", "Compress to .7z"), symbol: "doc.zipper") { [weak self] in
                    self?.compressItems(urls: selectedURLs, in: directory, format: "7z")
                })
            }
            let archiveExts: Set<String> = ["zip", "gz", "tgz", "tar", "7z", "rar"]
            if selectedURLs.contains(where: { archiveExts.contains($0.pathExtension.lowercased()) }) {
                archSub.addItem(.separator())
                archSub.addItem(makeItem(tr("Giải nén tại đây", "Extract Here"), symbol: "arrow.up.bin.fill") { [weak self] in
                    self?.extractArchives(urls: selectedURLs.filter { archiveExts.contains($0.pathExtension.lowercased()) }, in: directory)
                })
            }
            archiveRoot.submenu = archSub
            menu.addItem(archiveRoot)

            // Batch Rename, Desktop Alias, AirDrop
            menu.addItem(makeItem(tr("Đổi tên hàng loạt (Batch Rename)...", "Batch Rename..."), symbol: "pencil.and.list.clipboard") { [weak self] in
                self?.promptBatchRename(urls: selectedURLs)
            })
            menu.addItem(makeItem(tr("Tạo lối tắt ra Desktop", "Send to Desktop Shortcut"), symbol: "arrow.up.forward.app") { [weak self] in
                self?.sendToDesktopShortcut(urls: selectedURLs)
            })
            menu.addItem(makeItem(tr("Gửi qua AirDrop", "Share via AirDrop"), symbol: "airplayaudio") {
                NSSharingService(named: .sendViaAirDrop)?.perform(withItems: selectedURLs)
            })
        }

        if !cutFileURLs.isEmpty {
            menu.addItem(makeItem(
                tr("Chuyển \(cutFileURLs.count) mục đã cắt tới đây", "Move \(cutFileURLs.count) Cut Item(s) Here"),
                symbol: "arrow.down.doc.fill"
            ) { [weak self] in
                self?.moveCutFiles(to: directory)
            })
        }

        menu.addItem(makeItem(
            QuickActionsManager.shared.showHiddenFiles
                ? tr("Ẩn tệp hệ thống (.dotfiles)", "Hide Hidden Files")
                : tr("Hiện tệp ẩn (.dotfiles)", "Show Hidden Files"),
            symbol: "eye"
        ) {
            QuickActionsManager.shared.toggleHiddenFiles()
        })

        if !selectedURLs.isEmpty {
            menu.addItem(.separator())
            let delItem = makeItem(
                tr("Xóa vĩnh viễn ngay (Bỏ qua Thùng rác)...", "Delete Immediately (Skip Trash)..."),
                symbol: "trash.slash.fill"
            ) { [weak self] in
                self?.confirmPermanentDelete(urls: selectedURLs)
            }
            delItem.attributedTitle = NSAttributedString(
                string: delItem.title,
                attributes: [.foregroundColor: NSColor.systemRed, .font: NSFont.menuFont(ofSize: 0)]
            )
            menu.addItem(delItem)
        }

        let mouseLoc = NSEvent.mouseLocation
        menu.popUp(positioning: nil, at: mouseLoc, in: nil)
    }

    private func makeItem(_ title: String, symbol: String, action: @escaping () -> Void) -> NSMenuItem {
        let handler = ClosureMenuTarget(action)
        let item = NSMenuItem(title: title, action: #selector(ClosureMenuTarget.invoke), keyEquivalent: "")
        item.target = handler
        item.representedObject = handler // Retain target cleanly for menu lifetime
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            img.isTemplate = true
            item.image = img
        }
        return item
    }

    // MARK: - Concrete File Operations (Testable & Safe)

    @discardableResult
    public nonisolated static func uniqueDestinationURL(in directory: URL, preferredName: String) -> URL {
        let fm = FileManager.default
        let base = (preferredName as NSString).deletingPathExtension
        let ext = (preferredName as NSString).pathExtension
        var candidate = directory.appendingPathComponent(preferredName)
        var counter = 2
        while fm.fileExists(atPath: candidate.path) {
            let nextName = ext.isEmpty ? "\(base) \(counter)" : "\(base) \(counter).\(ext)"
            candidate = directory.appendingPathComponent(nextName)
            counter += 1
        }
        return candidate
    }

    public nonisolated static func shellEscaped(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    @discardableResult
    public func createNewFile(template: NewFileTemplate, in directory: URL, revealInFinder: Bool = true) -> URL? {
        let dest = Self.uniqueDestinationURL(in: directory, preferredName: template.baseFilename)
        do {
            switch template {
            case .txt:
                try "".write(to: dest, atomically: true, encoding: .utf8)
            case .md:
                try "# \(dest.deletingPathExtension().lastPathComponent)\n\n".write(to: dest, atomically: true, encoding: .utf8)
            case .docx:
                let tmpTxt = FileManager.default.temporaryDirectory.appendingPathComponent("skymac_\(UUID().uuidString).txt")
                defer { try? FileManager.default.removeItem(at: tmpTxt) }
                try "".write(to: tmpTxt, atomically: true, encoding: .utf8)
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/textutil")
                proc.arguments = ["-convert", "docx", tmpTxt.path, "-output", dest.path]
                try proc.run()
                proc.waitUntilExit()
                if !FileManager.default.fileExists(atPath: dest.path) {
                    try "".write(to: dest, atomically: true, encoding: .utf8)
                }
            case .csv:
                // UTF-8 BOM ensures Excel on macOS displays Vietnamese characters cleanly
                try "\u{FEFF}STT,Tên mục,Ghi chú\n".write(to: dest, atomically: true, encoding: .utf8)
            case .sh:
                try "#!/bin/zsh\nset -euo pipefail\n\n".write(to: dest, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest.path)
            case .py:
                try "#!/usr/bin/env python3\n# -*- coding: utf-8 -*-\n\n".write(to: dest, atomically: true, encoding: .utf8)
            case .json:
                try "{\n  \n}\n".write(to: dest, atomically: true, encoding: .utf8)
            case .html:
                let html = """
                <!DOCTYPE html>
                <html lang="vi">
                <head>
                  <meta charset="UTF-8" />
                  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
                  <title>Document</title>
                </head>
                <body>
                </body>
                </html>
                """
                try html.write(to: dest, atomically: true, encoding: .utf8)
            }
            if revealInFinder {
                NSWorkspace.shared.activateFileViewerSelecting([dest])
            }
            lastActionStatus = tr("Đã tạo \(dest.lastPathComponent)", "Created \(dest.lastPathComponent)")
            return dest
        } catch {
            lastActionStatus = tr("Lỗi tạo tệp: \(error.localizedDescription)", "Failed to create file: \(error.localizedDescription)")
            return nil
        }
    }

    @discardableResult
    public func createVideoProjectStructure(in directory: URL, revealInFinder: Bool = true) -> URL? {
        let df = DateFormatter()
        df.dateFormat = "yyyy_MM_dd"
        let rootName = "Project_\(df.string(from: Date()))"
        let rootURL = Self.uniqueDestinationURL(in: directory, preferredName: rootName)
        let subfolders = [
            "01_SOURCE_CLIP",
            "02_AUDIO_MUSIC",
            "03_PROJECT_PR",
            "04_GRAPHICS_SUB",
            "05_EXPORT"
        ]
        do {
            for sub in subfolders {
                try FileManager.default.createDirectory(at: rootURL.appendingPathComponent(sub), withIntermediateDirectories: true)
            }
            if revealInFinder {
                NSWorkspace.shared.activateFileViewerSelecting([rootURL])
            }
            lastActionStatus = tr("Đã tạo cây thư mục dựng phim \(rootURL.lastPathComponent)", "Created video project \(rootURL.lastPathComponent)")
            return rootURL
        } catch {
            lastActionStatus = error.localizedDescription
            return nil
        }
    }

    private func openInTerminal(directory: URL) {
        let termURL = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        NSWorkspace.shared.open([directory], withApplicationAt: termURL, configuration: .init(), completionHandler: nil)
    }

    private func copyString(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        lastActionStatus = tr("Đã sao chép đường dẫn vào Clipboard.", "Copied path to Clipboard.")
    }

    private func moveCutFiles(to destinationDir: URL) {
        let fm = FileManager.default
        var moved = 0
        for src in cutFileURLs {
            guard src.deletingLastPathComponent().standardizedFileURL != destinationDir.standardizedFileURL else { continue }
            let target = Self.uniqueDestinationURL(in: destinationDir, preferredName: src.lastPathComponent)
            if (try? fm.moveItem(at: src, to: target)) != nil {
                moved += 1
            }
        }
        cutFileURLs.removeAll()
        lastActionStatus = tr("Đã chuyển \(moved) mục tới \(destinationDir.lastPathComponent).", "Moved \(moved) item(s) to \(destinationDir.lastPathComponent).")
    }

    private func removeQuarantine(urls: [URL]) {
        DispatchQueue.global(qos: .userInitiated).async {
            for url in urls {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
                proc.arguments = ["-cr", url.path]
                try? proc.run()
                proc.waitUntilExit()
            }
            Task { @MainActor [weak self] in
                self?.lastActionStatus = tr("Đã gỡ chặn Gatekeeper cho \(urls.count) mục.", "Removed quarantine from \(urls.count) item(s).")
            }
        }
    }

    private func confirmPermanentDelete(urls: [URL]) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = tr("Xóa vĩnh viễn \(urls.count) mục đã chọn?", "Permanently delete \(urls.count) selected item(s)?")
        let names = urls.prefix(4).map(\.lastPathComponent).joined(separator: "\n• ")
        alert.informativeText = tr(
            "Thao tác này bỏ qua Thùng rác và KHÔNG THỂ hoàn tác:\n• \(names)",
            "This skips the Trash and CANNOT be undone:\n• \(names)"
        )
        let cancelBtn = alert.addButton(withTitle: tr("Hủy", "Cancel"))
        let deleteBtn = alert.addButton(withTitle: tr("Xóa vĩnh viễn", "Delete Immediately"))
        cancelBtn.keyEquivalent = "\u{1b}"
        deleteBtn.hasDestructiveAction = true
        if alert.runModal() == .alertSecondButtonReturn {
            var deleted = 0
            for u in urls {
                if (try? FileManager.default.removeItem(at: u)) != nil {
                    deleted += 1
                }
            }
            lastActionStatus = tr("Đã xóa vĩnh viễn \(deleted) mục.", "Permanently deleted \(deleted) item(s).")
        }
    }

    private static func installedDeveloperApps() -> [URL] {
        let candidates = [
            "/Applications/Visual Studio Code.app",
            "/Applications/Cursor.app",
            "/Applications/Antigravity.app",
            "/Applications/Sublime Text.app",
            "/Applications/Zed.app",
            "/Applications/iTerm.app",
            "/Applications/Warp.app",
            "/Applications/Adobe Bridge 2026/Adobe Bridge 2026.app",
            "/Applications/Adobe Premiere Pro 2026/Adobe Premiere Pro 2026.app"
        ]
        return candidates.compactMap { path in
            FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
        }
    }

    public nonisolated static func find7ZipBinary() -> String? {
        for path in ["/opt/homebrew/bin/7zz", "/usr/local/bin/7zz", "/opt/homebrew/bin/7z", "/usr/local/bin/7z"] {
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return nil
    }

    /// Global shortcut helper: compresses currently selected Finder items into `.zip`.
    public func compressFinderSelectionNow() {
        guard let ctx = queryFinderContext() else {
            HUDToastManager.shared.show(icon: "exclamationmark.triangle.fill", title: tr("Không lấy được mục đang chọn trong Finder", "Could not read Finder selection"), tint: Tone.warn)
            return
        }
        if ctx.selected.isEmpty {
            // Never write the zip inside the directory being archived! Place it in parent directory.
            let parent = ctx.directory.deletingLastPathComponent()
            compressItems(urls: [ctx.directory], in: parent, format: "zip")
        } else {
            compressItems(urls: ctx.selected, in: ctx.directory, format: "zip")
        }
    }

    public func compressItems(urls: [URL], in directory: URL, format: String) {
        guard !urls.isEmpty else { return }
        let baseName = urls.count == 1 ? urls[0].deletingPathExtension().lastPathComponent : "Archive"
        let ext = format == "targz" ? "tar.gz" : (format == "7z" ? "7z" : "zip")
        // Ensure destination is never placed inside any source directory being compressed
        let safeOutDir: URL = {
            if urls.count == 1 && urls[0].standardizedFileURL == directory.standardizedFileURL {
                return directory.deletingLastPathComponent()
            }
            return directory
        }()
        let dest = Self.uniqueDestinationURL(in: safeOutDir, preferredName: "\(baseName).\(ext)")

        DispatchQueue.global(qos: .userInitiated).async {
            var ok = false
            let names = urls.map(\.lastPathComponent)
            if format == "zip" {
                if urls.count == 1 {
                    let p = Process()
                    p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                    p.arguments = ["-c", "-k", "--keepParent", urls[0].path, dest.path]
                    try? p.run(); p.waitUntilExit()
                    ok = (p.terminationStatus == 0)
                } else {
                    let p = Process()
                    p.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
                    p.currentDirectoryURL = safeOutDir
                    p.arguments = ["-r", dest.path, "--"] + names
                    try? p.run(); p.waitUntilExit()
                    ok = (p.terminationStatus == 0)
                }
            } else if format == "targz" {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
                p.currentDirectoryURL = safeOutDir
                p.arguments = ["-czf", dest.path, "--"] + names
                try? p.run(); p.waitUntilExit()
                ok = (p.terminationStatus == 0)
            } else if format == "7z", let bin7z = Self.find7ZipBinary() {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: bin7z)
                p.currentDirectoryURL = safeOutDir
                p.arguments = ["a", "--", dest.path] + names
                try? p.run(); p.waitUntilExit()
                ok = (p.terminationStatus == 0)
            }
            if !ok {
                try? FileManager.default.removeItem(at: dest)
            }
            Task { @MainActor [weak self] in
                if ok {
                    self?.lastActionStatus = tr("Đã nén thành \(dest.lastPathComponent)", "Compressed to \(dest.lastPathComponent)")
                    HUDToastManager.shared.show(icon: "doc.zipper", title: tr("Đã nén \(dest.lastPathComponent)", "Created \(dest.lastPathComponent)"), tint: Tone.good)
                    NSWorkspace.shared.activateFileViewerSelecting([dest])
                } else {
                    HUDToastManager.shared.show(icon: "xmark.octagon.fill", title: tr("Nén tệp thất bại", "Compression failed"), tint: Tone.bad)
                }
            }
        }
    }

    public func extractArchives(urls: [URL], in directory: URL) {
        DispatchQueue.global(qos: .userInitiated).async {
            var count = 0
            for url in urls {
                let ext = url.pathExtension.lowercased()
                let folderName = url.deletingPathExtension().lastPathComponent
                let outDir = Self.uniqueDestinationURL(in: directory, preferredName: folderName)
                try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
                let p = Process()
                if ext == "zip" {
                    p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                    p.arguments = ["-x", "-k", url.path, outDir.path]
                } else if ext == "tar" || ext == "gz" || ext == "tgz" {
                    p.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
                    p.arguments = ["-xf", url.path, "-C", outDir.path]
                } else if let bin7z = Self.find7ZipBinary() {
                    p.executableURL = URL(fileURLWithPath: bin7z)
                    p.arguments = ["x", url.path, "-o\(outDir.path)", "-y"]
                } else {
                    continue
                }
                try? p.run(); p.waitUntilExit()
                if p.terminationStatus == 0 { count += 1 }
            }
            Task { @MainActor [weak self] in
                self?.lastActionStatus = tr("Đã giải nén \(count) tệp.", "Extracted \(count) archive(s).")
                HUDToastManager.shared.show(icon: "arrow.up.bin.fill", title: tr("Đã giải nén \(count) tệp", "Extracted \(count) archive(s)"), tint: Tone.good)
            }
        }
    }

    private func promptBatchRename(urls: [URL]) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = tr("Đổi tên hàng loạt (\(urls.count) mục)", "Batch Rename (\(urls.count) items)")
        alert.informativeText = tr("Nhập tiền tố tên mới (ví dụ: Anh_ → Anh_01, Anh_02...):", "Enter new filename prefix (e.g. Photo_ → Photo_01, Photo_02...):")
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        input.stringValue = "File_"
        alert.accessoryView = input
        alert.addButton(withTitle: tr("Đổi tên", "Rename"))
        alert.addButton(withTitle: tr("Hủy", "Cancel"))
        if alert.runModal() == .alertFirstButtonReturn {
            let prefix = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !prefix.isEmpty else { return }
            let renamed = Self.batchRenameFiles(urls: urls, prefix: prefix, startIndex: 1)
            lastActionStatus = tr("Đã đổi tên \(renamed) mục.", "Renamed \(renamed) item(s).")
            HUDToastManager.shared.show(icon: "pencil.and.list.clipboard", title: tr("Đã đổi tên \(renamed) tệp", "Renamed \(renamed) file(s)"), tint: Tone.good)
        }
    }

    public nonisolated static func batchRenameFiles(urls: [URL], prefix: String, startIndex: Int = 1) -> Int {
        let sanitizedPrefix = prefix
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "\0", with: "")
            .replacingOccurrences(of: "..", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sanitizedPrefix.isEmpty else { return 0 }
        let fm = FileManager.default
        var count = 0
        for (idx, url) in urls.enumerated() {
            let num = String(format: "%02d", startIndex + idx)
            let ext = url.pathExtension
            let newName = ext.isEmpty ? "\(sanitizedPrefix)\(num)" : "\(sanitizedPrefix)\(num).\(ext)"
            let dest = uniqueDestinationURL(in: url.deletingLastPathComponent(), preferredName: newName)
            if (try? fm.moveItem(at: url, to: dest)) != nil {
                count += 1
            }
        }
        return count
    }

    private func sendToDesktopShortcut(urls: [URL]) {
        let desktop = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
        var created = 0
        for url in urls {
            let dest = Self.uniqueDestinationURL(in: desktop, preferredName: url.lastPathComponent)
            if (try? FileManager.default.createSymbolicLink(at: dest, withDestinationURL: url)) != nil {
                created += 1
            }
        }
        lastActionStatus = tr("Đã tạo \(created) lối tắt trên Desktop.", "Created \(created) Desktop shortcut(s).")
        HUDToastManager.shared.show(icon: "arrow.up.forward.app", title: tr("Đã tạo \(created) lối tắt ra Desktop", "Sent \(created) shortcut(s) to Desktop"), tint: Tone.good)
    }
}

@MainActor
private final class ClosureMenuTarget: NSObject {
    private let block: () -> Void
    init(_ block: @escaping () -> Void) { self.block = block }
    @objc func invoke() { block() }
}
