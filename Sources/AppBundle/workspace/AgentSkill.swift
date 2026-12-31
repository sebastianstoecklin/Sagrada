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
        AgentSkillOffer.show(self)
    }
}

// A modal startup alert blocks main-actor CLI requests until someone responds.
@MainActor private final class AgentSkillOffer: NSObject, NSWindowDelegate {
    private static var active: AgentSkillOffer?
    private let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)

    static func show(_ skill: AgentSkill) {
        let offer = AgentSkillOffer()
        active = offer
        let panel = offer.panel
        panel.title = "Sagrada"
        panel.delegate = offer
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        let content = VStack(alignment: .leading, spacing: 14) {
            Text("Install the Sagrada agent skill?").font(.headline)
            Text("Compatible AI agents can use these instructions across projects. Sagrada updates unmodified copies on launch. Manage the skill in Settings → Configuration.")
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: skill.destination.path).font(.caption).textSelection(.enabled)
            HStack {
                Spacer()
                Button("Not now") { [weak panel] in panel?.close() }.keyboardShortcut(.cancelAction)
                Button("Install") { [weak panel] in
                    panel?.close()
                    do { try skill.installOrUpdate() }
                    catch { NSApp.presentError(error) }
                }
            }
        }.frame(width: 380).padding(20).sagradaLocale()
        let host = NSHostingController(rootView: content)
        panel.contentViewController = host
        panel.setContentSize(host.view.fittingSize)
        panel.center()
        panel.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        Self.active = nil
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
