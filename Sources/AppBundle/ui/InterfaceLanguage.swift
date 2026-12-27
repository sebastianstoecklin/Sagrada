import SwiftUI

/// This preference only affects Sagrada's UI. In particular it must never change
/// Locale.preferredLanguages, which also supplies the system dictation language.
enum InterfaceLanguage: String, CaseIterable, Sendable {
    case system, de, en, fr, es

    var displayName: String {
        switch self {
            case .system: "System language"
            case .de: "Deutsch"
            case .en: "English"
            case .fr: "Français"
            case .es: "Español"
        }
    }

    var locale: Locale { self == .system ? .autoupdatingCurrent : Locale(identifier: rawValue) }

    func bundle(in root: Bundle = .main) -> Bundle {
        guard self != .system, let url = root.url(forResource: rawValue, withExtension: "lproj"),
              let localized = Bundle(url: url) else { return root }
        return localized
    }
}

@MainActor final class InterfaceStrings: ObservableObject {
    static let shared = InterfaceStrings()
    @Published private(set) var language = InterfaceLanguage.system
    private var bundle = Bundle.main

    func apply(_ value: InterfaceLanguage) {
        guard value != language else { return }
        bundle = value.bundle()
        language = value
    }

    static func text(_ key: String) -> String {
        shared.bundle.localizedString(forKey: key, value: key, table: nil)
    }
}

private struct InterfaceLocale: ViewModifier {
    @ObservedObject private var strings = InterfaceStrings.shared
    func body(content: Content) -> some View {
        content.environment(\.locale, strings.language.locale)
    }
}

extension View {
    func sagradaLocale() -> some View { modifier(InterfaceLocale()) }
}
