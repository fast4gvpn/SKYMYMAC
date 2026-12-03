import Foundation
import AppKit
import SwiftUI
import Combine

/// Native macOS Pixel Color Picker Magnifier (`NSColorSampler`) -> `#HEX` & `rgb(...)` to Clipboard (`⌘⇧P`).
@MainActor
public final class ColorPickerManager: ObservableObject, SkyModule {
    public static let shared = ColorPickerManager()
    public let moduleID = "color_picker"

    @Published public private(set) var lastHexColor: String?
    @Published public private(set) var recentColors: [String]

    private let recentKey = "skymymac_recent_picked_colors"

    private init() {
        self.recentColors = UserDefaults.standard.stringArray(forKey: recentKey) ?? []
        self.lastHexColor = self.recentColors.first
    }

    public func start() {}
    public func stop() {}

    public func pickScreenColor() {
        let sampler = NSColorSampler()
        sampler.show { [weak self] selectedColor in
            Task { @MainActor [weak self] in
                guard let self, let selectedColor else { return }
                let hex = Self.hexString(from: selectedColor)
                let rgbText = Self.rgbString(from: selectedColor)

                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(hex, forType: .string)

                self.lastHexColor = hex
                self.recentColors.removeAll { $0.caseInsensitiveCompare(hex) == .orderedSame }
                self.recentColors.insert(hex, at: 0)
                if self.recentColors.count > 8 {
                    self.recentColors = Array(self.recentColors.prefix(8))
                }
                UserDefaults.standard.set(self.recentColors, forKey: self.recentKey)

                let srgb = selectedColor.usingColorSpace(.sRGB) ?? selectedColor
                let swiftColor = Color(nsColor: srgb)
                HUDToastManager.shared.show(
                    icon: "eyedropper.halffull",
                    title: tr("Đã chép mã màu \(hex)", "Copied color \(hex)"),
                    subtitle: rgbText,
                    tint: Tone.accent,
                    swatchColor: swiftColor
                )
            }
        }
    }

    public func copyHex(_ hex: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(hex, forType: .string)
        lastHexColor = hex
        HUDToastManager.shared.show(
            icon: "doc.on.doc.fill",
            title: tr("Đã chép \(hex)", "Copied \(hex)"),
            tint: Tone.good,
            swatchColor: Self.swiftUIColor(fromHex: hex)
        )
    }

    public nonisolated static func hexString(from color: NSColor) -> String {
        let srgb = color.usingColorSpace(.sRGB) ?? color.usingColorSpace(.deviceRGB) ?? color
        let r = Int((min(1.0, max(0.0, srgb.redComponent)) * 255.0).rounded())
        let g = Int((min(1.0, max(0.0, srgb.greenComponent)) * 255.0).rounded())
        let b = Int((min(1.0, max(0.0, srgb.blueComponent)) * 255.0).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    public nonisolated static func rgbString(from color: NSColor) -> String {
        let srgb = color.usingColorSpace(.sRGB) ?? color.usingColorSpace(.deviceRGB) ?? color
        let r = Int((min(1.0, max(0.0, srgb.redComponent)) * 255.0).rounded())
        let g = Int((min(1.0, max(0.0, srgb.greenComponent)) * 255.0).rounded())
        let b = Int((min(1.0, max(0.0, srgb.blueComponent)) * 255.0).rounded())
        return "rgb(\(r), \(g), \(b))"
    }

    public nonisolated static func swiftUIColor(fromHex hex: String) -> Color? {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard clean.count == 6, let val = UInt64(clean, radix: 16) else { return nil }
        return Color(
            red: Double((val >> 16) & 0xFF) / 255.0,
            green: Double((val >> 8) & 0xFF) / 255.0,
            blue: Double(val & 0xFF) / 255.0
        )
    }
}
