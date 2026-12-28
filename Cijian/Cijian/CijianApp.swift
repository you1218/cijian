import SwiftUI
import UIKit

@main
struct CijianApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var language = LanguageStore.shared
    @StateObject private var appearance = AppearanceStore.shared

    var body: some Scene {
        WindowGroup {
            Group {
                if model.isLoggedIn {
                    DeckListView()
                } else {
                    LoginView()
                }
            }
            .environmentObject(model)
            .environmentObject(language)
            .environmentObject(appearance)
            .environment(\.locale, language.language.locale)
            .preferredColorScheme(appearance.resolvedScheme)
            .background(SystemAppearanceObserver())
            .onAppear { appearance.applyToWindows() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                appearance.refreshResolvedScheme()
                model.refreshForCurrentStudyDay()
            }
            .onOpenURL { url in
                model.handleIncomingFile(url)
            }
        }
    }
}

private struct SystemAppearanceObserver: UIViewRepresentable {
    func makeUIView(context: Context) -> ObserverView {
        ObserverView()
    }

    func updateUIView(_ uiView: ObserverView, context: Context) {}

    final class ObserverView: UIView {
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (_: ObserverView, _) in
                Task { @MainActor in
                    AppearanceStore.shared.refreshResolvedScheme()
                }
            }
        }

        required init?(coder: NSCoder) {
            nil
        }

        private var timer: Timer?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            timer?.invalidate()
            guard window != nil else { return }
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                Task { @MainActor in
                    AppearanceStore.shared.refreshResolvedScheme()
                }
            }
        }

        deinit {
            timer?.invalidate()
        }
    }
}
