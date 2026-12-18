import SwiftUI

public struct ClipboardOverlayView: View {
    @ObservedObject var manager: ClipboardManager

    public init(manager: ClipboardManager) {
        self.manager = manager
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Top Search Bar + Compact Top-Right Filter Tabs
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: FS.label))
                    .foregroundColor(Tone.muted)

                TextField(tr("gõ để tìm...", "type to search..."), text: $manager.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: FS.body))

                if !manager.searchQuery.isEmpty {
                    Button(action: { manager.searchQuery = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: FS.label))
                            .foregroundColor(Tone.muted)
                    }
                    .buttonStyle(.plain)
                }

                // Compact Filter Pills (Top-Right)
                HStack(spacing: 2) {
                    ForEach(ClipType.allCases, id: \.self) { type in
                        Button(action: { manager.selectedFilter = type }) {
                            Image(systemName: type.icon)
                                .font(.system(size: 10, weight: .medium))
                                .frame(width: 22, height: 20)
                                .background(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(manager.selectedFilter == type ? Tone.accent : Color.primary.opacity(0.05))
                                )
                                .foregroundColor(manager.selectedFilter == type ? .white : Tone.muted)
                        }
                        .buttonStyle(.plain)
                        .help(type.title)
                    }
                }

                Button(action: { manager.syncFromMaccyInBackground() }) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: FS.label))
                        .foregroundColor(Tone.accent)
                }
                .buttonStyle(.plain)
                .help(tr("Đồng bộ từ Maccy", "Sync from Maccy"))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.04))

            if let syncMsg = manager.maccySyncMessage {
                Text(syncMsg)
                    .font(.system(size: FS.caption))
                    .foregroundColor(Tone.good)
                    .padding(.vertical, 2)
            }

            Divider()

            let list = manager.filteredItems
            let pinnedItems = list.filter(\.isPinned)
            let unpinnedItems = list.filter { !$0.isPinned }

            if list.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 24))
                        .foregroundColor(Tone.muted)
                    Text(tr("Chưa có mục nào", "No clipboard items"))
                        .font(.system(size: FS.body))
                        .foregroundColor(Tone.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        // Distinct Pinned Section
                        if !pinnedItems.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Image(systemName: "pin.fill")
                                        .font(.system(size: 9))
                                        .foregroundColor(Tone.warn)
                                    Text(tr("Đã ghim", "Pinned"))
                                        .font(.system(size: FS.caption, weight: .semibold))
                                        .foregroundColor(Tone.warn)
                                }
                                .padding(.horizontal, 6)
                                .padding(.top, 2)

                                ForEach(Array(pinnedItems.enumerated()), id: \.element.id) { idx, item in
                                    MaccyCompactRowView(
                                        item: item,
                                        index: idx,
                                        isSelected: idx == manager.selectedIndex,
                                        imageURL: manager.imageURL(for: item),
                                        onSelect: { manager.pasteItem(item) },
                                        onTogglePin: { manager.togglePin(item) },
                                        onDelete: { manager.deleteItem(item) }
                                    )
                                }
                            }
                            .padding(4)
                            .background(
                                RoundedRectangle(cornerRadius: Rad.sm, style: .continuous)
                                    .fill(Tone.warn.opacity(0.08))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: Rad.sm, style: .continuous)
                                            .stroke(Tone.warn.opacity(0.22), lineWidth: 1)
                                    )
                            )
                        }

                        // Normal Unpinned Items
                        ForEach(Array(unpinnedItems.enumerated()), id: \.element.id) { offset, item in
                            let globalIdx = pinnedItems.count + offset
                            MaccyCompactRowView(
                                item: item,
                                index: globalIdx,
                                isSelected: globalIdx == manager.selectedIndex,
                                imageURL: manager.imageURL(for: item),
                                onSelect: { manager.pasteItem(item) },
                                onTogglePin: { manager.togglePin(item) },
                                onDelete: { manager.deleteItem(item) }
                            )
                        }
                    }
                    .padding(6)
                }
            }

            Divider()

            // Compact Footer
            HStack(spacing: 8) {
                Text("1–9 " + tr("Dán", "Paste"))
                Text("⌥P " + tr("Ghim", "Pin"))
                Text("⌥⌫ " + tr("Xoá", "Del"))
                Spacer()
                Text("\(Int(manager.hudWidth))×\(Int(manager.hudHeight))")
                    .font(.system(size: FS.caption, design: .monospaced))
                Text(tr("Chuột phải / Esc: Đóng", "Right-click / Esc: Close"))
            }
            .font(.system(size: FS.caption))
            .foregroundColor(Tone.muted)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
        }
        .frame(minWidth: 320, maxWidth: .infinity, minHeight: 280, maxHeight: .infinity)
        .background(.ultraThickMaterial)
        .clipShape(RoundedRectangle(cornerRadius: Rad.md, style: .continuous))
    }
}

private struct MaccyCompactRowView: View {
    let item: ClipItem
    let index: Int
    let isSelected: Bool
    let imageURL: URL?
    let onSelect: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    @State private var isHovering = false
    @State private var hoverPreviewTask: Task<Void, Never>?

    var body: some View {
        HStack(spacing: 6) {
            leadingVisual
                .frame(width: 16, height: 16)

            Text(item.title)
                .font(.system(size: FS.body))
                .foregroundColor(isSelected ? .white : .primary)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 4)

            if isHovering {
                Button(action: onTogglePin) {
                    Image(systemName: item.isPinned ? "pin.slash" : "pin")
                        .font(.system(size: 10))
                        .foregroundColor(isSelected ? .white : Tone.muted)
                }
                .buttonStyle(.plain)

                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 10))
                        .foregroundColor(isSelected ? .white : Tone.bad)
                }
                .buttonStyle(.plain)
            } else if index < 9 {
                Text("⌘\(index + 1)")
                    .font(.system(size: FS.caption, design: .monospaced))
                    .foregroundColor(isSelected ? .white.opacity(0.85) : Tone.muted)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(isSelected ? Tone.accent : (isHovering ? Color.primary.opacity(0.06) : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
            hoverPreviewTask?.cancel()
            if hovering {
                hoverPreviewTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 420_000_000)
                    guard !Task.isCancelled else { return }
                    ClipboardManager.shared.showHoverPreview(for: item)
                }
            } else {
                ClipboardManager.shared.hideHoverPreview(matching: item.id)
            }
        }
        .onDisappear {
            hoverPreviewTask?.cancel()
        }
        .onTapGesture(perform: onSelect)
    }

    @ViewBuilder
    private var leadingVisual: some View {
        if item.type == .color, let hex = item.colorHex, let color = colorFromHex(hex) {
            RoundedRectangle(cornerRadius: 3)
                .fill(color)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.primary.opacity(0.25), lineWidth: 0.5))
        } else if item.type == .image, let url = imageURL, let img = ClipboardThumbnailCache.shared.image(for: url) {
            Image(nsImage: img)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 16, height: 16)
                .clipShape(RoundedRectangle(cornerRadius: 2))
        } else {
            Image(systemName: item.type.icon)
                .font(.system(size: FS.caption))
                .foregroundColor(isSelected ? .white : Tone.muted)
        }
    }

    private func colorFromHex(_ hex: String) -> Color? {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard clean.count == 6 || clean.count == 8, let val = UInt64(clean, radix: 16) else { return nil }
        let r, g, b, a: Double
        if clean.count == 6 {
            r = Double((val >> 16) & 0xFF) / 255
            g = Double((val >> 8) & 0xFF) / 255
            b = Double(val & 0xFF) / 255
            a = 1
        } else {
            r = Double((val >> 24) & 0xFF) / 255
            g = Double((val >> 16) & 0xFF) / 255
            b = Double((val >> 8) & 0xFF) / 255
            a = Double(val & 0xFF) / 255
        }
        return Color(red: r, green: g, blue: b, opacity: a)
    }
}

private final class ClipboardThumbnailCache: @unchecked Sendable {
    static let shared = ClipboardThumbnailCache()
    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 120
    }

    func image(for url: URL) -> NSImage? {
        let key = url.path as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard let img = NSImage(contentsOf: url) else { return nil }
        cache.setObject(img, forKey: key)
        return img
    }
}

@MainActor
public final class ClipHoverPreviewModel: ObservableObject {
    @Published public var item: ClipItem?
    @Published public var imageURL: URL?
    public init() {}
}

public struct ClipHoverPreviewHostView: View {
    @ObservedObject var model: ClipHoverPreviewModel

    public init(model: ClipHoverPreviewModel) {
        self.model = model
    }

    public var body: some View {
        if let item = model.item {
            ClipHoverPreviewCard(item: item, imageURL: model.imageURL)
        } else {
            Color.clear.frame(width: 340, height: 300)
        }
    }
}

public struct ClipHoverPreviewCard: View {
    public let item: ClipItem
    public let imageURL: URL?

    public init(item: ClipItem, imageURL: URL?) {
        self.item = item
        self.imageURL = imageURL
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header: Type + Source App + Relative Time
            HStack(spacing: 6) {
                Image(systemName: item.type.icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Tone.accent)
                Text(item.sourceAppName ?? item.type.title)
                    .font(.system(size: FS.label, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                Text(item.relativeTimeText)
                    .font(.system(size: FS.caption, design: .monospaced))
                    .foregroundColor(Tone.muted)
            }

            Divider()

            // Main Content Preview
            Group {
                switch item.type {
                case .image:
                    if let url = imageURL, let nsImg = NSImage(contentsOf: url) {
                        VStack(spacing: 6) {
                            Image(nsImage: nsImg)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: 215)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            Text("\(Int(nsImg.size.width)) × \(Int(nsImg.size.height)) px")
                                .font(.system(size: FS.caption, design: .monospaced))
                                .foregroundColor(Tone.muted)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        Text(item.title)
                            .font(.system(size: FS.body))
                    }

                case .color:
                    VStack(spacing: 10) {
                        if let hex = item.colorHex {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(previewColor(from: hex) ?? .clear)
                                .frame(height: 110)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(Color.primary.opacity(0.2), lineWidth: 1)
                                )
                            Text(hex)
                                .font(.system(size: 15, weight: .bold, design: .monospaced))
                        }
                        Spacer(minLength: 0)
                    }

                case .file:
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(item.fileURLs ?? [item.detail], id: \.self) { path in
                                HStack(spacing: 6) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                                        .resizable()
                                        .frame(width: 20, height: 20)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text((path as NSString).lastPathComponent)
                                            .font(.system(size: FS.label, weight: .semibold))
                                            .lineLimit(1)
                                        Text(path)
                                            .font(.system(size: 9))
                                            .foregroundColor(Tone.muted)
                                            .lineLimit(2)
                                    }
                                }
                            }
                        }
                    }

                default:
                    let fullText = String((item.plainText ?? item.title).prefix(3000))
                    VStack(alignment: .leading, spacing: 6) {
                        ScrollView {
                            Text(fullText)
                                .font(.system(size: FS.label, design: item.type == .url ? .monospaced : .default))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                        let charCount = (item.plainText ?? item.title).count
                        let lineCount = (item.plainText ?? item.title).components(separatedBy: .newlines).count
                        Text(tr("\(charCount) ký tự • \(lineCount) dòng", "\(charCount) chars • \(lineCount) lines"))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundColor(Tone.muted)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(10)
        .frame(width: 340, height: 300)
        .background(.ultraThickMaterial)
        .clipShape(RoundedRectangle(cornerRadius: Rad.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Rad.md, style: .continuous)
                .stroke(Color.primary.opacity(0.14), lineWidth: 1)
        )
    }

    private func previewColor(from hex: String) -> Color? {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard clean.count == 6 || clean.count == 8, let val = UInt64(clean, radix: 16) else { return nil }
        if clean.count == 6 {
            return Color(
                red: Double((val >> 16) & 0xFF) / 255,
                green: Double((val >> 8) & 0xFF) / 255,
                blue: Double(val & 0xFF) / 255
            )
        }
        return Color(
            red: Double((val >> 24) & 0xFF) / 255,
            green: Double((val >> 16) & 0xFF) / 255,
            blue: Double((val >> 8) & 0xFF) / 255,
            opacity: Double(val & 0xFF) / 255
        )
    }
}
