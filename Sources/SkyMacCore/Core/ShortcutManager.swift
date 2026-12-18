import AppKit
import Carbon
import Combine

public struct ShortcutBinding: Codable, Equatable, Hashable, Sendable {
    public let keyCode: UInt16
    public let modifiers: UInt64

    public static let modifierMask: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]

    public init(_ keyCode: UInt16, _ flags: CGEventFlags) {
        self.keyCode = keyCode == 131 ? 118 : keyCode // Normalize F4 variant
        self.modifiers = flags.intersection(Self.modifierMask).rawValue
    }

    public var flags: CGEventFlags { CGEventFlags(rawValue: modifiers) }
    public var holdFlags: CGEventFlags { flags.subtracting(.maskShift) }

    public var title: String {
        let prefix = [
            (CGEventFlags.maskControl, "⌃"),
            (.maskAlternate, "⌥"),
            (.maskShift, "⇧"),
            (.maskCommand, "⌘")
        ]
        .filter { flags.contains($0.0) }
        .map { $0.1 }
        .joined()
        return prefix + Self.keyName(keyCode)
    }

    public static let functionKeys: [UInt16: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"
    ]

    public static func keyName(_ code: UInt16) -> String {
        let special: [UInt16: String] = [
            36: "↩", 48: "Tab", 49: "Space", 51: "⌫", 53: "Esc",
            76: "Num ↩", 117: "⌦", 123: "←", 124: "→", 125: "↓", 126: "↑"
        ]
        if let name = special[code] ?? functionKeys[code] { return name }

        if let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
           let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) {
            let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue()
            let layout = UnsafeRawPointer(CFDataGetBytePtr(data)).assumingMemoryBound(to: UCKeyboardLayout.self)
            var dead: UInt32 = 0
            var length = 0
            var chars = [UniChar](repeating: 0, count: 4)
            if UCKeyTranslate(
                layout, code, UInt16(kUCKeyActionDisplay), 0,
                UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit),
                &dead, 4, &length, &chars
            ) == noErr, length > 0 {
                let label = String(utf16CodeUnits: chars, count: length).uppercased()
                return (65...92).contains(code) ? "Num " + label : label
            }
        }
        return "Key \(code)"
    }
}

public enum ShortcutAction: String, CaseIterable, Codable, Identifiable, Sendable {
    case clipboard, switchWindows, screenshot, pinScreenshot, ocrCapture, ocrTranslate, colorPicker, screenRecord
    case cameraRawSaveXMP
    case dropShelf, micMute, mouseBoostMenu, mouseBoostArchive, cleanKeyboard
    case toggleVietnamese, menuBarHider, restorePrimaryDisplay
    case leftHalf, rightHalf, topHalf, bottomHalf, maximize, center, restoreWindow
    case topLeft, topRight, bottomLeft, bottomRight
    case nextDisplay, previousDisplay

    public var id: String { rawValue }

    @MainActor
    public var title: String {
        switch self {
        case .clipboard: return tr("Mở Clipboard", "Open Clipboard")
        case .switchWindows: return tr("Chuyển cửa sổ", "Switch Windows")
        case .screenshot: return tr("Chụp & Chú thích", "Annotate Screenshot")
        case .pinScreenshot: return tr("Chụp & Ghim nổi màn hình", "Pin Screenshot Overlay")
        case .ocrCapture: return tr("Bóc chữ màn hình (OCR Việt/Anh)", "Screen OCR (VI/EN)")
        case .ocrTranslate: return tr("Quét ảnh & Dịch sang Tiếng Việt", "OCR & Translate")
        case .colorPicker: return tr("Chấm mã màu màn hình (#HEX)", "Pixel Color Picker (#HEX)")
        case .screenRecord: return tr("Quay màn hình .MP4", "Record Screen .MP4")
        case .cameraRawSaveXMP: return tr("Lưu XMP Camera Raw (không cần Done)", "Save Camera Raw XMP (No Done)")
        case .dropShelf: return tr("Mở Khay kéo-thả (Drop Shelf)", "Toggle Drop Shelf")
        case .micMute: return tr("Tắt/Bật Micro toàn cục", "Toggle Global Mic Mute")
        case .mouseBoostMenu: return tr("Menu Chuột phải Finder (MouseBoost)", "Finder MouseBoost Menu")
        case .mouseBoostArchive: return tr("Nén .zip mục đang chọn (Finder)", "Compress Selected Items (.zip)")
        case .cleanKeyboard: return tr("Khóa phím vệ sinh máy", "Keyboard Clean Lock")
        case .toggleVietnamese: return tr("Bật/Tắt Gõ Tiếng Việt", "Toggle Vietnamese Input")
        case .menuBarHider: return tr("Ẩn/Hiện Menu Bar", "Toggle Menu Bar Hider")
        case .restorePrimaryDisplay: return tr("Bật lại màn hình", "Restore Displays")
        case .leftHalf: return tr("Nửa trái", "Left Half")
        case .rightHalf: return tr("Nửa phải", "Right Half")
        case .topHalf: return tr("Nửa trên", "Top Half")
        case .bottomHalf: return tr("Nửa dưới", "Bottom Half")
        case .maximize: return tr("Phóng to", "Maximize")
        case .center: return tr("Căn giữa", "Center")
        case .restoreWindow: return tr("Khôi phục kích thước", "Restore Frame")
        case .topLeft: return tr("Góc trên trái", "Top Left")
        case .topRight: return tr("Góc trên phải", "Top Right")
        case .bottomLeft: return tr("Góc dưới trái", "Bottom Left")
        case .bottomRight: return tr("Góc dưới phải", "Bottom Right")
        case .nextDisplay: return tr("Sang màn tiếp", "Next Display")
        case .previousDisplay: return tr("Sang màn trước", "Previous Display")
        }
    }

    public var defaults: [ShortcutBinding] {
        let co: CGEventFlags = [.maskControl, .maskAlternate]
        let oc: CGEventFlags = [.maskAlternate, .maskCommand]
        let cs: CGEventFlags = [.maskControl, .maskShift]
        switch self {
        case .clipboard: return [.init(8, [.maskCommand, .maskShift])] // ⌘⇧C
        case .switchWindows: return [.init(48, .maskAlternate)] // ⌥Tab
        case .screenshot: return [.init(18, [.maskCommand, .maskShift])] // ⌘⇧1
        case .pinScreenshot: return [.init(19, [.maskCommand, .maskShift])] // ⌘⇧2
        case .ocrCapture: return [.init(31, [.maskCommand, .maskShift])] // ⌘⇧O
        case .ocrTranslate: return [.init(31, [.maskAlternate, .maskShift])] // ⌥⇧O
        case .colorPicker: return [.init(35, [.maskCommand, .maskShift])] // ⌘⇧P
        case .screenRecord: return [.init(15, [.maskCommand, .maskShift])] // ⌘⇧R
        case .cameraRawSaveXMP: return [.init(1, [.maskAlternate, .maskShift])] // ⌥⇧S
        case .dropShelf: return [.init(2, cs)] // ⌃⇧D
        case .micMute: return [.init(46, cs)] // ⌃⇧M
        case .mouseBoostMenu: return [.init(3, cs)] // ⌃⇧F
        case .mouseBoostArchive: return [.init(6, cs)] // ⌃⇧Z
        case .cleanKeyboard: return [.init(37, [.maskControl, .maskAlternate, .maskCommand])] // ⌃⌥⌘L
        case .toggleVietnamese: return [.init(49, .maskControl)] // ⌃Space
        case .menuBarHider: return [.init(11, oc)] // ⌥⌘B
        case .restorePrimaryDisplay: return [.init(18, [.maskControl, .maskAlternate, .maskCommand])] // ⌃⌥⌘1
        case .leftHalf: return [.init(123, co)]
        case .rightHalf: return [.init(124, co)]
        case .topHalf: return [.init(126, co)]
        case .bottomHalf: return [.init(125, co)]
        case .maximize: return [36, 76].map { .init($0, co) }
        case .center: return [.init(8, co)]
        case .restoreWindow: return [.init(51, co)]
        case .topLeft: return [32, 89].map { .init($0, co) }
        case .topRight: return [34, 92].map { .init($0, co) }
        case .bottomLeft: return [38, 83].map { .init($0, co) }
        case .bottomRight: return [40, 85].map { .init($0, co) }
        case .nextDisplay: return [.init(124, oc)]
        case .previousDisplay: return [.init(123, oc)]
        }
    }
}

public struct ShortcutMatch: Equatable, Sendable {
    public let action: ShortcutAction
    public let binding: ShortcutBinding
    public let reversed: Bool
}

public struct ShortcutConfiguration: Codable, Equatable, Sendable {
    public var bindings: [ShortcutAction: [ShortcutBinding]]

    public init(bindings: [ShortcutAction: [ShortcutBinding]] = Dictionary(uniqueKeysWithValues: ShortcutAction.allCases.map { ($0, $0.defaults) })) {
        self.bindings = bindings
    }

    public func match(_ key: UInt16, flags: CGEventFlags) -> ShortcutMatch? {
        let input = ShortcutBinding(key, flags)
        for action in ShortcutAction.allCases {
            for binding in bindings[action] ?? [] {
                if input == binding {
                    return ShortcutMatch(action: action, binding: binding, reversed: false)
                }
                if action == .switchWindows && input.keyCode == binding.keyCode && input.flags == binding.flags.union(.maskShift) {
                    return ShortcutMatch(action: action, binding: binding, reversed: true)
                }
            }
        }
        return nil
    }

    public func conflict(for candidate: ShortcutBinding, action: ShortcutAction, replacing index: Int?) -> ShortcutAction? {
        let candidates = action == .switchWindows
            ? [candidate, ShortcutBinding(candidate.keyCode, candidate.flags.union(.maskShift))]
            : [candidate]
        for other in ShortcutAction.allCases {
            for (offset, existing) in (bindings[other] ?? []).enumerated() {
                if other == action && offset == index { continue }
                let occupied = other == .switchWindows
                    ? [existing, ShortcutBinding(existing.keyCode, existing.flags.union(.maskShift))]
                    : [existing]
                if candidates.contains(where: occupied.contains) {
                    return other
                }
            }
        }
        return nil
    }

    @MainActor
    public static func invalidReason(_ binding: ShortcutBinding, action: ShortcutAction) -> String? {
        let modifierOnlyKeys: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]
        if binding.keyCode > 126 || modifierOnlyKeys.contains(binding.keyCode) {
            return tr("Chọn một phím cùng tổ hợp bổ trợ.", "Choose a key with modifier flags.")
        }
        let hasModifier = !binding.flags.isEmpty
        if !hasModifier && ShortcutBinding.functionKeys[binding.keyCode] == nil {
            return tr("Phải có ít nhất một phím bổ trợ (⌘, ⌥, ⌃, ⇧).", "At least one modifier (⌘, ⌥, ⌃, ⇧) is required.")
        }
        if action == .switchWindows {
            if binding.flags.contains(.maskShift) || binding.flags.isEmpty {
                return tr("Phím chuyển cửa sổ cần ⌘/⌥/⌃ (không dùng ⇧).", "Window switcher needs ⌘/⌥/⌃ without ⇧.")
            }
        }
        return nil
    }
}

@MainActor
public final class ShortcutManager: ObservableObject {
    public static let shared = ShortcutManager()
    public static let preferencesKey = "skymac_shortcuts_v1"

    @Published public private(set) var configuration: ShortcutConfiguration
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.preferencesKey),
           var decoded = try? JSONDecoder().decode(ShortcutConfiguration.self, from: data) {
            for action in ShortcutAction.allCases where decoded.bindings[action] == nil {
                let nonConflicting = action.defaults.filter { decoded.conflict(for: $0, action: action, replacing: nil) == nil }
                decoded.bindings[action] = nonConflicting
            }
            self.configuration = decoded
        } else {
            self.configuration = ShortcutConfiguration()
        }
    }

    @discardableResult
    public func set(_ binding: ShortcutBinding, action: ShortcutAction, index: Int? = 0) -> String? {
        if let invalid = ShortcutConfiguration.invalidReason(binding, action: action) {
            return invalid
        }
        if let conflictAction = configuration.conflict(for: binding, action: action, replacing: index) {
            return tr("Trùng với phím tắt: ", "Conflicts with: ") + conflictAction.title
        }
        var list = configuration.bindings[action] ?? []
        if let index, index >= 0, index < list.count {
            list[index] = binding
        } else {
            list.append(binding)
        }
        configuration.bindings[action] = list
        save()
        return nil
    }

    public func disable(_ action: ShortcutAction) {
        configuration.bindings[action] = []
        save()
    }

    public func restore(_ action: ShortcutAction) -> String? {
        for binding in action.defaults {
            if let conflictAction = configuration.conflict(for: binding, action: action, replacing: nil) {
                return tr("Không thể khôi phục vì trùng với: ", "Cannot restore, conflicts with: ") + conflictAction.title
            }
        }
        configuration.bindings[action] = action.defaults
        save()
        return nil
    }

    public func restoreAll() {
        configuration = ShortcutConfiguration()
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(configuration) {
            defaults.set(data, forKey: Self.preferencesKey)
        }
    }
}
