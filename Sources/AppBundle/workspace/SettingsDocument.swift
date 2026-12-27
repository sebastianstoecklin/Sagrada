import AppKit
import Common
import SwiftUI

/// Edit the original text, not a serialization of Config (which loses comments,
/// key order, legacy syntax and commands). Only replace complete assignments.
struct SettingsDocument {
    struct Field: Identifiable {
        let section: String
        let key: String
        let value: String
        let rows: Range<Int>
        let prefix: String
        let suffix: String
        var id: String { section + "/" + key }
    }
    private(set) var lines: [String]
    private(set) var fields: [Field] = []
    private(set) var sections: [String: Int] = [:]
    private(set) var order: [String] = []
    let newline: String
    var source: String { lines.joined(separator: newline) }

    init(_ text: String) {
        newline = text.contains("\r\n") ? "\r\n" : "\n"
        lines = text.components(separatedBy: newline)
        var section = ""
        var row = 0
        var counts: [String: Int] = [:]
        while row < lines.count {
            let start = row
            let line = lines[row]
            row += 1
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            if trimmed.hasPrefix("[") {
                let header = String(trimmed.prefix { $0 != "#" }).trimmingCharacters(in: .whitespaces)
                guard header.hasSuffix("]") else { continue }
                if header.hasPrefix("[[") {
                    let name = String(header.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespaces)
                    counts[name, default: 0] += 1
                    section = "\(name)#\(counts[name] ?? 1)"
                } else { section = String(header.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces) }
                order.append(section)
                sections[section] = start
                continue
            }
            guard let equal = line.firstIndex(of: "=") else { continue }
            let key = line[..<equal].trimmingCharacters(in: .whitespaces)
            let head = String(line.prefix { $0.isWhitespace })
            let tail = String(line[line.index(after: equal)...])
            var lex = ValueState()
            var pieces = [String]()
            var chunk = tail
            var suffix = ""
            while true {
                let end = lex.scan(chunk)
                let part = String(chunk[..<end])
                pieces.append(part)
                if lex.complete || row == lines.count {
                    suffix = String(part.reversed().prefix { $0.isWhitespace }.reversed()) + String(chunk[end...])
                    break
                }
                pieces[pieces.count - 1] = chunk
                chunk = lines[row]
                row += 1
            }
            let value = pieces.joined(separator: newline).trimmingCharacters(in: .whitespacesAndNewlines)
            fields.append(Field(section: section, key: key, value: value, rows: start..<row, prefix: head, suffix: suffix))
        }
    }

    private struct ValueState {
        var delimiter: String?
        var depth = 0
        var complete: Bool { delimiter == nil && depth <= 0 }
        mutating func scan(_ text: String) -> String.Index {
            var i = text.startIndex
            while i < text.endIndex {
                let char = text[i]
                if let delimiter {
                    if char == "\\" && delimiter.first == "\"" {
                        i = text.index(i, offsetBy: 2, limitedBy: text.endIndex) ?? text.endIndex
                        continue
                    }
                    if text[i...].hasPrefix(delimiter) {
                        i = text.index(i, offsetBy: delimiter.count)
                        self.delimiter = nil
                        continue
                    }
                } else if char == "#" { return i }
                else if char == "\"" || char == "'" {
                    let triple = String(repeating: char, count: 3)
                    let mark = text[i...].hasPrefix(triple) ? triple : String(char)
                    delimiter = mark
                    i = text.index(i, offsetBy: mark.count)
                    continue
                } else if char == "[" || char == "{" { depth += 1 }
                else if char == "]" || char == "}" { depth -= 1 }
                i = text.index(after: i)
            }
            return i
        }
    }

    func field(_ section: String, _ key: String) -> Field? { fields.first { $0.section == section && $0.key == key } }
    func value(_ section: String, _ key: String, _ fallback: String = "") -> String {
        guard let raw = field(section, key)?.value else { return fallback }
        if raw.hasPrefix("'"), raw.hasSuffix("'") { return String(raw.dropFirst().dropLast()) }
        if raw.hasPrefix("\""), let text = try? JSONDecoder().decode(String.self, from: Data(raw.utf8)) { return text }
        return raw
    }
    static func quoted(_ text: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return (try? String(decoding: encoder.encode(text), as: UTF8.self)) ?? "\"\""
    }
    func edited(_ section: String, _ key: String, _ raw: String?, rename: String? = nil) -> String {
        var result = lines
        let assignment = "\(rename ?? key) = \(raw ?? "")"
        if let field = field(section, key) {
            result.replaceSubrange(field.rows, with: raw == nil ? [] : [field.prefix + assignment + field.suffix])
        } else if raw != nil {
            if section.isEmpty { result.insert(assignment, at: 0) }
            else if let start = sections[section] { result.insert("    " + assignment, at: start + 1) }
            else if !section.contains("#") { result += ["", "[\(section)]", "    " + assignment, ""] }
        }
        return result.joined(separator: newline)
    }
    func removingTable(_ section: String) -> String {
        guard let start = sections[section] else { return source }
        let end = sections.values.filter { $0 > start }.min() ?? lines.count
        var result = lines
        result.removeSubrange(start..<end)
        return result.joined(separator: newline)
    }
}

@MainActor final class SettingsDraft: ObservableObject {
    @Published private(set) var document = SettingsDocument("")
    @Published var problem: String?
    @Published private(set) var saving = false
    private(set) var file: URL?
    private var original = ""
    private var previous: Data?
    var dirty: Bool { original != document.source }
    var text: String {
        get { document.source }
        set { document = SettingsDocument(newValue) }
    }

    func load() {
        switch findCustomConfigUrl() {
            case .file(let url): load(from: url.resolvingSymlinksInPath())
            case .noCustomConfigExists:
                load(from: serverArgs.configLocation.map { URL(filePath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: configDotfileName))
            case .ambiguousConfigError: problem = "Multiple config files found. Resolve the conflict before editing."; file = nil
        }
    }

    func load(from target: URL) {
        do {
            guard target.standardizedFileURL != defaultConfigUrl.standardizedFileURL else { throw CocoaError(.fileWriteNoPermission) }
            let bytes = FileManager.default.fileExists(atPath: target.path) ? try Data(contentsOf: target) : nil
            let data = try bytes ?? Data(contentsOf: defaultConfigUrl)
            guard let source = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadInapplicableStringEncoding) }
            // Keep absence distinct from a file containing the bundled defaults.
            // A new file appearing before Save counts as an external edit.
            previous = bytes
            reportedConflict = false
            file = target
            original = source
            text = source
            problem = nil
        } catch { file = nil; problem = error.localizedDescription }
    }

    // A sheet may hold unsaved changes before the first edit to the source.
    var editingSheet = false
    private var reportedConflict = false
    /// Refresh clean drafts silently. For a dirty draft, report the conflict once
    /// and leave the user's edits intact across subsequent focus changes.
    func refreshFromDisk() {
        guard let file, !saving, !editingSheet else { return }
        let current = try? Data(contentsOf: file)
        if current == previous { reportedConflict = false; return }
        if !dirty { load(from: file) }
        else if !reportedConflict {
            reportedConflict = true
            problem = SettingsFailure.changed.localizedDescription
        }
    }

    var canOpenExternally: Bool { file != nil && !dirty && !saving && !editingSheet }

    // Only materialize the bundled defaults on first use. Never overwrite an
    // existing configuration, even if another editor just created the file.
    func prepareForExternalEditing() throws -> URL {
        guard canOpenExternally, let file else { throw SettingsFailure.changed }
        if !FileManager.default.fileExists(atPath: file.path) {
            guard previous == nil else { throw SettingsFailure.changed }
            let data = Data(original.utf8)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .withoutOverwriting)
            previous = data
        }
        refreshFromDisk()
        return file
    }

    func openExternally() {
        Task { @MainActor in
            do {
                let url = try prepareForExternalEditing()
                _ = try await NSWorkspace.shared.open([url], withApplicationAt: getTextEditorToOpenConfig(),
                                                      configuration: NSWorkspace.OpenConfiguration())
            } catch { problem = error.localizedDescription }
        }
    }

    func put(_ section: String, _ key: String, _ value: String?, rename: String? = nil) {
        text = document.edited(section, key, value, rename: rename)
    }

    static func write(_ source: String, to url: URL, expected: Data?) throws {
        let manager = FileManager.default
        let current = manager.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
        let mode = (try? manager.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int) ?? 0o600
        guard current == expected else { throw SettingsFailure.changed }
        if let current {
            let backup = url.appendingPathExtension("sagrada-backup")
            try current.write(to: backup, options: .atomic)
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
        }
        try Data(source.utf8).write(to: url, options: .atomic)
        try manager.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
    }
    enum SettingsFailure: LocalizedError {
        case changed
        var errorDescription: String? { "The file changed outside Sagrada. Note your unsaved changes, then reload from disk." }
    }
    func save() {
        guard let file, !saving else { return }
        // Check the active path as well as the bytes: another configuration
        // may have taken priority while the settings window was open.
        switch findCustomConfigUrl() {
            case .file(let current) where current.resolvingSymlinksInPath() == file: break
            case .noCustomConfigExists where previous == nil: break
            default: problem = SettingsFailure.changed.localizedDescription; return
        }
        let source = text
        let checked = parseConfig(source)
        guard checked.errors.isEmpty else {
            problem = checked.errors.map { $0.description(.error) }.joined(separator: "\n")
            return
        }
        do {
            try Self.write(source, to: file, expected: previous)
            original = source
            previous = Data(source.utf8)
            saving = true
            Task { @MainActor in
                defer { saving = false }
                do {
                    try await runLightSession(.menuBarButton, .forceRun) {
                        let result = await reloadConfig_nonCancellable()
                        if !result.isOk { self.problem = result.stdout }
                    }
                } catch { problem = error.localizedDescription }
            }
        } catch { problem = error.localizedDescription }
    }
}
