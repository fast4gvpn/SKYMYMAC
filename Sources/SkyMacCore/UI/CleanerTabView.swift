import SwiftUI

public struct CleanerTabView: View {
    @ObservedObject var cleaner: SystemCleanerManager

    public init(cleaner: SystemCleanerManager) {
        self.cleaner = cleaner
    }

    public var body: some View {
        VStack(spacing: 8) {
            UniformSegmentedBar(
                items: [
                    (0, tr("Rác", "Junk")),
                    (1, tr("Ứng dụng", "Apps")),
                    (2, tr("Tệp lớn", "Large")),
                    (3, tr("Trùng lặp", "Dups")),
                    (4, tr("Thư mục", "Tree"))
                ],
                selection: $cleaner.selectedSection
            )
            .padding(.horizontal, 10)
            .padding(.top, 8)

            if let msg = cleaner.lastCleanMessage {
                Text(msg)
                    .font(.system(size: FS.caption, weight: .medium))
                    .foregroundColor(Tone.good)
            }

            ScrollView {
                VStack(spacing: 8) {
                    switch cleaner.selectedSection {
                    case 0: junkSection
                    case 1: appsSection
                    case 2: largeFilesSection
                    case 3: duplicatesSection
                    default: folderTreeSection
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
        }
    }

    private func confirmAction(title: String, message: String, confirmTitle: String, isDestructive: Bool = true) -> Bool {
        cleaner.onModalPanelStateChange?(true)
        defer { cleaner.onModalPanelStateChange?(false) }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = isDestructive ? .warning : .informational
        alert.messageText = title
        alert.informativeText = message
        let cancelBtn = alert.addButton(withTitle: tr("Huỷ", "Cancel"))
        let confirmBtn = alert.addButton(withTitle: confirmTitle)
        cancelBtn.keyEquivalent = "\u{1b}"
        confirmBtn.hasDestructiveAction = isDestructive
        return alert.runModal() == .alertSecondButtonReturn
    }

    private var junkSection: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("Quét bộ nhớ đệm & rác hệ thống", "System Caches & Logs"))
                        .font(.system(size: FS.body, weight: .semibold))
                    Text(tr("An toàn, không xóa dữ liệu cá nhân", "Safe cleanup without touching personal files"))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                }
                Spacer()
                UniformActionButton(
                    cleaner.isScanningJunk ? tr("Đang quét...", "Scanning...") : tr("Quét rác", "Scan"),
                    icon: "magnifyingglass",
                    expandWidth: false
                ) {
                    cleaner.scanJunk()
                }
                .disabled(cleaner.isScanningJunk)

                if cleaner.totalSelectedJunkBytes > 0 {
                    UniformActionButton(
                        tr("Dọn ", "Clean ") + SystemCleanerManager.formatBytes(cleaner.totalSelectedJunkBytes),
                        icon: "sparkles",
                        isPrimary: true,
                        expandWidth: false
                    ) {
                        let includesTrash = cleaner.junkCategories.contains { $0.id == "trash" && $0.isSelected && $0.sizeBytes > 0 }
                        if includesTrash {
                            let ok = confirmAction(
                                title: tr("Xác nhận dọn sạch Thùng rác?", "Empty System Trash permanently?"),
                                message: tr(
                                    "Bạn đã chọn mục Thùng rác hệ thống. Các tệp trong Thùng rác sẽ bị xoá VĨNH VIỄN và không thể khôi phục.",
                                    "System Trash is selected. Items inside Trash will be permanently deleted and cannot be recovered."
                                ),
                                confirmTitle: tr("Dọn ngay", "Clean Now")
                            )
                            if ok { cleaner.cleanSelectedJunk() }
                        } else {
                            cleaner.cleanSelectedJunk()
                        }
                    }
                    .disabled(cleaner.isCleaningJunk)
                }
            }
            .padding(10)
            .cardBackground()

            ForEach(Array(cleaner.junkCategories.enumerated()), id: \.element.id) { idx, item in
                HStack {
                    Toggle("", isOn: Binding(
                        get: { cleaner.junkCategories[idx].isSelected },
                        set: { cleaner.junkCategories[idx].isSelected = $0 }
                    ))
                    .labelsHidden()
                    Image(systemName: item.icon)
                        .foregroundColor(Tone.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.localizedTitle)
                            .font(.system(size: FS.body, weight: .semibold))
                        Text("\(item.fileCount) " + tr("tệp", "files"))
                            .font(.system(size: FS.caption))
                            .foregroundColor(Tone.muted)
                    }
                    Spacer()
                    Text(item.sizeFormatted)
                        .font(.system(size: FS.label, weight: .semibold, design: .monospaced))
                }
                .padding(10)
                .cardBackground()
            }
        }
    }

    private var appsSection: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("Gỡ ứng dụng & Dọn tàn dư", "App Uninstaller & Leftovers"))
                        .font(.system(size: FS.body, weight: .semibold))
                    Text(tr("Quét /Applications cùng Cache & Application Support", "Scans apps and ~/Library leftovers"))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                }
                Spacer()
                UniformActionButton(
                    cleaner.isScanningApps ? tr("Đang tải...", "Loading...") : tr("Quét ứng dụng", "Scan Apps"),
                    icon: "arrow.clockwise",
                    isPrimary: cleaner.installedApps.isEmpty,
                    expandWidth: false
                ) {
                    cleaner.scanInstalledApps()
                }
                .disabled(cleaner.isScanningApps)
            }
            .padding(10)
            .cardBackground()

            ForEach(cleaner.installedApps.prefix(40)) { app in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.appURL.path))
                            .resizable()
                            .frame(width: 24, height: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(app.name)
                                .font(.system(size: FS.body, weight: .semibold))
                                .lineLimit(1)
                            Text(app.bundleID)
                                .font(.system(size: FS.caption))
                                .foregroundColor(Tone.muted)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(app.totalSizeFormatted)
                            .font(.system(size: FS.label, weight: .semibold, design: .monospaced))
                        Button(action: { NSWorkspace.shared.activateFileViewerSelecting([app.appURL]) }) {
                            Image(systemName: "folder")
                                .font(.system(size: 11))
                                .foregroundColor(Tone.muted)
                        }
                        .buttonStyle(.plain)
                        .help(tr("Mở ứng dụng trong Finder", "Show App in Finder"))
                        Button(app.isInspectingLeftovers ? "..." : tr("Tìm rác", "Leftovers")) {
                            cleaner.inspectLeftovers(for: app)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .disabled(app.isInspectingLeftovers)
                        Button(tr("Gỡ", "Remove")) {
                            let ok = confirmAction(
                                title: tr("Gỡ ứng dụng \(app.name)?", "Uninstall \(app.name)?"),
                                message: tr(
                                    "Ứng dụng và các mục dữ liệu đang chọn (\(app.totalSizeFormatted)) sẽ được chuyển vào Thùng rác.",
                                    "The app and selected leftover data (\(app.totalSizeFormatted)) will be moved to Trash."
                                ),
                                confirmTitle: tr("Gỡ vào Thùng rác", "Move to Trash")
                            )
                            if ok { cleaner.uninstallApp(app) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .foregroundColor(Tone.bad)
                    }

                    if !app.leftovers.isEmpty {
                        Divider()
                        HStack {
                            Text(tr("Dữ liệu & Cache tìm thấy (\(app.leftovers.count) mục):", "App Data & Caches (\(app.leftovers.count) items):"))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(Tone.warn)
                            Spacer()
                            Button(tr("Dọn rác đã chọn", "Clean Selected")) {
                                cleaner.cleanSelectedLeftovers(for: app)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                        }

                        VStack(spacing: 4) {
                            ForEach(app.leftovers) { item in
                                HStack(spacing: 6) {
                                    Toggle("", isOn: Binding(
                                        get: { item.isSelected },
                                        set: { _ in cleaner.toggleLeftoverSelection(appID: app.id, itemID: item.id) }
                                    ))
                                    .labelsHidden()
                                    .controlSize(.mini)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.url.lastPathComponent)
                                            .font(.system(size: 10, weight: .medium))
                                            .lineLimit(1)
                                        Text("\(item.categoryName) • \(item.sizeFormatted)")
                                            .font(.system(size: 9, design: .monospaced))
                                            .foregroundColor(Tone.muted)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Button(action: { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }) {
                                        Image(systemName: "folder")
                                            .font(.system(size: 11))
                                            .foregroundColor(Tone.accent)
                                    }
                                    .buttonStyle(.plain)
                                    .help(tr("Mở trong Finder", "Show in Finder"))

                                    Button(action: { cleaner.deleteLeftover(for: app, item: item) }) {
                                        Image(systemName: "trash")
                                            .font(.system(size: 11))
                                            .foregroundColor(Tone.bad)
                                    }
                                    .buttonStyle(.plain)
                                    .help(tr("Chuyển vào Thùng rác", "Move to Trash"))
                                }
                            }
                        }
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
                    } else if cleaner.inspectedAppIDs.contains(app.id) && !app.isInspectingLeftovers {
                        Text(tr("Không thấy dữ liệu/cache tàn dư trong ~/Library.", "No leftover data or caches found in ~/Library."))
                            .font(.system(size: 10))
                            .foregroundColor(Tone.muted)
                    }
                }
                .padding(10)
                .cardBackground()
            }
        }
    }

    private var largeFilesSection: some View {
        VStack(spacing: 8) {
            // Cohesive Filter & Folder Target Card
            VStack(alignment: .leading, spacing: 8) {
                // Row 1: Target Directory Selector Bar
                HStack(spacing: 8) {
                    Image(systemName: cleaner.customLargeFileDirectory != nil ? "externaldrive.fill.badge.checkmark" : "folder.fill")
                        .font(.system(size: 13))
                        .foregroundColor(Tone.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(cleaner.customLargeFileDirectory?.lastPathComponent ?? tr("Tải về, Phim & Tài liệu", "Downloads, Movies & Documents"))
                            .font(.system(size: FS.label, weight: .semibold))
                            .lineLimit(1)
                        Text(cleaner.customLargeFileDirectory?.path ?? tr("3 thư mục người dùng mặc định", "Default user folders"))
                            .font(.system(size: 9))
                            .foregroundColor(Tone.muted)
                            .lineLimit(1)
                    }
                    Spacer()
                    if cleaner.customLargeFileDirectory != nil {
                        Button(action: { cleaner.resetLargeFileDirectory() }) {
                            Image(systemName: "arrow.uturn.backward.circle.fill")
                                .font(.system(size: 13))
                                .foregroundColor(Tone.muted)
                        }
                        .buttonStyle(.plain)
                        .help(tr("Đặt lại về thư mục mặc định", "Reset to default folders"))
                    }
                    UniformActionButton(tr("Chọn thư mục...", "Choose Folder..."), icon: "folder.badge.plus", expandWidth: false) {
                        cleaner.pickLargeFileDirectory()
                    }
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: Rad.sm).fill(Color.primary.opacity(0.04)))

                // Row 2: Clean Custom Dropdown Pills + Scan Button
                HStack(spacing: 6) {
                    Menu {
                        ForEach([50, 100, 200, 500, 1024], id: \.self) { mb in
                            let label = mb >= 1024 ? "≥ 1 GB" : "≥ \(mb) MB"
                            Toggle(isOn: Binding(
                                get: { cleaner.minLargeFileMB == mb },
                                set: { _ in cleaner.minLargeFileMB = mb }
                            )) {
                                Text(label)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "scalemass")
                                .font(.system(size: 10))
                            Text(cleaner.minLargeFileMB >= 1024 ? "≥ 1 GB" : "≥ \(cleaner.minLargeFileMB) MB")
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8, weight: .bold))
                        }
                        .font(.system(size: FS.caption + 0.5, weight: .semibold))
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: Rad.sm).fill(Color.primary.opacity(0.07)))
                    }
                    .menuStyle(.borderlessButton)

                    Menu {
                        ForEach([50, 80, 150, 300], id: \.self) { cap in
                            Toggle(isOn: Binding(
                                get: { cleaner.largeFileMaxResults == cap },
                                set: { _ in cleaner.largeFileMaxResults = cap }
                            )) {
                                Text("Top \(cap)")
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "list.number")
                                .font(.system(size: 10))
                            Text("Top \(cleaner.largeFileMaxResults)")
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8, weight: .bold))
                        }
                        .font(.system(size: FS.caption + 0.5, weight: .semibold))
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: Rad.sm).fill(Color.primary.opacity(0.07)))
                    }
                    .menuStyle(.borderlessButton)

                    Spacer()

                    if cleaner.isScanningLargeFiles {
                        UniformActionButton(tr("Dừng quét", "Stop"), icon: "stop.fill", isPrimary: false, tint: Tone.warn, expandWidth: false) {
                            cleaner.cancelLargeFileScan()
                        }
                    } else {
                        UniformActionButton(tr("Tìm tệp lớn", "Scan Files"), icon: "magnifyingglass", isPrimary: true, expandWidth: false) {
                            cleaner.scanLargeFiles()
                        }
                    }
                }

                if cleaner.isScanningLargeFiles || cleaner.largeFileScanNote != nil {
                    HStack(spacing: 6) {
                        if cleaner.isScanningLargeFiles {
                            ProgressView()
                                .controlSize(.mini)
                            Text(tr("Đang quét \(cleaner.largeFileScannedCount) tệp...", "Scanned \(cleaner.largeFileScannedCount) files..."))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(Tone.muted)
                        } else if let note = cleaner.largeFileScanNote {
                            Text(note)
                                .font(.system(size: 10))
                                .foregroundColor(Tone.warn)
                        }
                        Spacer()
                    }
                }
            }
            .padding(10)
            .cardBackground()

            if cleaner.largeFiles.isEmpty && !cleaner.isScanningLargeFiles {
                VStack(spacing: 6) {
                    Image(systemName: "doc.viewfinder")
                        .font(.system(size: 22))
                        .foregroundColor(Tone.muted)
                    Text(tr("Chọn thư mục hoặc ổ cứng cần kiểm tra rồi bấm 'Tìm tệp lớn'.", "Select a folder or drive above and click 'Scan Files'."))
                        .font(.system(size: FS.caption))
                        .foregroundColor(Tone.muted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            }

            ForEach(cleaner.largeFiles) { file in
                HStack(spacing: 8) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path))
                        .resizable()
                        .frame(width: 22, height: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(file.name)
                            .font(.system(size: FS.body, weight: .semibold))
                            .lineLimit(1)
                        Text(file.url.deletingLastPathComponent().path)
                            .font(.system(size: FS.caption))
                            .foregroundColor(Tone.muted)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(file.sizeFormatted)
                        .font(.system(size: FS.label, weight: .semibold, design: .monospaced))
                    Button(action: { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }) {
                        Image(systemName: "folder")
                            .foregroundColor(Tone.accent)
                    }
                    .buttonStyle(.plain)
                    .help(tr("Mở vị trí tệp trong Finder", "Reveal in Finder"))
                    Button(action: { cleaner.trashLargeFile(file) }) {
                        Image(systemName: "trash")
                            .foregroundColor(Tone.bad)
                    }
                    .buttonStyle(.plain)
                    .help(tr("Chuyển vào Thùng rác", "Move to Trash"))
                }
                .padding(10)
                .cardBackground()
            }
        }
    }

    private var duplicatesSection: some View {
        VStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tr("Quét tệp & ảnh trùng lặp (SHA-256)", "Duplicate Files & Photos Finder"))
                            .font(.system(size: FS.body, weight: .semibold))
                        Text(cleaner.duplicateScanDirectory.path)
                            .font(.system(size: FS.caption))
                            .foregroundColor(Tone.muted)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button(tr("Chọn nơi quét", "Choose Folder")) {
                        cleaner.pickDuplicateDirectory()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }

                HStack(spacing: 6) {
                    let home = FileManager.default.homeDirectoryForCurrentUser
                    ForEach([
                        ("Downloads", home.appendingPathComponent("Downloads")),
                        ("Pictures", home.appendingPathComponent("Pictures")),
                        ("Desktop", home.appendingPathComponent("Desktop"))
                    ], id: \.0) { label, url in
                        SelectableChipButton(label, isSelected: cleaner.duplicateScanDirectory == url) {
                            cleaner.duplicateScanDirectory = url
                        }
                    }
                    Spacer()
                    UniformActionButton(
                        cleaner.isScanningDuplicates ? tr("Đang quét...", "Scanning...") : tr("Quét trùng", "Scan"),
                        icon: "doc.on.doc",
                        isPrimary: true,
                        expandWidth: false
                    ) {
                        cleaner.scanDuplicates()
                    }
                    .disabled(cleaner.isScanningDuplicates)
                }

                if !cleaner.duplicateGroups.isEmpty {
                    let extraTotal = cleaner.duplicateGroups.reduce(0) { $0 + max(0, $1.files.count - 1) }
                    HStack {
                        Text(tr("\(cleaner.duplicateGroups.count) nhóm (\(extraTotal) bản thừa)", "\(cleaner.duplicateGroups.count) groups (\(extraTotal) extra)"))
                            .font(.system(size: FS.caption, weight: .semibold))
                            .foregroundColor(Tone.warn)
                        Spacer()
                        Button(tr("Xoá tất cả bản thừa", "Trash All Extras")) {
                            let ok = confirmAction(
                                title: tr("Chuyển \(extraTotal) tệp trùng vào Thùng rác?", "Move \(extraTotal) duplicate files to Trash?"),
                                message: tr(
                                    "Mỗi nhóm trùng sẽ giữ lại bản đầu tiên và chuyển các bản thừa vào Thùng rác.",
                                    "Each group keeps its first file and moves extra copies to Trash."
                                ),
                                confirmTitle: tr("Chuyển vào Thùng rác", "Move to Trash")
                            )
                            if ok { cleaner.trashAllExtraDuplicates() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.mini)
                    }
                }
            }
            .padding(10)
            .cardBackground()

            ForEach(cleaner.duplicateGroups) { group in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("\(group.files.count) bản giống nhau • \(SystemCleanerManager.formatBytes(group.fileSize))")
                            .font(.system(size: FS.caption, weight: .bold))
                            .foregroundColor(Tone.accent)
                        Spacer()
                        Text(tr("Dư \(SystemCleanerManager.formatBytes(group.wastedBytes))", "Wasted \(SystemCleanerManager.formatBytes(group.wastedBytes))"))
                            .font(.system(size: FS.caption))
                            .foregroundColor(Tone.warn)
                    }
                    ForEach(Array(group.files.enumerated()), id: \.element) { idx, fileURL in
                        HStack(spacing: 6) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: fileURL.path))
                                .resizable()
                                .frame(width: 16, height: 16)
                            Text(fileURL.lastPathComponent)
                                .font(.system(size: FS.caption, weight: idx == 0 ? .semibold : .regular))
                                .lineLimit(1)
                            if idx == 0 {
                                Text(tr("Giữ lại", "Keep"))
                                    .font(.system(size: 9, weight: .bold))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Tone.good.opacity(0.18)))
                                    .foregroundColor(Tone.good)
                            }
                            Spacer()
                            Button(action: { NSWorkspace.shared.activateFileViewerSelecting([fileURL]) }) {
                                Image(systemName: "folder").font(.system(size: 11)).foregroundColor(Tone.accent)
                            }.buttonStyle(.plain)
                            Button(action: { cleaner.trashDuplicateFile(fileURL, in: group.id) }) {
                                Image(systemName: "trash").font(.system(size: 11)).foregroundColor(Tone.bad)
                            }.buttonStyle(.plain)
                        }
                    }
                }
                .padding(10)
                .cardBackground()
            }
        }
    }

    private var folderTreeSection: some View {
        let maxBytes = max(Int64(1), cleaner.folderSpaceItems.first?.sizeBytes ?? 1)
        return VStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tr("Phân tích dung lượng thư mục", "Folder Space Analyzer"))
                            .font(.system(size: FS.body, weight: .semibold))
                        Text(cleaner.folderSpaceRoot.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~"))
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundColor(Tone.muted)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button(action: { cleaner.navigateFolderSpaceUp() }) {
                        Image(systemName: "arrow.up.to.line")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help(tr("Lên thư mục cha", "Up to parent folder"))

                    UniformActionButton(
                        cleaner.isScanningFolderSpace ? tr("Đang quét...", "Scanning...") : tr("Quét", "Scan"),
                        icon: "chart.bar.doc.horizontal",
                        isPrimary: true,
                        expandWidth: false
                    ) {
                        cleaner.scanFolderSpace()
                    }
                    .disabled(cleaner.isScanningFolderSpace)
                }

                HStack(spacing: 5) {
                    let home = FileManager.default.homeDirectoryForCurrentUser
                    ForEach([("Home", home), ("Downloads", home.appendingPathComponent("Downloads")), ("Documents", home.appendingPathComponent("Documents")), ("Library", home.appendingPathComponent("Library"))], id: \.0) { label, url in
                        Button(label) {
                            cleaner.scanFolderSpace(at: url)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
            }
            .padding(10)
            .cardBackground()

            ForEach(cleaner.folderSpaceItems) { item in
                let ratio = min(1.0, max(0.03, Double(item.sizeBytes) / Double(maxBytes)))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                            .resizable()
                            .frame(width: 18, height: 18)
                        Text(item.name)
                            .font(.system(size: FS.body, weight: .medium))
                            .lineLimit(1)
                        Spacer()
                        Text(item.sizeFormatted)
                            .font(.system(size: FS.caption, weight: .bold, design: .monospaced))
                            .foregroundColor(Tone.accent)
                        if item.isDirectory {
                            Button(action: { cleaner.scanFolderSpace(at: item.url) }) {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10))
                                    .foregroundColor(Tone.muted)
                            }
                            .buttonStyle(.plain)
                            .help(tr("Mở sâu vào thư mục", "Drill down"))
                        }
                        Button(action: { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }) {
                            Image(systemName: "folder")
                                .font(.system(size: 11))
                                .foregroundColor(Tone.accent)
                        }
                        .buttonStyle(.plain)
                        Button(action: {
                            let ok = confirmAction(
                                title: tr("Chuyển \"\(item.name)\" vào Thùng rác?", "Move \"\(item.name)\" to Trash?"),
                                message: tr(
                                    "Đường dẫn: \(item.url.path) (\(item.sizeFormatted)).",
                                    "Path: \(item.url.path) (\(item.sizeFormatted))."
                                ),
                                confirmTitle: tr("Chuyển vào Thùng rác", "Move to Trash")
                            )
                            if ok { cleaner.trashFolderSpaceItem(item) }
                        }) {
                            Image(systemName: "trash")
                                .font(.system(size: 11))
                                .foregroundColor(Tone.bad)
                        }
                        .buttonStyle(.plain)
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.08)).frame(height: 4)
                            Capsule().fill(Tone.accent).frame(width: g.size.width * ratio, height: 4)
                        }
                    }
                    .frame(height: 4)
                }
                .padding(8)
                .cardBackground()
            }
        }
    }
}
