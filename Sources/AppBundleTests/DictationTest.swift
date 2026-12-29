@testable import AppBundle
import AVFoundation
import XCTest

final class DictationTest: XCTestCase {
    func testSegments() {
        XCTAssertEqual(Dictation.segmentText(" Hallo ", afterText: false), "Hallo")
        XCTAssertEqual(Dictation.segmentText("  Welt", afterText: true), " Welt")
        XCTAssertEqual(Dictation.segmentText(". ", afterText: true), ".")
        XCTAssertEqual(Dictation.segmentText(" \n", afterText: true), "")
    }

    func testDictationRequiresKnownUnchangedField() {
        XCTAssertFalse(Dictation.sameField(nil as Int?, nil))
        XCTAssertFalse(Dictation.sameField(nil, 1))
        XCTAssertFalse(Dictation.sameField(1, nil))
        XCTAssertFalse(Dictation.sameField(1, 2))
        XCTAssertTrue(Dictation.sameField(1, 1))
    }

    func testDictationDestinations() {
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

    func testMicrophoneDisplayNames() {
        XCTAssertEqual(Dictation.displayName(" MacBook Pro-Mikrofon "), "MacBook Pro-Mikrofon")
        XCTAssertEqual(Dictation.displayName("MateView"), "MateView")
        XCTAssertEqual(Dictation.displayName("USB Audio CODEC"), "USB Audio CODEC")
        for value in ["", "  ", "CADefaultDeviceAggregate-123-0", "com.apple.audio.device", "AppleHDAEngineInput:1,0",
                      "0x14200000", "ABCDEF1234567890", "Input-12345678-ABCD-EF01-2345-678901234567"] {
            XCTAssertNil(Dictation.displayName(value))
        }
    }

    func testMicrophoneMeterResetsBetweenReads() throws {
        let meter = DictationMeter()
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1))
        buffer.frameLength = 1
        unsafe buffer.floatChannelData?[0][0] = -0.25
        meter.update(buffer)
        XCTAssertEqual(meter.read(), 4)
        XCTAssertEqual(meter.read(), 0)
    }

    func testTerminalInput() {
        XCTAssertEqual(Dictation.singleLine("Grüße\nweiter\r\t\u{1B}\u{03}\u{2028}Ende"), "Grüße weiter     Ende")
    }
}
