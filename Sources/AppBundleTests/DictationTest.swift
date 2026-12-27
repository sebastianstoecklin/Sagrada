@testable import AppBundle
import XCTest

final class DictationTest: XCTestCase {
    func testSegments() {
        XCTAssertEqual(Dictation.segmentText(" Hallo ", afterText: false), "Hallo")
        XCTAssertEqual(Dictation.segmentText("  Welt", afterText: true), " Welt")
        XCTAssertEqual(Dictation.segmentText(". ", afterText: true), ".")
        XCTAssertEqual(Dictation.segmentText(" \n", afterText: true), "")
    }

    func testContinuousDestinations() {
        func accepts(_ role: String, _ subrole: String? = nil, editable: Bool? = nil,
                     protected: Bool = false, secure: Bool = false, bundle: String? = nil) -> Bool {
            Dictation.acceptsText(role: role, subrole: subrole, editable: editable, protected: protected,
                                  secureInput: secure, bundleID: bundle)
        }
        XCTAssertTrue(accepts("AXTextArea"))
        XCTAssertTrue(accepts("AXTextField", "AXSearchField"))
        XCTAssertTrue(accepts("AXGroup", editable: true))
        XCTAssertTrue(accepts("AXGroup", bundle: "com.superlogical.rex"))
        XCTAssertFalse(accepts("AXGroup"))
        XCTAssertFalse(accepts("AXButton"))
        XCTAssertFalse(accepts("AXTextField", editable: false))
        XCTAssertFalse(accepts("AXTextField", "AXSecureTextField", editable: true))
        XCTAssertFalse(accepts("AXTextArea", protected: true))
        XCTAssertFalse(accepts("AXGroup", secure: true, bundle: "com.superlogical.rex"))
    }

    func testTerminalInput() {
        XCTAssertEqual(Dictation.singleLine("Grüße\nweiter\r\t\u{1B}\u{03}\u{2028}Ende"), "Grüße weiter     Ende")
    }
}
