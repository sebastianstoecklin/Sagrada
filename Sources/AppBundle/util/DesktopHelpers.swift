import Foundation
import SwiftUI

@MainActor
final class DesktopHelpers: ObservableObject {
    static let shared = DesktopHelpers()

    enum CaffeinateMode: String, CaseIterable, Identifiable, Sendable {
        case off = "Off"
        case awake = "System"
        case screen = "System & Display"
        var id: Self { self }

        init?(launchOption: String) {
            switch launchOption {
                case "system": self = .awake
                case "display": self = .screen
                default: return nil
            }
        }

        var arguments: [String]? {
            switch self {
                case .off: nil
                case .awake: ["-i"]
                case .screen: ["-i", "-d"]
            }
        }
    }

    @Published private(set) var caffeinateMode: CaffeinateMode = .off
    @Published private(set) var errorMessage: String?
    private var caffeinate: Process?

    func setCaffeinate(_ mode: CaffeinateMode) {
        shutdown()
        errorMessage = nil
        guard let arguments = mode.arguments else { return }
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/caffeinate")
        process.arguments = arguments + ["-w", String(ProcessInfo.processInfo.processIdentifier)]
        do {
            try process.run()
            caffeinate = process
            caffeinateMode = mode
        } catch {
            errorMessage = "\(InterfaceStrings.text("Keep Awake")): \(error.localizedDescription)"
        }
    }

    func shutdown() {
        if let caffeinate, caffeinate.isRunning {
            caffeinate.terminate()
            caffeinate.waitUntilExit()
        }
        caffeinate = nil
        caffeinateMode = .off
    }
}

struct CaffeinateMenu: View {
    @ObservedObject private var helpers = DesktopHelpers.shared

    var body: some View {
        Menu("Keep Awake") {
            ForEach(DesktopHelpers.CaffeinateMode.allCases) { mode in
                Button {
                    helpers.setCaffeinate(mode)
                } label: {
                    Toggle(isOn: .constant(helpers.caffeinateMode == mode)) {
                        Text(LocalizedStringKey(mode.rawValue))
                    }
                }
            }
        }
        if let error = helpers.errorMessage {
            Text(error)
        }
    }
}
