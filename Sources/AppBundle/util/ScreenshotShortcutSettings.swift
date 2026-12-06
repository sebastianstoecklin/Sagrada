import CoreGraphics
import Foundation

enum ScreenshotShortcutSettings {
    private static let domain = "com.apple.symbolichotkeys"
    private static let key = "AppleSymbolicHotKeys"

    static func read() -> [String: Any] {
        _ = CFPreferencesAppSynchronize(domain as CFString)
        return CFPreferencesCopyAppValue(key as CFString, domain as CFString) as? [String: Any] ?? [:]
    }

    static func controlShiftEntries() -> [String: [String: Any]] {
        let modifiers = Int(CGEventFlags([.maskControl, .maskShift]).rawValue)
        return ["28": (51, 20), "30": (52, 21), "184": (53, 23)].mapValues { character, keyCode in
            ["enabled": true, "value": ["type": "standard", "parameters": [character, keyCode, modifiers]]]
        }
    }

    // Returns a message if the changes were saved but could not be activated immediately.
    static func applyControlShift() throws -> String? {
        let previous = read()
        let entries = controlShiftEntries()
        if entries.allSatisfy({ (previous[$0.key] as? NSDictionary)?.isEqual(to: $0.value) == true }) { return nil }

        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let backups = support.appending(path: "Sagrada/Screenshot Shortcut Backups", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        let backup = backups.appending(component: "symbolichotkeys-\(UUID().uuidString).plist")
        let data = try PropertyListSerialization.data(fromPropertyList: [key: previous], format: .xml, options: 0)
        try data.write(to: backup, options: .atomic)

        var updated = previous
        for (id, entry) in entries { updated[id] = entry }
        CFPreferencesSetAppValue(key as CFString, updated as CFDictionary, domain as CFString)
        guard CFPreferencesAppSynchronize(domain as CFString) else {
            throw CocoaError(.fileWriteUnknown)
        }

        let activation = Process()
        activation.executableURL = URL(filePath: "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings")
        activation.arguments = ["-u"]
        do {
            try activation.run()
            activation.waitUntilExit()
            if activation.terminationStatus == 0 { return nil }
        } catch { /* The preference was already saved. */ }
        return "Shortcuts saved. Log out and back in to activate them."
    }
}
