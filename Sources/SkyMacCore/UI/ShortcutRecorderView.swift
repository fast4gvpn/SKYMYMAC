import SwiftUI
import AppKit

public struct ShortcutRecorderSheet: View {
    public let action: ShortcutAction
    public let index: Int
    @ObservedObject public var manager: ShortcutManager
    @Environment(\.dismiss) private var dismiss

    @State private var candidate: ShortcutBinding?
    @State private var errorMessage: String?
    @State private var monitor: Any?

    public init(action: ShortcutAction, index: Int = 0, manager: ShortcutManager) {
        self.action = action
        self.index = index
        self.manager = manager
    }

    public var body: some View {
        VStack(spacing: 14) {
            Text(tr("Đặt phím tắt cho", "Set shortcut for") + " \"\(action.title)\"")
                .font(.system(size: FS.subhead, weight: .semibold))

            ZStack {
                RoundedRectangle(cornerRadius: Rad.md, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: Rad.md, style: .continuous)
                            .stroke(errorMessage != nil ? Tone.bad : Tone.accent.opacity(0.6), lineWidth: 1.5)
                    )
                Text(candidate?.title ?? tr("Nhấn tổ hợp phím mới...", "Press new key combination..."))
                    .font(.system(size: FS.value, weight: .semibold, design: .monospaced))
                    .foregroundColor(candidate == nil ? Tone.muted : .primary)
            }
            .frame(height: 54)

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: FS.caption))
                    .foregroundColor(Tone.bad)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 8) {
                Button(tr("Tắt phím tắt", "Disable")) {
                    manager.disable(action)
                    dismiss()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(tr("Mặc định", "Default")) {
                    _ = manager.restore(action)
                    dismiss()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button(tr("Huỷ", "Cancel")) {
                    dismiss()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(tr("Lưu", "Save")) {
                    guard let candidate else { return }
                    if let err = manager.set(candidate, action: action, index: index) {
                        errorMessage = err
                    } else {
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(candidate == nil || errorMessage != nil)
            }
        }
        .padding(16)
        .frame(width: 340)
        .onAppear {
            ClipboardManager.shared.setHotKeyRecordingPaused(true)
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                if event.keyCode == 53 { // Esc cancels
                    dismiss()
                    return nil
                }
                let cgFlags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
                let binding = ShortcutBinding(event.keyCode, cgFlags)
                candidate = binding
                if let invalid = ShortcutConfiguration.invalidReason(binding, action: action) {
                    errorMessage = invalid
                } else if let conflict = manager.configuration.conflict(for: binding, action: action, replacing: index) {
                    errorMessage = tr("Trùng với: ", "Conflicts with: ") + conflict.title
                } else {
                    errorMessage = nil
                }
                return nil
            }
        }
        .onDisappear {
            ClipboardManager.shared.setHotKeyRecordingPaused(false)
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }
    }
}
