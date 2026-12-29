import AppKit
import Common

/// Only frequent actions live here. Configuration and diagnostics are in Settings.
@MainActor
final class NativeTrayMenu: NSMenu {
    private var actions: [() -> Void] = []

    init(model: TrayMenuModel) {
        super.init(title: "Sagrada")
        autoenablesItems = false
        if model.axPermissionStatus == .granted {
            add("Settings…", to: self, symbol: "gearshape", shortcut: ",") { WorkspacePreferences.shared.open() }
            add("Keyboard Shortcuts…", to: self, symbol: "keyboard") { ShortcutOverview.shared.toggle() }
            add(model.isEnabled ? "Pause Tiling" : "Resume Tiling", to: self, symbol: model.isEnabled ? "pause.circle" : "play.circle") {
                Task { @MainActor in
                    try? await runLightSession(.menuBarButton, .forceRun) {
                        _ = await EnableCommand(args: EnableCmdArgs(rawArgs: [], targetState: .toggle)).run(.defaultEnv, .emptyStdin)
                    }
                }
            }
            addItem(.separator())
            let layout = submenu("Layout", "rectangle.split.2x1", enabled: model.isEnabled)
            let current = focus.workspace
            for choice in WorkspaceLayout.allCases {
                add(choice.title, to: layout, checked: current.arrangement == choice) {
                    workspaceAction { try await current.setArrangement(choice) }
                }
            }
            let workspaces = submenu("Workspaces", "square.grid.2x2", enabled: model.isEnabled)
            for workspace in model.workspaces {
                add("\(workspace.name) · \(workspace.arrangement.title)\(workspace.suffix)", to: workspaces, checked: workspace.isFocused) {
                    workspaceAction { _ = Workspace.get(byName: workspace.name).focusWorkspace() }
                }
            }
            let scratch = submenu("Scratchpad", "macwindow.on.rectangle", enabled: model.isEnabled)
            add("Store Focused Window", to: scratch) { Scratchpad.shared.perform(.assign) }
            if Scratchpad.shared.slot != nil {
                add("Show / Hide", to: scratch) { Scratchpad.shared.perform(.toggle) }
                add("Return to Original Workspace", to: scratch) { Scratchpad.shared.perform(.release) }
            }
        } else {
            add("Grant Accessibility…", to: self, symbol: "accessibility") { openAccessibilitySettings() }
        }
        let screenshots = submenu("Screenshots", "camera.viewfinder")
        for capture in Screenshots.Capture.allCases {
            add(capture.rawValue, to: screenshots) { Screenshots.shared.captureAfterMenuCloses(capture) }
        }
        let manager = ScriptManager.shared
        if !manager.jobs.isEmpty {
            let tasks = submenu("Tasks", "clock")
            for job in manager.jobs { add(manager.title(job), to: tasks) { manager.toggle(job) } }
        }
        let awake = submenu("Keep Awake", "cup.and.saucer")
        for mode in DesktopHelpers.CaffeinateMode.allCases {
            add(mode.rawValue, to: awake, checked: DesktopHelpers.shared.caffeinateMode == mode) {
                DesktopHelpers.shared.setCaffeinate(mode)
            }
        }
        addItem(.separator())
        add("Quit", to: self, symbol: "power", shortcut: "q") {
            terminationHandler?.beforeTermination()
            terminateApp()
        }
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func submenu(_ title: String, _ symbol: String, enabled: Bool = true) -> NSMenu {
        let localized = InterfaceStrings.text(title)
        let menu = NSMenu(title: localized)
        menu.autoenablesItems = false
        let item = NSMenuItem(title: localized, action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        item.submenu = menu
        item.isEnabled = enabled
        addItem(item)
        return menu
    }

    private func add(_ title: String, to menu: NSMenu, checked: Bool = false, symbol: String? = nil, shortcut: String = "", action: @escaping () -> Void) {
        let item = NSMenuItem(title: InterfaceStrings.text(title), action: #selector(invoke(_:)), keyEquivalent: shortcut)
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        item.target = self
        item.tag = actions.count
        item.state = checked ? .on : .off
        actions.append(action)
        menu.addItem(item)
    }

    @objc private func invoke(_ sender: NSMenuItem) {
        guard actions.indices.contains(sender.tag) else { return }
        actions[sender.tag]()
    }
}
