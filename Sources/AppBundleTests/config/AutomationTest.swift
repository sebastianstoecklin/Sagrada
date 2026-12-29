@testable import AppBundle
import XCTest

@MainActor
final class AutomationTest: XCTestCase {
    func testDefaultsAndParsing() {
        let defaults = parseConfig("config-version = 2").config
        XCTAssertTrue(defaults.dictation.enabled)
        XCTAssertTrue(defaults.dictation.onDeviceOnly)
        XCTAssertTrue(defaults.tasks.isEmpty)
        let result = parseConfig("""
        config-version = 2
        [dictation]
        enabled = false
        language = 'de-DE'
        on-device-only = false
        [[tasks]]
        name = 'Backup'
        script = '~/My Scripts/backup.sh'
        schedule = 'daily 08:05'
        [[tasks]]
        name = 'Test'
        script = '/bin/true'
        interval-minutes = 5
        [[tasks]]
        name = 'Mount'
        script = '/bin/true'
        on-volume-mounted = 'Disk'
        """)
        XCTAssertTrue(result.errors.isEmpty, "\(result.errors)")
        XCTAssertEqual(result.config.dictation, DictationConfig(enabled: false, language: "de-DE", onDeviceOnly: false))
        XCTAssertEqual(result.config.tasks.map(\.trigger), [.daily(8, 5), .interval(5), .mount("Disk")])
        XCTAssertEqual(result.config.tasks.first?.script, NSHomeDirectory() + "/My Scripts/backup.sh")
    }

    func testSpeechUsesPreferredLanguageNotBundleLocalization() {
        let system = DictationConfig()
        XCTAssertEqual(system.speechLocale(preferredLanguages: ["de-DE", "en-US"]).identifier(.bcp47), "de-DE")
        let explicit = DictationConfig(language: "de-DE")
        XCTAssertEqual(explicit.speechLocale(preferredLanguages: ["en-GB"]).identifier(.bcp47), "de-DE")
    }

    func testInvalidJobsBlockReload() {
        let job = "[[tasks]]\nname = 'Backup'\nscript = '/bin/true'\n"
        for invalid in ["interval-minutes = 0", "schedule = 'daily 24:00'", "schedule = 'daily 7:00'", "schedule = 'startup'\ninterval-minutes = 1", "on-volume-mounted = ''", "typo = true", job] {
            let result = parseConfig("config-version = 2\n" + job + invalid)
            XCTAssertFalse(result.allowReloadConfig, invalid)
        }
    }

    func testNextDeadline() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let now = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(ScriptJob.Trigger.daily(0, 0).next(after: now, calendar: calendar), now.addingTimeInterval(86400))
        XCTAssertEqual(ScriptJob.Trigger.interval(5).next(after: now), now.addingTimeInterval(300))
        XCTAssertNil(ScriptJob.Trigger.wake.next(after: now))
    }

    func testStartupRunsOnceAndLogsExit() async throws {
        let logs = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: logs) }
        let manager = ScriptManager(logs: logs)
        let job = ScriptJob(name: "Test", script: "/bin/pwd", trigger: .startup)
        manager.apply([job])
        manager.start()
        for _ in 0..<100 where manager.title(job).hasPrefix("Stop") {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(manager.title(job).contains("Exit 0"), manager.title(job))
        manager.apply([job])
        manager.start()
        let files = try FileManager.default.contentsOfDirectory(at: logs, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 1)
        let log = try XCTUnwrap(files.first)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: log.path)[.posixPermissions] as? Int, 0o600)
        let output = try String(contentsOf: log, encoding: .utf8)
        XCTAssertTrue(output.contains(NSHomeDirectory()))
        XCTAssertTrue(output.contains("Exit 0"))
    }
}
