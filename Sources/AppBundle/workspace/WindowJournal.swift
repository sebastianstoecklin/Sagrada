import AppKit
import Common
import CryptoKit

extension Rect {
    var axFrame: CGRect { CGRect(origin: topLeftCorner, size: size) }
}

extension CGRect {
    func fitted(to screen: CGRect) -> CGRect {
        let w = min(width, screen.width), h = min(height, screen.height)
        return CGRect(x: max(screen.minX, min(minX, screen.maxX - w)),
                      y: max(screen.minY, min(minY, screen.maxY - h)), width: w, height: h)
    }

    func isOnScreen(_ screens: [CGRect]) -> Bool {
        screens.contains { screen in
            let part = intersection(screen)
            return !part.isNull && part.width > 2 && part.height > 2
        }
    }
}

struct WindowIdentity: Codable, Equatable {
    let bundle: String
    let pid: Int32
    let launch: Date?
    let id: UInt32

    @MainActor init(app: MacApp, id: UInt32) {
        self.init(bundle: app.rawAppBundleId ?? app.name ?? "", pid: app.pid, launch: app.nsApp.launchDate, id: id)
    }

    init(bundle: String, pid: Int32, launch: Date?, id: UInt32) {
        self.bundle = bundle
        self.pid = pid
        self.launch = launch
        self.id = id
    }

    var key: String { "\(pid):\(id)" }
}

struct WindowRecord: Codable, Equatable {
    let identity: WindowIdentity
    let slot: UUID
    let titleDigest: Data?
    let workspace: String
    let floating: Bool
    let frame: CGRect

    static func digest(_ title: String?) -> Data? {
        guard let title, !title.isEmpty else { return nil }
        return Data(SHA256.hash(data: Data(title.utf8)))
    }

    // Keep a bounded history for applications closed before Sagrada quits.
    static func merging(live: [WindowRecord], previous: [WindowRecord]) -> [WindowRecord] {
        let slots = Set(live.map(\.slot))
        let historical = previous.filter { !slots.contains($0.slot) && $0.titleDigest != nil }
        return live + historical.prefix(128)
    }

    static func match(_ identity: WindowIdentity, digest: Data?, in records: [WindowRecord]) -> WindowRecord? {
        if identity.launch != nil, let exact = records.first(where: { $0.identity == identity }) { return exact }
        guard !identity.bundle.isEmpty, let digest else { return nil }
        let candidates = records.filter { $0.identity.bundle == identity.bundle && $0.titleDigest == digest && $0.identity.launch != identity.launch }
        return candidates.count == 1 ? candidates.first : nil
    }
}

/// The parking journal is write-ahead. Placement memory is separate, optional and debounced.
@MainActor
final class WindowJournal {
    static let shared = WindowJournal(directory: FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Application Support/\(isDebug ? "SagradaDebug" : "Sagrada")/Windows"))
    private let directory: URL
    private var parked: [String: WindowRecord] = [:]
    private var memory = LayoutMemory()
    private var pending: Task<Void, Never>?
    private var latestChange = ContinuousClock.now
    private var verification: Task<Void, Never>?
    private(set) var error: String?
    private var parkingReadable = true
    private var recoveryURL: URL { directory.appending(path: "parked-windows.json") }
    private var memoryURL: URL { directory.appending(path: "window-memory.json") }

    init(directory: URL) {
        self.directory = directory
        do {
            if FileManager.default.fileExists(atPath: recoveryURL.path) {
                parked = try JSONDecoder().decode([String: WindowRecord].self, from: Data(contentsOf: recoveryURL))
            }
        } catch {
            parkingReadable = false
            self.error = "Cannot read parking journal: \(error.localizedDescription)"
        }
        if let data = try? Data(contentsOf: memoryURL), let saved = try? JSONDecoder().decode(LayoutMemory.self, from: data) {
            memory = saved
        }
    }

    private func write<T: Encodable>(_ value: T, to file: URL) -> Bool {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try PrivateFile.write(JSONEncoder().encode(value), to: file)
            return true
        } catch {
            self.error = "Window state: \(error.localizedDescription)"
            NSLog("Sagrada: %@", self.error ?? "Window state unavailable")
            return false
        }
    }

    func recordBeforeParking(_ entry: WindowRecord) -> Bool {
        guard parkingReadable else { return false }
        let key = entry.identity.key
        if parked[key]?.identity == entry.identity { return true }
        var next = parked
        next[key] = WindowRecord(identity: entry.identity, slot: entry.slot, titleDigest: nil,
                                 workspace: entry.workspace, floating: entry.floating, frame: entry.frame)
        guard write(next, to: recoveryURL) else { return false }
        parked = next
        return true
    }

    func recovery(_ identity: WindowIdentity) -> WindowRecord? {
        guard let entry = parked[identity.key], entry.identity == identity else { return nil }
        return entry
    }

    func confirmed(_ identities: [WindowIdentity]) {
        var next = parked
        for identity in identities where recovery(identity) != nil { next.removeValue(forKey: identity.key) }
        if next.count != parked.count, write(next, to: recoveryURL) { parked = next }
    }

    func verifyRestorations() {
        guard !parked.isEmpty, verification == nil else { return }
        verification = Task {
            defer { verification = nil }
            try? await Task.sleep(for: .milliseconds(200))
            var restored: [WindowIdentity] = []
            for record in Array(parked.values) {
                let identity = record.identity
                guard let app = NSRunningApplication(processIdentifier: identity.pid), !app.isTerminated,
                      app.launchDate == identity.launch else { restored.append(identity); continue }
                guard let window = MacWindow.allWindowsMap[identity.id], window.identity == identity,
                      !window.isHiddenInCorner, let frame = try? await window.getAxRect(.nonCancellable),
                      !window.isHiddenInCorner, frame.axFrame.isOnScreen(monitorInfos.map { $0.rect.axFrame }) else { continue }
                restored.append(identity)
            }
            confirmed(restored)
        }
    }

    func recall(_ identity: WindowIdentity, digest: Data?) -> WindowRecord? {
        guard WorkspacePreferences.shared.memory else { return nil }
        let occupied = Set(MacWindow.allWindows.map(\.slot))
        guard let entry = WindowRecord.match(identity, digest: digest, in: memory.windows), !occupied.contains(entry.slot) else { return nil }
        return entry
    }

    func scheduleSnapshot() {
        guard WorkspacePreferences.shared.memory else { return }
        // One timer per burst. Keep a hard upper bound even during continuous activity.
        latestChange = .now
        guard pending == nil else { return }
        let deadline = latestChange.advanced(by: .seconds(4))
        pending = Task {
            let clock = ContinuousClock()
            while !Task.isCancelled {
                let next = min(deadline, latestChange.advanced(by: .milliseconds(600)))
                if clock.now >= next { break }
                do { try await clock.sleep(until: next) } catch { return }
            }
            guard !Task.isCancelled else { return }
            pending = nil
            snapshot()
        }
    }

    func snapshot() {
        guard WorkspacePreferences.shared.memory, !serverArgs.isReadOnly, !isUnitTest else { return }
        let entries = MacWindow.allWindows.compactMap { window -> WindowRecord? in
            guard window.layoutReason == .standard, !Scratchpad.shared.contains(window),
                  let rect = window.lastAppliedLayoutPhysicalRect?.axFrame ?? window.lastVisibleFrame ?? recovery(window.identity)?.frame else { return nil }
            return window.record(frame: rect)
        }.sorted { $0.identity.id < $1.identity.id }
        guard !entries.isEmpty else { return }
        var layouts: [String: FrozenContainer] = [:]
        for workspace in Workspace.all where workspace.windowMode == .tiling && !workspace.rootTilingContainer.children.isEmpty {
            // Settings is a session-only tile with no restorable window record.
            // Preserve the last restorable tree instead of persisting its slot.
            if let settings = SettingsWindow.current, settings.nodeWorkspace === workspace, !settings.isFloating {
                layouts[workspace.name] = memory.layouts[workspace.name]
            } else {
                layouts[workspace.name] = FrozenContainer(workspace.rootTilingContainer)
            }
        }
        storeMemory(entries, layouts: layouts)
    }

    func restoreLayouts() {
        guard WorkspacePreferences.shared.memory, !serverArgs.isReadOnly else { return }
        for workspace in Workspace.all { memory.layouts[workspace.name]?.restore(on: workspace) }
        focus.windowOrNil?.markAsMostRecentChild()
    }

    func storeMemory(_ entries: [WindowRecord], layouts: [String: FrozenContainer] = [:]) {
        let updated = LayoutMemory(windows: WindowRecord.merging(live: entries, previous: memory.windows), layouts: layouts)
        if updated != memory, write(updated, to: memoryURL) { memory = updated }
    }

    func forget() {
        pending?.cancel()
        pending = nil
        memory = LayoutMemory()
        if FileManager.default.fileExists(atPath: memoryURL.path) {
            do { try FileManager.default.removeItem(at: memoryURL) }
            catch { self.error = error.localizedDescription }
        }
    }
}

extension MacWindow {
    @MainActor var identity: WindowIdentity { WindowIdentity(app: macApp, id: windowId) }

    @MainActor func record(frame: CGRect) -> WindowRecord? {
        guard let workspace = nodeWorkspace, !frame.isEmpty else { return nil }
        return WindowRecord(identity: identity, slot: slot, titleDigest: titleDigest, workspace: workspace.name,
                            floating: isFloating, frame: frame)
    }
}
