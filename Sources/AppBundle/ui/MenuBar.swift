import Common
import Foundation
import SwiftUI

@MainActor
struct TrayMenuContent: View {
    @ObservedObject var viewModel: TrayMenuModel
    @ObservedObject private var manager = ScriptManager.shared

    var body: some View {
        if viewModel.axPermissionStatus == .granted {
            Button("Settings…") { WorkspacePreferences.shared.open() }.keyboardShortcut(",", modifiers: .command)
            Button("Keyboard Shortcuts…") { ShortcutOverview.shared.toggle() }
            Button(viewModel.isEnabled ? "Pause Tiling" : "Resume Tiling") {
                Task.startUnstructured {
                    try await runLightSession(.menuBarButton, .forceRun) {
                        _ = await EnableCommand(args: EnableCmdArgs(rawArgs: [], targetState: .toggle))
                            .run(.defaultEnv, .emptyStdin)
                    }
                }
            }.keyboardShortcut("E", modifiers: .command)
            Divider()
            Menu("Layout") {
                ForEach(WorkspaceLayout.allCases, id: \.self) { choice in
                    Button("\(choice.title)\(focus.workspace.arrangement == choice ? " ✓" : "")") {
                        workspaceAction { try await focus.workspace.setArrangement(choice) }
                    }
                }
            }.disabled(!viewModel.isEnabled)
            Menu("Workspaces") {
                ForEach(viewModel.workspaces, id: \.name) { workspace in
                    Button("\(workspace.name)\(workspace.isFocused ? " ✓" : "") · \(workspace.arrangement.title)\(workspace.suffix)") {
                        workspaceAction { _ = Workspace.get(byName: workspace.name).focusWorkspace() }
                    }
                }
            }.disabled(!viewModel.isEnabled)
            ScratchpadMenu().disabled(!viewModel.isEnabled)
        } else {
            Button("Grant Accessibility…") {
                openAccessibilitySettings()
            }
        }
        ScreenshotsMenu()
        if !manager.jobs.isEmpty {
            Menu("Tasks") {
                ForEach(manager.jobs, id: \.name) { job in
                    Button(manager.title(job)) { manager.toggle(job) }
                }
            }
        }
        CaffeinateMenu()
        Divider()
        Button("Quit") {
            Task.startUnstructured {
                terminationHandler?.beforeTermination()
                terminateApp()
            }
        }.keyboardShortcut("Q", modifiers: .command)
    }
}

@MainActor
public func menuBar(viewModel: TrayMenuModel) -> some Scene {
    MenuBarExtra {
        TrayMenuContent(viewModel: viewModel).sagradaLocale()
    } label: {
        switch (viewModel.axPermissionStatus, viewModel.isEnabled) {
            case (.granted, true):
                MenuBarLabel().environmentObject(viewModel)
            case (.granted, false):
                Image(systemName: "pause.circle.fill")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            case (_, _):
                Image(systemName: "exclamationmark.triangle.fill")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
        }
    }
}

@MainActor @ViewBuilder
func openConfigButton(showShortcutGroup: Bool = false) -> some View {
    let editor = getTextEditorToOpenConfig()
    let button = Button("Open…") {
        let fallbackConfig: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: configDotfileName)
        switch findCustomConfigUrl() {
            case .file(let url):
                url.open(with: editor)
            case .noCustomConfigExists:
                _ = try? FileManager.default.copyItem(atPath: defaultConfigUrl.path, toPath: fallbackConfig.path)
                fallbackConfig.open(with: editor)
            case .ambiguousConfigError:
                fallbackConfig.open(with: editor)
        }
    }.keyboardShortcut(",", modifiers: .command)
    switch showShortcutGroup {
        case true: shortcutGroup(label: Text("⌘ ,"), content: button)
        case false: button
    }
}

@MainActor @ViewBuilder
func reloadConfigButton(showShortcutGroup: Bool = false, warningsAsErrors: Bool) -> some View {
    if let token: RunSessionGuard = .isServerEnabled {
        let button = Button("Reload") {
            Task.startUnstructured {
                try await runLightSession(.menuBarButton, token) {
                    let args: ReloadConfigCmdArgs = ReloadConfigCmdArgs(rawArgs: []).copy(\.warningsAsErrors, warningsAsErrors)
                    _ = await reloadConfig_nonCancellable(args: args)
                }
            }
        }.keyboardShortcut("R", modifiers: .command)
        switch showShortcutGroup {
            case true: shortcutGroup(label: Text("⌘ R"), content: button)
            case false: button
        }
    }
}

func shortcutGroup(label: some View, content: some View) -> some View {
    GroupBox {
        VStack(alignment: .trailing, spacing: 6) {
            label
                .foregroundStyle(Color.secondary)
            content
        }
    }
}

func getTextEditorToOpenConfig() -> URL {
    NSWorkspace.shared.urlForApplication(toOpen: findCustomConfigUrl().urlOrNil ?? defaultConfigUrl)?
        .takeIf { $0.lastPathComponent != "Xcode.app" } // Blacklist Xcode. It is too heavy to open plain text files
        ?? URL(filePath: "/System/Applications/TextEdit.app")
}
