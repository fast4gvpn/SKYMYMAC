import SwiftUI
import AppKit

@MainActor
public final class AboutServicesWindowController {
    public static let shared = AboutServicesWindowController()
    private var window: NSWindow?

    private init() {}

    public func showWindow() {
        if let win = window {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let hosting = NSHostingController(rootView: AboutServicesView())
        hosting.sizingOptions = []

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = tr("Giới thiệu SkyMyMac & Dịch vụ Tài khoản Bản quyền", "About SkyMyMac & Official Account Services")
        win.contentViewController = hosting
        win.setContentSize(NSSize(width: 580, height: 640))
        win.contentMinSize = NSSize(width: 520, height: 520)
        win.isReleasedWhenClosed = false
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = win
    }
}

public struct AboutServicesView: View {
    @State private var showFullPoster = true
    @State private var showDonateSheet = false
    @State private var copiedSTK = false

    private var posterImage: NSImage? {
        guard let url = Bundle.main.url(forResource: "adobe_pricing", withExtension: "jpg") else { return nil }
        return NSImage(contentsOf: url)
    }

    private var donateQRImage: NSImage? {
        guard let url = Bundle.main.url(forResource: "donate_qr", withExtension: "jpg") else { return nil }
        return NSImage(contentsOf: url)
    }

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // 1. App Copyright, Author & Coffee Donate Banner
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [Tone.accent, Tone.accent.opacity(0.65)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: 48, height: 48)
                                Image(systemName: "sparkles.rectangle.stack.fill")
                                    .font(.system(size: 22, weight: .bold))
                                    .foregroundColor(.white)
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text("SkyMyMac")
                                        .font(.system(size: 16, weight: .bold))
                                    Text("v\(SkyLogger.appVersion)")
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Tone.accent.opacity(0.15)))
                                        .foregroundColor(Tone.accent)
                                }
                                Text(tr(
                                    "Bản quyền phát triển © Doanh • Bộ tiện ích hệ thống miễn phí dành cho người dùng macOS.",
                                    "Developed by © Doanh • Free all-in-one system utility for macOS users."
                                ))
                                .font(.system(size: FS.label))
                                .foregroundColor(Tone.muted)
                            }

                            Spacer()

                            Button(action: {
                                NSWorkspace.shared.open(AppUpdaterManager.releasesWebURL)
                            }) {
                                Label("GitHub", systemImage: "arrow.up.right.square")
                                    .font(.system(size: FS.caption, weight: .semibold))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        Divider()

                        // Buy Me a Coffee / Donate Bar
                        HStack(spacing: 10) {
                            Image(systemName: "cup.and.saucer.fill")
                                .font(.system(size: 15))
                                .foregroundColor(Tone.warn)
                            Text(tr(
                                "Nếu thấy SkyMyMac hữu ích cho công việc, hãy mời mình 1 cốc cafe để tiếp thêm động lực nhé! ☕❤️",
                                "If SkyMyMac helps your daily workflow, consider buying me a coffee! ☕❤️"
                            ))
                            .font(.system(size: FS.label))
                            .foregroundColor(.primary.opacity(0.9))
                            Spacer()
                            UniformActionButton(
                                tr("Mời Cafe (Donate)", "Donate QR"),
                                icon: "qrcode",
                                isPrimary: true,
                                tint: Tone.warn,
                                expandWidth: false
                            ) {
                                showDonateSheet = true
                            }
                        }
                        .padding(8)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Tone.warn.opacity(0.09))
                        )
                    }
                    .padding(12)
                    .cardBackground()

                    // 2. Account Services Overview Cards (Subtle, Trustworthy, Clear)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundColor(Tone.warn)
                                .font(.system(size: 14))
                            Text(tr("Dịch vụ Tài khoản Bản quyền Chính hãng — Uy tín & Bảo hành Full-time", "Official Digital Subscriptions — Full-time Warranty"))
                                .font(.system(size: FS.title, weight: .bold))
                            Spacer()
                        }

                        Text(tr(
                            "Đồng hành duy trì phát triển SkyMyMac miễn phí — Hỗ trợ cài đặt từ xa 24/7, ổn định lâu dài & hoàn tiền linh hoạt:",
                            "Supporting free SkyMyMac development — 24/7 remote setup, rock-solid stability & full warranty:"
                        ))
                        .font(.system(size: FS.label))
                        .foregroundColor(Tone.muted)

                        // 3 Service Highlights
                        VStack(spacing: 8) {
                            ServiceHighlightRow(
                                icon: "paintbrush.pointed.fill",
                                iconColor: .red,
                                title: "Adobe Creative Cloud Full 20+ App + GenFill AI",
                                subtitle: tr(
                                    "Photoshop, Premiere, After Effects, Lightroom, Illustrator... Có gói Cấp TK tiết kiệm (từ 350k) & gói Add Chính Chủ 100GB Cloud không quét/out.",
                                    "Full 20+ Adobe apps + Generative Fill AI. Available as Provided Account or Direct Official Email Upgrade (100GB Cloud)."
                                ),
                                badge: tr("Phổ biến nhất", "Best Seller")
                            )

                            ServiceHighlightRow(
                                icon: "externaldrive.fill.badge.icloud",
                                iconColor: .blue,
                                title: "Google Drive / Google One Chính Chủ",
                                subtitle: tr(
                                    "Nâng cấp dung lượng 100GB / 200GB / 2TB / 5TB trực tiếp trên Gmail cá nhân, dữ liệu riêng tư an toàn tuyệt đối, bảo hành trọn gói.",
                                    "Direct storage upgrade (100GB / 200GB / 2TB / 5TB) on your personal Google account with full privacy."
                                ),
                                badge: "100GB – 5TB"
                            )

                            ServiceHighlightRow(
                                icon: "sparkles",
                                iconColor: .green,
                                title: "ChatGPT Plus & Tài khoản Công cụ AI / Làm việc",
                                subtitle: tr(
                                    "ChatGPT Plus, Canva Pro, CapCut Pro & các công cụ phục vụ thiết kế, dựng phim, lập trình và văn phòng.",
                                    "ChatGPT Plus, Canva Pro, CapCut Pro & productivity subscriptions."
                                ),
                                badge: "AI Pro"
                            )
                        }
                    }
                    .padding(12)
                    .cardBackground()

                    // 3. Detailed Adobe Pricing Poster & Zalo QR
                    if let img = posterImage {
                        VStack(alignment: .leading, spacing: 8) {
                            Button(action: {
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    showFullPoster.toggle()
                                }
                            }) {
                                HStack {
                                    Image(systemName: "photo.on.rectangle.angled")
                                        .foregroundColor(Tone.accent)
                                    Text(tr("Bảng giá chi tiết Adobe & Mã QR Nhóm Hỗ Trợ Zalo", "Detailed Adobe Pricing & Zalo Support QR"))
                                        .font(.system(size: FS.body, weight: .semibold))
                                    Spacer()
                                    Text(showFullPoster ? tr("Thu gọn", "Collapse") : tr("Xem bảng giá", "Expand"))
                                        .font(.system(size: FS.caption, weight: .medium))
                                        .foregroundColor(Tone.accent)
                                    Image(systemName: showFullPoster ? "chevron.up" : "chevron.down")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundColor(Tone.muted)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if showFullPoster {
                                Image(nsImage: img)
                                    .resizable()
                                    .scaledToFit()
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .stroke(Color.primary.opacity(0.1), lineWidth: 1)
                                    )
                            }
                        }
                        .padding(12)
                        .cardBackground()
                    }
                }
                .padding(14)
            }

            Divider()

            // Bottom Action Bar: Zalo + Facebook + Copy Bank Account
            HStack(spacing: 8) {
                UniformActionButton(
                    tr("Nhắn Zalo Tư Vấn (08 6832 6832)", "Chat on Zalo (08 6832 6832)"),
                    icon: "message.fill",
                    isPrimary: true,
                    tint: Tone.accent,
                    expandWidth: false
                ) {
                    if let url = URL(string: "https://zalo.me/0868326832") {
                        NSWorkspace.shared.open(url)
                    }
                }

                UniformActionButton(
                    tr("Box Zalo Hỗ Trợ", "Zalo Support Group"),
                    icon: "person.3.fill",
                    isPrimary: false,
                    tint: Tone.good,
                    expandWidth: false
                ) {
                    if let url = URL(string: "https://zalo.me/g/ds7ajncilihx3uzd1syg") {
                        NSWorkspace.shared.open(url)
                    }
                }

                UniformActionButton(
                    "Facebook",
                    icon: "person.crop.circle.badge.checkmark",
                    isPrimary: false,
                    tint: .primary,
                    expandWidth: false
                ) {
                    if let url = URL(string: "https://facebook.com/doanhphoto") {
                        NSWorkspace.shared.open(url)
                    }
                }

                Spacer()

                UniformActionButton(
                    copiedSTK ? tr("✓ Đã chép STK: 71728888888", "✓ Copied: 71728888888") : tr("Chép STK Techcombank", "Copy Techcombank Acct"),
                    icon: copiedSTK ? "checkmark.circle.fill" : "doc.on.doc",
                    isPrimary: false,
                    tint: copiedSTK ? Tone.good : Tone.warn,
                    expandWidth: false
                ) {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString("71728888888", forType: .string)
                    copiedSTK = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                        copiedSTK = false
                    }
                }
                .help("Techcombank • NGUYEN DUY ANH • 7172 8888 888")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 520, maxWidth: .infinity, minHeight: 520, maxHeight: .infinity)
        .sheet(isPresented: $showDonateSheet) {
            DonateQRSheetView(
                qrImage: donateQRImage,
                onClose: { showDonateSheet = false }
            )
        }
    }
}

private struct DonateQRSheetView: View {
    let qrImage: NSImage?
    let onClose: () -> Void
    @State private var copied = false

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: "cup.and.saucer.fill")
                    .foregroundColor(Tone.warn)
                Text(tr("Mời Doanh 1 cốc cafe ☕", "Buy Doanh a Coffee ☕"))
                    .font(.system(size: 15, weight: .bold))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundColor(Tone.muted)
                }
                .buttonStyle(.plain)
            }

            if let qrImage {
                Image(nsImage: qrImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 300, maxHeight: 370)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.primary.opacity(0.1), lineWidth: 1)
                    )
            } else {
                Text("TECHCOMBANK • NGUYEN DUY ANH\nSTK: 7172 8888 888")
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .multilineTextAlignment(.center)
                    .padding(24)
            }

            Text(tr("Cảm ơn bạn rất nhiều vì đã ủng hộ SkyMyMac! ❤️", "Thank you so much for supporting SkyMyMac! ❤️"))
                .font(.system(size: FS.label))
                .foregroundColor(Tone.muted)

            HStack(spacing: 8) {
                UniformActionButton(
                    copied ? tr("✓ Đã sao chép STK: 71728888888", "✓ Copied: 71728888888") : tr("Sao chép STK: 7172 8888 888", "Copy Acct: 7172 8888 888"),
                    icon: copied ? "checkmark.circle.fill" : "doc.on.doc",
                    isPrimary: true,
                    tint: copied ? Tone.good : Tone.accent,
                    expandWidth: false
                ) {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString("71728888888", forType: .string)
                    copied = true
                }

                UniformActionButton(tr("Đóng", "Close"), expandWidth: false) {
                    onClose()
                }
            }
        }
        .padding(16)
        .frame(width: 350)
    }
}

private struct ServiceHighlightRow: View {
    let icon: String
    let iconColor: Color
    let title: String
    let subtitle: String
    let badge: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(iconColor)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(iconColor.opacity(0.14)))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: FS.body, weight: .semibold))
                    Spacer()
                    Text(badge)
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(iconColor.opacity(0.15)))
                        .foregroundColor(iconColor)
                }
                Text(subtitle)
                    .font(.system(size: FS.caption))
                    .foregroundColor(Tone.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }
}
