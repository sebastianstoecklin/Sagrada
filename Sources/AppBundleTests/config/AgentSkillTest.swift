@testable import AppBundle
import XCTest

final class AgentSkillTest: XCTestCase {
    @MainActor func testSkillLifecycle() throws {
        let id = UUID().uuidString
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(id)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: id))
        defer {
            defaults.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: root)
        }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let source = root.appendingPathComponent("bundled.md")
        let target = root.appendingPathComponent("sagrada/SKILL.md")
        let skill = AgentSkill(source: source, destination: target, defaults: defaults)
        try Data("first".utf8).write(to: source)
        XCTAssertEqual(try skill.status(), .missing)
        try skill.installOrUpdate()
        XCTAssertEqual(try skill.status(), .current)
        try Data("next".utf8).write(to: source)
        XCTAssertEqual(try skill.status(), .outdated)
        try skill.onLaunch()
        XCTAssertEqual(try Data(contentsOf: target), Data("next".utf8))
        try skill.remove()
        try skill.onLaunch()
        XCTAssertEqual(try skill.status(), .missing)
        try Data("existing".utf8).write(to: target)
        try skill.installOrUpdate()
        XCTAssertEqual(try Data(contentsOf: target), Data("existing".utf8))
        try FileManager.default.removeItem(at: target)
        try skill.installOrUpdate()
        try Data("custom".utf8).write(to: target)
        try skill.onLaunch()
        try skill.remove()
        XCTAssertEqual(try Data(contentsOf: target), Data("custom".utf8))
        try FileManager.default.removeItem(at: target)
        try FileManager.default.createSymbolicLink(at: target, withDestinationURL: source)
        XCTAssertEqual(try skill.status(), .unmanaged)
    }
}
