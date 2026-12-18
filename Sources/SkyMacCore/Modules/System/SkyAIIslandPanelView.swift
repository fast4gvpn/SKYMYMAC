import SwiftUI
import AppKit

/// Compact, Siri-glow conversational multimodal SkyAI panel embedded inside SkyIsland:
/// Zero-Key Voice Conversation + Edge Neural / Gemini / OpenAI / macOS Enhanced TTS +
/// Multi-turn Chat Bubbles + Apple Intelligence + Screen Vision + Browser Summary + Writing Tools.
struct SkyAIIslandPanelView: View {
    let theme: IslandVisualTheme
    let onClose: () -> Void
    @ObservedObject var ai: SkyAIManager = .shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Header
            HStack(spacing: 5) {
                Image(systemName: "sparkles")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(LinearGradient(colors: [.pink, theme.accentColor, .cyan], startPoint: .leading, endPoint: .trailing))
                Text("SkyAI")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(.white)
                Text(ai.activeBrainBadge)
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundColor(ai.hasConfiguredAI ? theme.accentColor : .cyan)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.white.opacity(0.10)))

                Spacer()

                // 1-Tap Hands-Free Voice Conversation Toggle
                Button(action: { ai.toggleVoiceConversationMode() }) {
                    HStack(spacing: 3) {
                        Image(systemName: ai.voiceConversationMode ? "waveform.circle.fill" : "waveform.circle")
                            .font(.system(size: 9.5, weight: .bold))
                        Text(ai.voiceConversationMode ? tr("Đang trò chuyện", "Talking") : tr("Trò chuyện", "Talk"))
                            .font(.system(size: 8.5, weight: .bold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule().fill(
                            ai.voiceConversationMode
                                ? AnyShapeStyle(LinearGradient(colors: [.pink, .purple], startPoint: .leading, endPoint: .trailing))
                                : AnyShapeStyle(Color.white.opacity(0.14))
                        )
                    )
                }
                .buttonStyle(.plain)
                .help(tr("Bật trò chuyện giọng nói rảnh tay (nói xong AI đáp rồi tự nghe tiếp)", "Hands-free voice conversation loop"))

                if !ai.messages.isEmpty || !ai.promptText.isEmpty || ai.attachedContextLabel != nil {
                    Button(tr("Mới", "New")) {
                        ai.clearSession()
                        DynamicIslandManager.shared.updateWindowGeometryPublic(animated: true)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.white.opacity(0.75))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
                }
                Button("×") {
                    ai.voiceConversationMode = false
                    ai.stopListening()
                    onClose()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.white.opacity(0.75))
            }

            // Input Row: Voice Mic with live pulsing ring + Prompt Field + Send
            HStack(spacing: 5) {
                Button(action: { ai.toggleVoiceListening() }) {
                    ZStack {
                        if ai.isListening {
                            Circle()
                                .fill(Color.pink.opacity(0.35 + Double(ai.voiceLevel) * 0.45))
                                .frame(width: 24 + ai.voiceLevel * 7, height: 24 + ai.voiceLevel * 7)
                        } else if ai.isSpeaking {
                            Circle()
                                .stroke(Color.cyan.opacity(0.75), lineWidth: 1.5)
                                .frame(width: 26, height: 26)
                        }
                        Circle()
                            .fill(ai.isListening ? Color.pink : (ai.isSpeaking ? Color.cyan.opacity(0.35) : Color.white.opacity(0.14)))
                            .frame(width: 24, height: 24)
                        Image(systemName: ai.isListening ? "waveform" : (ai.isSpeaking ? "speaker.wave.2.fill" : "mic.fill"))
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white)
                    }
                    .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .help(tr("Bấm để nói (bấm lúc AI đang nói để ngắt lời ngay)", "Click to speak (interrupts AI if speaking)"))

                TextField(
                    ai.isListening
                        ? tr("Đang lắng nghe giọng nói...", "Listening...")
                        : tr("Nói chuyện, hỏi thời tiết, pin máy, hoặc 'đây là gì?'...", "Chat, ask weather, Mac status, or 'what is this?'..."),
                    text: $ai.promptText
                )
                .textFieldStyle(.plain)
                .font(.system(size: 11))
                .foregroundColor(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(0.12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(ai.isListening ? Color.pink.opacity(0.8) : theme.accentColor.opacity(0.35), lineWidth: 0.9)
                        )
                )
                .onSubmit { ai.submitCurrentPrompt() }

                Button(action: { ai.submitCurrentPrompt() }) {
                    Image(systemName: ai.isThinking ? "hourglass" : "arrow.up.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(LinearGradient(colors: [theme.accentColor, theme.secondaryGlow], startPoint: .top, endPoint: .bottom))
                }
                .buttonStyle(.plain)
                .disabled(ai.isThinking)
            }

            // Context Attach Row (Screen Vision / Region / Active Browser Tab / Selection-Clipboard)
            HStack(spacing: 4) {
                aiChip(icon: "eye.fill", title: tr("Nhìn màn hình", "See Screen"), tint: .cyan) {
                    ai.attachCurrentScreen(interactiveRegion: false)
                }
                aiChip(icon: "crop", title: tr("Chọn vùng", "Area"), tint: .purple) {
                    ai.attachCurrentScreen(interactiveRegion: true)
                }
                aiChip(icon: "safari.fill", title: tr("Tóm tắt Web", "Web Page"), tint: .blue) {
                    ai.attachActiveBrowserPageAndSummarize()
                }
                aiChip(icon: "doc.on.clipboard", title: "Clipboard", tint: .green) {
                    ai.attachSelectionOrClipboard()
                }
            }

            // Attached context badge
            if let ctx = ai.attachedContextLabel {
                HStack(spacing: 5) {
                    if let thumb = ai.attachedScreenPreview {
                        Image(nsImage: thumb)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 24, height: 15)
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                    }
                    Text(ctx)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(.cyan)
                        .lineLimit(1)
                    Spacer()
                    Button("×") {
                        ai.clearAttachments()
                        DynamicIslandManager.shared.updateWindowGeometryPublic(animated: true)
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.white.opacity(0.7))
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.cyan.opacity(0.14)))
            }

            // Quick Practical Starters (when idle/empty) OR 5 Writing Tools
            if ai.messages.isEmpty && !ai.isThinking && ai.attachedContextLabel == nil {
                HStack(spacing: 3.5) {
                    quickAskChip(icon: "cloud.sun.fill", title: tr("Thời tiết", "Weather"), query: "Thời tiết hôm nay thế nào?")
                    quickAskChip(icon: "newspaper.fill", title: tr("Tin tức", "News"), query: "Hôm nay có tin gì mới?")
                    quickAskChip(icon: "battery.75percent", title: tr("Pin & Máy", "Mac"), query: "Pin máy còn bao nhiêu?")
                    quickAskChip(icon: "calendar", title: tr("Lịch & Âm", "Today"), query: "Hôm nay ngày mấy âm lịch?")
                }
            } else {
                HStack(spacing: 3.5) {
                    ForEach(SkyAIWritingPreset.allCases) { preset in
                        Button(action: { ai.runWritingPreset(preset) }) {
                            HStack(spacing: 2.5) {
                                Image(systemName: preset.icon).font(.system(size: 8.5))
                                Text(preset.label).font(.system(size: 9, weight: .semibold)).lineLimit(1)
                            }
                            .foregroundColor(.white.opacity(0.90))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 3.5)
                            .background(RoundedRectangle(cornerRadius: 6.5, style: .continuous).fill(Color.white.opacity(0.10)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Action feedback / status strip
            if let feedback = ai.actionFeedback {
                Text(feedback)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundColor(.green)
                    .lineLimit(2)
            }

            // Multi-turn Chat Thread + Live Thinking Indicator
            if !ai.messages.isEmpty || ai.isThinking {
                VStack(alignment: .leading, spacing: 5) {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: true) {
                            LazyVStack(alignment: .leading, spacing: 5) {
                                ForEach(ai.messages.suffix(8)) { msg in
                                    chatBubble(for: msg)
                                        .id(msg.id)
                                }
                                if ai.isThinking {
                                    HStack(spacing: 6) {
                                        ProgressView().controlSize(.mini).colorScheme(.dark)
                                        Text(tr("SkyAI đang suy nghĩ...", "SkyAI is thinking..."))
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundColor(.white.opacity(0.85))
                                    }
                                    .padding(.vertical, 2)
                                    .id("thinking_row")
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 118)
                        .onChange(of: ai.messages.count) { _, _ in
                            if let lastId = ai.messages.last?.id {
                                withAnimation(.easeOut(duration: 0.18)) {
                                    proxy.scrollTo(lastId, anchor: .bottom)
                                }
                            }
                        }
                        .onChange(of: ai.isThinking) { _, thinking in
                            if thinking {
                                proxy.scrollTo("thinking_row", anchor: .bottom)
                            }
                        }
                    }

                    // Clickable Web / Wikipedia Sources
                    if !ai.lastSources.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 4) {
                                ForEach(ai.lastSources) { src in
                                    Button(action: {
                                        if let url = URL(string: src.urlString) {
                                            NSWorkspace.shared.open(url)
                                        }
                                    }) {
                                        HStack(spacing: 2.5) {
                                            Image(systemName: "link")
                                                .font(.system(size: 7.5))
                                            Text(src.title)
                                                .font(.system(size: 8.5, weight: .medium))
                                                .lineLimit(1)
                                        }
                                        .foregroundColor(.cyan)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Color.cyan.opacity(0.14)))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    if !ai.lastResponse.isEmpty && !ai.isThinking {
                        HStack(spacing: 5) {
                            aiSmallBtn(icon: "sparkles", title: tr("Dán thay thế", "Replace"), highlight: true) {
                                ai.replaceSelectionWithLastResponse()
                            }
                            aiSmallBtn(icon: "doc.on.doc", title: tr("Chép", "Copy")) {
                                ai.copyLastResponse()
                            }
                            aiSmallBtn(
                                icon: ai.isSpeaking ? "stop.fill" : "speaker.wave.2.fill",
                                title: ai.isSpeaking ? tr("Dừng đọc", "Stop") : tr("Đọc", "Speak")
                            ) {
                                ai.toggleSpeakLastResponse()
                            }
                            Spacer()
                            aiSmallBtn(icon: "trash", title: tr("Xoá", "Clear")) {
                                ai.clearSession()
                                DynamicIslandManager.shared.updateWindowGeometryPublic(animated: true)
                                DynamicIslandManager.shared.scheduleAutoCollapseSkyAIIfIdle(delay: 6.0)
                            }
                        }
                    }
                }
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.black.opacity(0.28))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(theme.accentColor.opacity(0.32), lineWidth: 0.7))
                )
            }

            // Zero-key 1-click Free Gemini Key + Web Handoff Buttons
            if ai.needsApiKeyHint {
                HStack(spacing: 4) {
                    aiSmallBtn(icon: "key.fill", title: tr("Lấy Gemini Key Free", "Free Gemini Key"), highlight: true) {
                        ai.openFreeGeminiKeyPage()
                    }
                    aiSmallBtn(icon: "safari", title: "ChatGPT Web") {
                        ai.openInWebChatGPT()
                    }
                    aiSmallBtn(icon: "safari", title: "Gemini Web") {
                        ai.openInWebGemini()
                    }
                }
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.16, green: 0.08, blue: 0.28).opacity(0.55), Color(red: 0.06, green: 0.14, blue: 0.26).opacity(0.55)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(LinearGradient(colors: [.pink.opacity(0.55), theme.accentColor.opacity(0.55), .cyan.opacity(0.45)], startPoint: .leading, endPoint: .trailing), lineWidth: 1.0)
                )
        )
    }

    @ViewBuilder
    private func chatBubble(for msg: SkyAIChatMessage) -> some View {
        if msg.role == .user {
            HStack {
                Spacer(minLength: 28)
                Text(msg.text)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(theme.accentColor.opacity(0.28))
                    )
                    .textSelection(.enabled)
            }
        } else {
            VStack(alignment: .leading, spacing: 2) {
                if let badge = msg.badge, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 8, weight: .semibold, design: .monospaced))
                        .foregroundColor(.cyan.opacity(0.85))
                }
                Text(msg.text)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundColor(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.07))
            )
        }
    }

    private func quickAskChip(icon: String, title: String, query: String) -> some View {
        Button(action: {
            ai.promptText = query
            ai.submitCurrentPrompt(fromVoice: ai.voiceConversationMode)
        }) {
            HStack(spacing: 2.5) {
                Image(systemName: icon).font(.system(size: 8.5)).foregroundColor(.cyan)
                Text(title).font(.system(size: 9, weight: .semibold)).foregroundColor(.white.opacity(0.92)).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 3.5)
            .background(RoundedRectangle(cornerRadius: 6.5, style: .continuous).fill(Color.white.opacity(0.10)))
        }
        .buttonStyle(.plain)
    }

    private func aiChip(icon: String, title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 8.5)).foregroundColor(tint)
                Text(title).font(.system(size: 9, weight: .semibold)).foregroundColor(.white.opacity(0.92)).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 3.5)
            .background(RoundedRectangle(cornerRadius: 6.5, style: .continuous).fill(tint.opacity(0.16)))
        }
        .buttonStyle(.plain)
    }

    private func aiSmallBtn(icon: String, title: String, highlight: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 8.5))
                Text(title).font(.system(size: 9, weight: .semibold)).lineLimit(1)
            }
            .foregroundColor(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(
                Capsule().fill(
                    highlight
                        ? AnyShapeStyle(LinearGradient(colors: [theme.accentColor, theme.secondaryGlow], startPoint: .leading, endPoint: .trailing))
                        : AnyShapeStyle(Color.white.opacity(0.14))
                )
            )
        }
        .buttonStyle(.plain)
    }
}
