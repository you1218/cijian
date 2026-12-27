import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case simplifiedChinese = "zh-Hans"
    case english = "en"

    var id: String { rawValue }

    var locale: Locale { Locale(identifier: rawValue) }

    var nativeName: String {
        switch self {
        case .simplifiedChinese: return "简体中文"
        case .english: return "English"
        }
    }
}

@MainActor
final class LanguageStore: ObservableObject {
    static let shared = LanguageStore()
    private static let key = "appLanguage"

    @Published private(set) var language: AppLanguage
    nonisolated(unsafe) static var current: AppLanguage = load()

    init() {
        language = Self.current
    }

    func select(_ language: AppLanguage) {
        guard self.language != language else { return }
        self.language = language
        Self.current = language
        UserDefaults.standard.set(language.rawValue, forKey: Self.key)
    }

    nonisolated private static func load() -> AppLanguage {
        if let raw = UserDefaults.standard.string(forKey: key), let language = AppLanguage(rawValue: raw) {
            return language
        }
        let preferred = Locale.preferredLanguages.first ?? ""
        return preferred.hasPrefix("zh") ? .simplifiedChinese : .english
    }
}

enum L10n {
    static func t(_ chinese: String, _ english: String) -> String {
        LanguageStore.current == .english ? english : chinese
    }

    static var locale: Locale { LanguageStore.current.locale }

    static func cards(_ count: Int) -> String {
        t("\(count) 张", count == 1 ? "1 card" : "\(count) cards")
    }

    static func reviews(_ count: Int) -> String {
        t("\(count) 次", count == 1 ? "1 review" : "\(count) reviews")
    }

    static func days(_ count: Int) -> String {
        t("\(count) 天", count == 1 ? "1 day" : "\(count) days")
    }
}
