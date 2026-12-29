@testable import AppBundle
import Common
import XCTest

final class AxWindowKindTest: XCTestCase {
    func testModalStandardWindowFloatsEvenForChrome() {
        let window: [String: Json] = [
            "AXRole": .string(kAXWindowRole),
            "AXSubrole": .string(kAXStandardWindowSubrole),
            "AXModal": .bool(true),
            "AXFullScreenButton": .dict(["AXEnabled": .bool(true)]),
        ]
        assertEquals(window.getWindowType(axApp: [:], .chrome, .regular, .normalWindow), .dialog)
    }

    func testNonModalStandardWindowStillTiles() {
        for modal in [nil, Json.bool(false)] {
            var window: [String: Json] = [
                "AXRole": .string(kAXWindowRole),
                "AXSubrole": .string(kAXStandardWindowSubrole),
                "AXFullScreenButton": .dict(["AXEnabled": .bool(true)]),
            ]
            window["AXModal"] = modal
            assertEquals(window.getWindowType(axApp: [:], .chrome, .regular, .normalWindow), .window)
        }
    }

    func testAttachedSheetIsNotManaged() {
        let sheet: [String: Json] = [
            "AXRole": .string(kAXSheetRole),
            "AXSubrole": .string(kAXStandardWindowSubrole),
            "AXModal": .bool(true),
        ]
        assertEquals(sheet.getWindowType(axApp: [:], nil, .regular, .normalWindow), .popup)
    }

    func test() throws {
        try checkAxDumpsRecursive(projectRoot.appending(path: "./axdumps"))
    }
}

func checkAxDumpsRecursive(_ dir: URL) throws {
    for file in try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
        if file.isDirectory {
            try checkAxDumpsRecursive(file)
            continue
        }
        if file.pathExtension == "md" { continue }

        let rawJson = try JSONSerialization.jsonObject(with: Data.init(contentsOf: file), options: [.json5Allowed]) as! [String: Any]
        let json = Json.newOrDieRecursive(rawJson).asDictOrDie
        let app = json["Aero.AXApp"]!.asDictOrDie
        let appBundleId = (rawJson["Aero.App.appBundleId"] as? String).flatMap { KnownBundleId.init(rawValue: $0) }
        let windowLevel = json["Aero.windowLevel"].map { MacOsWindowLevel.fromJson($0) ?? dieT() }
        let activationPolicy: NSApplication.ActivationPolicy = .from(string: rawJson["Aero.App.nsApp.activationPolicy"] as! String)
        // Preserve the original upstream captures. Identified browser PiP
        // panels are now floating rather than unmanaged auxiliary windows.
        let expected = file.lastPathComponent.hasSuffix("_pip.json5") ? AxUiElementWindowType.dialog :
            AxUiElementWindowType(rawValue: rawJson["Aero.AxUiElementWindowType"] as? String ?? dieT())
        assertEquals(
            json.assessWindow(axApp: app, bundleID: rawJson["Aero.App.appBundleId"] as? String,
                              policy: activationPolicy, level: windowLevel, resizable: nil).automatic.behavior.type,
            expected,
            additionalMsg: "\(file.path()):0:0: AxUiElementWindowType doesn't match",
        )
        assertEquals(
            json.isDialogHeuristic(appBundleId, windowLevel),
            rawJson["Aero.AxUiElementWindowType_isDialogHeuristic"] as? Bool ?? dieT(),
            additionalMsg: "\(file.path()):0:0: AxUiElementWindowType_isDialogHeuristic doesn't match",
        )
    }
}

extension [String: Json]: AxUiElementMock {
    public func get<Attr>(_ attr: Attr) -> Attr.T? where Attr: ReadableAttr {
        guard let value = self[attr.key] else {
            return isSynthetic ? dieT("\(self) doesn't contain \(attr.key)") : nil
        }
        if let value = value.rawValue {
            return attr.getter(value as AnyObject)
                ?? dieT("Value \(value) (of type \(Swift.type(of: value))) isn't convertible to \(attr.key)")
        } else {
            return nil
        }
    }

    private var isSynthetic: Bool { self[kAXAeroSynthetic] != nil }

    public func containingWindowId() -> CGWindowID? { _containingWindowId() }

    private func _containingWindowId() -> CGWindowID {
        let windowId = self["Aero.axWindowId"]?.asInt64OrNil ?? dieT()
        return UInt32.init(exactly: windowId).orDie()
    }
}

extension NSApplication.ActivationPolicy {
    static func from(string: String) -> NSApplication.ActivationPolicy {
        switch string {
            case "regular": .regular
            case "accessory": .accessory
            case "prohibited": .prohibited
            default: dieT("Unknown ActivationPolicy \(string)")
        }
    }
}

extension URL {
    var isDirectory: Bool {
        (try? resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
    }
}
