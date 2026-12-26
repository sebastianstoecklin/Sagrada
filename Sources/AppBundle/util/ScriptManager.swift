import AppKit
import Combine

@MainActor
final class ScriptManager: NSObject, ObservableObject {
    static let shared = ScriptManager()
    @Published private(set) var jobs: [ScriptJob] = []
    private var deadlines: [String: Date] = [:]
    @Published private var running: [String: Process] = [:]
    @Published private var lastResult: [String: String] = [:]
    private var timer: Timer?
    private var started = false
    private let logs: URL

    init(logs: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/Sagrada/Tasks")) {
        self.logs = logs
        super.init()
    }

    func start() {
        guard !started else { return }
        started = true
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        center.addObserver(self, selector: #selector(mounted(_:)), name: NSWorkspace.didMountNotification, object: nil)
        fire(.startup)
    }

    func apply(_ newJobs: [ScriptJob], now: Date = Date()) {
        let oldJobs = jobs
        jobs = newJobs
        let previous = deadlines
        deadlines.removeAll()
        for job in jobs {
            deadlines[job.name] = oldJobs.contains(job) ? previous[job.name] : job.trigger.next(after: now)
        }
        armTimer()
    }

    private func armTimer() {
        timer?.invalidate()
        guard let next = deadlines.values.min() else { return }
        let timer = Timer(fireAt: next, interval: 0, target: self, selector: #selector(tick), userInfo: nil, repeats: false)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @objc private func tick() {
        let now = Date()
        for job in jobs where (deadlines[job.name] ?? .distantFuture) <= now {
            deadlines[job.name] = job.trigger.next(after: now)
            run(job)
        }
        armTimer()
    }

    @objc private func wake() {
        tick()
        fire(.wake)
    }

    @objc private func mounted(_ note: Notification) {
        if let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL {
            fire(.mount(url.lastPathComponent))
        }
    }

    private func fire(_ trigger: ScriptJob.Trigger) {
        for job in jobs where job.trigger == trigger { run(job) }
    }

    func title(_ job: ScriptJob) -> String {
        if running[job.name] != nil { return "Stop \(job.name)…" }
        let result = lastResult[job.name].map { " — \($0)" } ?? ""
        return "Run \(job.name)\(result)"
    }

    func toggle(_ job: ScriptJob) {
        if let process = running[job.name] {
            if process.isRunning { process.terminate() }
        } else {
            run(job)
        }
    }

    func showLogs() {
        try? prepareLogs()
        NSWorkspace.shared.open(logs)
    }

    private func prepareLogs() throws {
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    private func run(_ job: ScriptJob) {
        guard jobs.contains(job), running[job.name] == nil else { return }
        do {
            try prepareLogs()
            let file = logs.appending(path: "\(UUID().uuidString).log")
            try Data("\(Date()) \(job.name): \(job.script)\n".utf8).write(to: file, options: .withoutOverwriting)
            let log = try FileHandle(forWritingTo: file)
            try log.seekToEnd()
            let process = Process()
            process.executableURL = URL(filePath: job.script)
            process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = log
            process.standardError = log
            process.terminationHandler = { process in
                let result = process.terminationReason == .exit ? "Exit \(process.terminationStatus)" : "Signal \(process.terminationStatus)"
                try? log.write(contentsOf: Data("\n\(Date()) \(result)\n".utf8))
                try? log.close()
                Task { @MainActor in
                    self.running[job.name] = nil
                    self.lastResult[job.name] = result
                }
            }
            do {
                try process.run()
                running[job.name] = process
            } catch {
                try? log.write(contentsOf: Data(error.localizedDescription.utf8))
                try? log.close()
                throw error
            }
        } catch {
            lastResult[job.name] = error.localizedDescription
        }
    }
}
