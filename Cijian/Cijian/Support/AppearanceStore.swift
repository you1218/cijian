import SwiftUI
import UIKit

enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return L10n.t("跟随系统", "System")
        case .light: return L10n.t("浅色", "Light")
        case .dark: return L10n.t("深色", "Dark")
        }
    }

    var symbolName: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }

    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }
}

@MainActor
final class AppearanceStore: ObservableObject {
    static let shared = AppearanceStore()
    private static let key = "appAppearance"

    @Published private(set) var appearance: AppAppearance
    @Published private(set) var resolvedScheme: ColorScheme

    init() {
        let loaded = Self.load()
        appearance = loaded
        resolvedScheme = Self.scheme(for: loaded)
    }

    func select(_ appearance: AppAppearance) {
        guard self.appearance != appearance else { return }
        self.appearance = appearance
        UserDefaults.standard.set(appearance.rawValue, forKey: Self.key)
        applyToWindows()
        refreshResolvedScheme()
    }

    func applyToWindows() {
        let style = appearance.interfaceStyle
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.overrideUserInterfaceStyle = style
            }
        }
        refreshResolvedScheme()
    }

    func refreshResolvedScheme() {
        let next = Self.scheme(for: appearance)
        if resolvedScheme != next {
            resolvedScheme = next
        }
    }

    private static func scheme(for appearance: AppAppearance) -> ColorScheme {
        switch appearance {
        case .light: return .light
        case .dark: return .dark
        case .system: return systemScheme()
        }
    }

    private static func systemScheme() -> ColorScheme {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let style = scenes.first?.screen.traitCollection.userInterfaceStyle
            ?? UITraitCollection.current.userInterfaceStyle
        return style == .dark ? .dark : .light
    }

    private static func load() -> AppAppearance {
        if let raw = UserDefaults.standard.string(forKey: key), let appearance = AppAppearance(rawValue: raw) {
            return appearance
        }
        return .system
    }
}
