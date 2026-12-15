import SwiftUI
import AppKit

/// Compact, Siri-glow multimodal SkyAI popup embedded inside SkyIsland:
/// Voice recognition + Screen Vision + Browser Summary + 5 Writing Tools + Replace Selection.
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
                Text("SkyAI Copilot")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(.white)
                Text(ai.hasConfiguredAI ? ai.provider.rawValue.uppercased() : "Offline")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundColor(ai.hasConfiguredAI ? theme.accentColor : .orange)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
                Spacer()
                if !ai.lastResponse.isEmpty || !ai.promptText.isEmpty || ai.attachedContextLabel != nil {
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
                Button("×") { onClose() }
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
                        }
                        Circle()
                            .fill(ai.isListening ? Color.pink : Color.white.opacity(0.14))
                            .frame(width: 24, height: 24)
                        Image(systemName: ai.isListening ? "waveform" : "mic.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white)
                    }
                    .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .help(tr("Bấm để nói Tiếng Việt/Anh (dừng nói tự gửi)", "Click to speak (auto-submits on pause)"))

                TextField(
                    ai.isListening
                        ? tr("Đang lắng nghe giọng nói...", "Listening...")
                        : tr("Hỏi AI, ra lệnh máy, hoặc 'đây là gì?'...", "Ask AI, run Mac commands, or 'what is this?'..."),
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

            // 5 1-Tap Writing Tools Presets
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

            // Action feedback / status strip
            if let feedback = ai.actionFeedback {
                Text(feedback)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundColor(.green)
                    .lineLimit(2)
            }

            // Thinking or AI Response Output Box
            if ai.isThinking {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini).colorScheme(.dark)
                    Text(tr("SkyAI đang phân tích & trả lời...", "SkyAI is thinking..."))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.85))
                }
                .padding(.vertical, 4)
            } else if !ai.lastResponse.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ScrollView(.vertical, showsIndicators: true) {
                        Text(ai.lastResponse)
                            .font(.system(size: 11, weight: .regular))
                            .foregroundColor(.white)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 92)

                    HStack(spacing: 5) {
                        aiSmallBtn(icon: "sparkles", title: tr("Dán thay thế", "Replace"), highlight: true) {
                            ai.replaceSelectionWithLastResponse()
                        }
                        aiSmallBtn(icon: "doc.on.doc", title: tr("Chép", "Copy")) {
                            ai.copyLastResponse()
                        }
                        aiSmallBtn(icon: ai.isSpeaking ? "stop.fill" : "speaker.wave.2.fill", title: ai.isSpeaking ? tr("Dừng", "Stop") : tr("Đọc", "Speak")) {
                            ai.toggleSpeakLastResponse()
                        }
                        Spacer()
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
