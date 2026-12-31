import CryptoKit
import SwiftUI

@MainActor struct AgentSkill {
    enum Status { case missing, current, outdated, unmanaged }
    let source: URL
    let destination: URL
    let defaults: UserDefaults
    private let digestKey = "agentSkillInstalledDigest"
    private let offeredKey = "agentSkillOffered"

    static var bundled: Self? {
        guard let source = Bundle.main.url(forResource: "SKILL", withExtension: "md") else { return nil }
        return Self(source: source, destination: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".agents/skills/sagrada/SKILL.md"), defaults: .standard)
    }

    private func digest(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }

    func status() throws -> Status {
        let fm = FileManager.default
        let folder = destination.deletingLastPathComponent()
        for url in [folder, destination] where (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil {
            return .unmanaged
        }
        guard fm.fileExists(atPath: destination.path) else { return .missing }
        guard let installed = defaults.data(forKey: digestKey),
              try digest(Data(contentsOf: destination)) == installed else { return .unmanaged }
        return try digest(Data(contentsOf: source)) == installed ? .current : .outdated
    }

    func installOrUpdate() throws {
        let data = try Data(contentsOf: source)
        switch try status() {
            case .missing:
                try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: destination, options: .withoutOverwriting)
            case .outdated: try data.write(to: destination, options: .atomic)
            case .current, .unmanaged: return
        }
        defaults.set(digest(data), forKey: digestKey)
        defaults.set(true, forKey: offeredKey)
    }

    func remove() throws {
        switch try status() {
            case .current, .outdated:
                try FileManager.default.removeItem(at: destination)
                defaults.removeObject(forKey: digestKey)
            case .missing, .unmanaged: break
        }
    }

    func onLaunch() throws {
        let state = try status()
        if state == .outdated { try installOrUpdate() }
        guard !defaults.bool(forKey: offeredKey) else { return }
        defaults.set(true, forKey: offeredKey)
        guard state == .missing else { return }
        let alert = NSAlert()
        alert.messageText = InterfaceStrings.text("Install the Sagrada agent skill?")
        alert.informativeText = InterfaceStrings.text("Compatible AI agents can use these instructions across projects. Sagrada updates unmodified copies on launch. Manage the skill in Settings → Configuration.") + "\n\n" + destination.path
        alert.addButton(withTitle: InterfaceStrings.text("Not now"))
        alert.addButton(withTitle: InterfaceStrings.text("Install"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn { try installOrUpdate() }
    }
}

@MainActor struct AgentSkillSection: View {
    let skill: AgentSkill
    @State private var status: AgentSkill.Status?
    @State private var errorMessage: String?

    private func refresh(_ action: () throws -> Void = {}) {
        do {
            try action()
            status = try skill.status()
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }

    var body: some View {
        Section("Sagrada agent skill") {
            Text(verbatim: skill.destination.path).textSelection(.enabled)
            Text("Compatible AI agents can use these instructions across projects. Sagrada updates unmodified copies on launch. Manage the skill in Settings → Configuration.").font(.caption)
            switch status {
                case .missing: Button("Install") { refresh(skill.installOrUpdate) }
                case .current, .outdated:
                    if status == .outdated { Button("Update") { refresh(skill.installOrUpdate) } }
                    Button("Remove", role: .destructive) { refresh(skill.remove) }
                case .unmanaged: Text("Existing or modified skill. Sagrada will not overwrite or remove it.")
                case nil: EmptyView()
            }
            if let errorMessage { Text(verbatim: errorMessage).foregroundStyle(.red) }
        }.onAppear { refresh() }
    }
}
