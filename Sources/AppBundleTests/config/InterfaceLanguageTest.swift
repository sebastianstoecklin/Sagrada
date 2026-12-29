@testable import AppBundle
import Foundation
import XCTest

@MainActor final class InterfaceLanguageTest: XCTestCase {
    func testLanguageIsIndependentOfSpeechAndRoundTrips() {
        let source = "config-version = 2\n[dictation]\nlanguage = 'de-DE'\n"
        XCTAssertEqual(parseConfig(source).config.desktop.interfaceLanguage, .system)
        for language in InterfaceLanguage.allCases {
            let updated = SettingsDocument(source).edited("desktop", "interface-language", SettingsDocument.quoted(language.rawValue))
            let result = parseConfig(updated)
            XCTAssertTrue(result.errors.isEmpty)
            XCTAssertEqual(result.config.desktop.interfaceLanguage, language)
            XCTAssertEqual(result.config.dictation.language, "de-DE")
        }
        XCTAssertFalse(parseConfig(source + "[desktop]\ninterface-language = 'invalid'").errors.isEmpty)
    }

    func testScreenshotOptionsInEveryLanguage() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("resources")
        let bundle = try XCTUnwrap(Bundle(url: root))
        XCTAssertEqual(InterfaceLanguage.system.bundle(in: bundle), bundle)
        let german = InterfaceLanguage.de.bundle(in: bundle)
        XCTAssertEqual(german.localizedString(forKey: SettingsPage.shortcuts.rawValue, value: nil, table: nil), "Tastaturbedienung")
        XCTAssertEqual(DesktopHelpers.CaffeinateMode.allCases.map {
            german.localizedString(forKey: $0.rawValue, value: nil, table: nil)
        }, ["Aus", "System", "System & Display"])
        let titles: [InterfaceLanguage: String] = [.de: "Gesamter Bildschirm", .en: "Entire screen", .fr: "Écran entier", .es: "Pantalla completa"]
        for (language, title) in titles {
            let selected = language.bundle(in: bundle)
            XCTAssertEqual(selected.localizedString(forKey: Screenshots.Capture.screen.rawValue, value: nil, table: nil), title)
            if language == .en { continue }
            for key in Screenshots.Capture.allCases.map(\.rawValue) + [Screenshots.remapTitle, "Interface language", "Change macOS shortcuts", "Change system-wide screenshot shortcuts?"] {
                XCTAssertNotEqual(selected.localizedString(forKey: key, value: nil, table: nil), key, "\(language): \(key)")
            }
        }
    }
}
