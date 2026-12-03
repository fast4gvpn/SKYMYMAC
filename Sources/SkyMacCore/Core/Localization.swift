import SwiftUI
import AppKit
import Combine

public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case vi = "vi"
    case en = "en"

    public var id: String { rawValue }
    public var code: String { rawValue }

    public var displayName: String {
        switch self {
        case .vi: return "Tiếng Việt"
        case .en: return "English"
        }
    }
}

@MainActor
public final class LanguageManager: ObservableObject {
    public static let shared = LanguageManager()

    private let storageKey = "skymac_app_language"

    @Published public var currentLanguage: AppLanguage {
        didSet {
            UserDefaults.standard.set(currentLanguage.rawValue, forKey: storageKey)
        }
    }

    public init(defaults: UserDefaults = .standard) {
        if let saved = defaults.string(forKey: storageKey),
           let lang = AppLanguage(rawValue: saved) {
            self.currentLanguage = lang
        } else {
            self.currentLanguage = .vi
        }
    }

    public var nextLanguage: AppLanguage {
        currentLanguage == .vi ? .en : .vi
    }

    public func toggleLanguage() {
        currentLanguage = nextLanguage
    }
}

@MainActor
@inline(__always)
public func tr(_ vi: String, _ en: String) -> String {
    LanguageManager.shared.currentLanguage == .en ? en : vi
}
