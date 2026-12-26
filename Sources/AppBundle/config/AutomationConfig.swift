import Common
import Foundation

struct DictationConfig: ConvenienceMutable, Equatable {
    var enabled = true
    var language = "system"
    var onDeviceOnly = true

    // Locale.current reflects the app's UI localization (e.g. en_DE in an
    // English-only bundle), not necessarily the user's spoken language.
    func speechLocale(preferredLanguages: [String] = Locale.preferredLanguages) -> Locale {
        let identifier = language == "system" ? preferredLanguages.first ?? Locale.current.identifier : language
        return Locale(identifier: identifier)
    }
}

func parseDictation(_ raw: OrderedJson, _ trace: ConfigBacktrace, _ context: inout ConfigParserContext) -> DictationConfig {
    parseTable(raw, DictationConfig(), [
        "enabled": Parser(\.enabled, parseBool),
        "language": Parser(\.language, parseString),
        "on-device-only": Parser(\.onDeviceOnly, parseBool),
    ], trace, &context)
}

struct ScriptJob: Equatable, Sendable {
    let name: String
    let script: String
    let trigger: Trigger

    enum Trigger: Equatable, Sendable {
        case manual, startup, wake, mount(String), interval(Int), daily(Int, Int)

        func next(after date: Date, calendar: Calendar = .current) -> Date? {
            switch self {
                case .daily(let hour, let minute):
                    calendar.nextDate(after: date, matching: DateComponents(hour: hour, minute: minute, second: 0), matchingPolicy: .nextTime)
                case .interval(let minutes): date.addingTimeInterval(Double(minutes) * 60)
                default: nil
            }
        }
    }
}

private struct JobFields: ConvenienceMutable {
    var name = ""
    var script = ""
    var schedule: String?
    var interval: Int?
    var volume: String?

    var trigger: ScriptJob.Trigger? {
        if let interval {
            guard schedule == nil, volume == nil, (1...525600).contains(interval) else { return nil }
            return .interval(interval)
        }
        if let volume {
            guard schedule == nil, !volume.isEmpty else { return nil }
            return .mount(volume)
        }
        switch schedule {
            case nil, "manual": return .manual
            case "startup": return .startup
            case "wake": return .wake
            case let value?:
                guard value.hasPrefix("daily "), value.count == 11, value.suffix(3).first == ":",
                      let hour = Int(value.dropFirst(6).prefix(2)), (0...23).contains(hour),
                      let minute = Int(value.suffix(2)), (0...59).contains(minute),
                      value.suffix(5).filter({ $0.isASCII && $0.isNumber }).count == 4 else { return nil }
                return .daily(hour, minute)
        }
    }
}

private let jobParser: [String: any ParserProtocol<JobFields>] = [
    "name": Parser(\.name, parseString),
    "script": Parser(\.script, parseString),
    "schedule": Parser(\.schedule, upcast(parseString)),
    "interval-minutes": Parser(\.interval, upcast(parseInt)),
    "on-volume-mounted": Parser(\.volume, upcast(parseString)),
]

func parseJobs(_ raw: OrderedJson, _ trace: ConfigBacktrace, _ context: inout ConfigParserContext) -> [ScriptJob] {
    guard let array = raw.asArrayOrNil else {
        context.errors.append(.init(trace, "Expected [[tasks]] tables", preventConfigReload: true))
        return []
    }
    var names = Set<String>()
    var jobs: [ScriptJob] = []
    for (index, item) in array.enumerated() {
        let path = trace + .index(index)
        let before = context.errors.count
        let fields = parseTable(item, JobFields(), jobParser, path, &context)
        guard context.errors.count == before, !fields.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              names.insert(fields.name).inserted, fields.script.hasPrefix("/") || fields.script.hasPrefix("~/"),
              !fields.script.contains("\0"), let trigger = fields.trigger else {
            context.errors.append(.init(path, "Expected a unique name, absolute or ~/ script path and at most one valid trigger (manual, startup, wake, daily HH:mm, interval-minutes or on-volume-mounted)", preventConfigReload: true))
            continue
        }
        jobs.append(ScriptJob(name: fields.name, script: (fields.script as NSString).expandingTildeInPath, trigger: trigger))
    }
    return jobs
}
