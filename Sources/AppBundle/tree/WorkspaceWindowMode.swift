import AppKit
import Common

/// One user-facing selection. Keep the existing mode and split style on disk
/// so upgrades and legacy two-way layout commands retain their semantics.
enum WorkspaceLayout: String, CaseIterable, Sendable {
    case dwindle, floating, scrolling

    init(mode: WorkspaceWindowMode, style: TilingStyle) {
        self = mode == .floating ? .floating : (style == .scrolling ? .scrolling : .dwindle)
    }

    var title: String { rawValue.capitalized }
    var next: Self {
        switch self {
            case .dwindle: .floating
            case .floating: .scrolling
            case .scrolling: .dwindle
        }
    }
    var symbol: String {
        switch self {
            case .dwindle: "rectangle.split.2x1"
            case .floating: "macwindow.on.rectangle"
            case .scrolling: "rectangle.split.3x1"
        }
    }
}

/// Workspace policy, independent of the tiling tree's orientation/layout.
enum WorkspaceWindowMode: String, CaseIterable, Hashable {
    case tiling
    case floating

    var title: String { rawValue.capitalized }
}

extension Workspace {
    @MainActor var arrangement: WorkspaceLayout { WorkspaceLayout(mode: windowMode, style: tilingStyle) }

    @MainActor func setArrangement(_ value: WorkspaceLayout) async throws {
        if let style = TilingStyle(rawValue: value.rawValue) { tilingStyle = style }
        let mode: WorkspaceWindowMode = value == .floating ? .floating : .tiling
        if mode != windowMode { try await setWindowMode(mode) }
    }

    @MainActor
    func setWindowMode(_ mode: WorkspaceWindowMode) async throws {
        if mode == .floating, windowMode == .tiling {
            splitsBeforeFloating = FrozenContainer(rootTilingContainer)
        }
        windowMode = mode
        if !isUnitTest {
            var modes = UserDefaults.standard.dictionary(forKey: "workspaceWindowModes") as? [String: String] ?? [:]
            modes[name] = mode.rawValue
            UserDefaults.standard.set(modes, forKey: "workspaceWindowModes")
        }
        switch mode {
            case .floating:
                floatTiledWindows()
            case .tiling:
                let recent = mostRecentWindowRecursive
                for window in floatingWindowsContainer.allLeafWindowsRecursive {
                    window.lastFloatingSize = (try? await window.getAxSize(.nonCancellable)) ?? window.lastFloatingSize
                    try await window.relayoutWindow(on: self, .nonCancellable, forceTile: true)
                }
                // Restore only if all window slots still match after floating.
                splitsBeforeFloating?.restore(on: self)
                splitsBeforeFloating = nil
                if recent?.nodeWorkspace === self { recent?.markAsMostRecentChild() }
        }
    }

    /// Also covers windows moved here, restored from native states, or tiled by callbacks.
    @MainActor
    func floatTiledWindows() {
        guard windowMode == .floating else { return }
        for window in rootTilingContainer.allLeafWindowsRecursive {
            window.isFullscreen = false
            window.bindAsFloatingWindow(to: self)
            if let size = window.lastFloatingSize { window.setAxFrame(nil, size) }
        }
    }
}
