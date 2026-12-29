import AppKit
import Common

struct LayoutCommand: Command {
    let args: LayoutCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = true

    func run(_ env: CmdEnv, _ io: CmdIo) async -> BinaryExitCode {
        if args.forNextDetectedWindow {
            if let it = args.toggleBetween.val.singleOrNil() {
                global_layoutForNextDetectedWindow = it
                return .succ
            } else {
                return .fail(io.err(bugPrompt()))
            }
        }
        guard let target = args.resolveTargetOrReportError(env, io) else { return .fail }

        if args.toggleBetween.val == [.cycle] {
            do {
                try await target.workspace.setArrangement(target.workspace.arrangement.next)
                return .succ
            } catch {
                return .fail(io.err("Could not change workspace layout: \(error)"))
            }
        }

        let styles = args.toggleBetween.val.compactMap { TilingStyle(rawValue: $0.rawValue) }
        if let first = styles.first {
            let workspace = target.workspace
            let next = styles.first { $0 != workspace.tilingStyle } ?? first
            if next == workspace.tilingStyle && args.failIfNoop { return .fail }
            workspace.tilingStyle = next
            return .succ
        }

        // Workspace-wide policy: works even when the workspace is empty.
        if args.root && args.toggleBetween.val.allSatisfy({ $0 == .tiling || $0 == .floating }) {
            let workspace = target.workspace
            let requested = args.toggleBetween.val.first { $0.rawValue != workspace.windowMode.rawValue }
                ?? args.toggleBetween.val.first.orDie()
            let mode: WorkspaceWindowMode = requested == .floating ? .floating : .tiling
            if mode == workspace.windowMode && args.failIfNoop { return .fail }
            do {
                try await workspace.setWindowMode(mode)
                return .succ
            } catch {
                return .fail(io.err("Could not change workspace layout: \(error)"))
            }
        }

        let node: ConventionalWindowParentCases
        switch args.root ? nil : target.windowOrNil {
            case let window?:
                switch window.windowParentCases {
                    case .floatingWindowsContainer(let it):
                        node = .floatingWindowsContainer(it)
                    case .tilingContainer(let it):
                        node = .tilingContainer(it)
                    case .macosFullscreenWindowsContainer,
                         .macosHiddenAppsWindowsContainer,
                         .macosMinimizedWindowsContainer:
                        let msg = "Can't change layout for macOS minimized, fullscreen windows or windows or hidden apps. " +
                            "This behavior is subject to change"
                        return .fail(io.err(msg))
                    case .unbound, .macosPopupWindowsContainer:
                        return .fail(io.err(bugPrompt()))
                }
            case nil:
                node = .tilingContainer(target.workspace.rootTilingContainer)
        }

        let targetDescription = args.toggleBetween.val.first(where: { !node.matchesDescription($0) })
            ?? args.toggleBetween.val.first.orDie()
        if node.matchesDescription(targetDescription) {
            switch args.failIfNoop {
                case true: return .fail
                case false:
                    let msg = "Already in the requested \(targetDescription.rawValue) mode. " +
                        "Tip: use --fail-if-noop to exit with non-zero exit code"
                    return .succ(io.err(msg))
            }
        }
        switch targetDescription {
            case .dwindle, .scrolling, .cycle: return .fail
            case .h_tiles:
                return changeTilingLayout(io, targetLayout: .tiles, targetOrientation: .h, node: node)
            case .v_tiles:
                return changeTilingLayout(io, targetLayout: .tiles, targetOrientation: .v, node: node)
            case .tiles:
                return changeTilingLayout(io, targetLayout: .tiles, targetOrientation: nil, node: node)
            case .horizontal:
                return changeTilingLayout(io, targetLayout: nil, targetOrientation: .h, node: node)
            case .vertical:
                return changeTilingLayout(io, targetLayout: nil, targetOrientation: .v, node: node)
            case .tiling:
                guard let window = target.windowOrNil else { return .fail(io.err(noWindowIsFocused)) }
                switch node {
                    case .tilingContainer:
                        return .succ // Nothing to do
                    case .floatingWindowsContainer(let container):
                        if let rect = try? await window.getAxRect(.nonCancellable) {
                            window.lastFloatingSize = rect.size
                            if !rect.axFrame.isEmpty { window.lastManualFloatingFrame = rect.axFrame }
                        }
                        guard let workspace = container.nodeWorkspace else { return .fail(io.err(bugPrompt())) }
                        do {
                            try await window.relayoutWindow(on: workspace, .nonCancellable, forceTile: true)
                        } catch {
                            return .fail(io.err(bugPrompt()))
                        }
                        return .succ
                }
            case .floating:
                guard let window = target.windowOrNil else { return .fail(io.err(noWindowIsFocused)) }
                let workspace = target.workspace
                let bounds = workspace.workspaceMonitor.visibleRect.axFrame
                let frame = window.lastManualFloatingFrame?.fitted(to: bounds) ?? initialFloatingFrame(
                    saved: window.lastFloatingSize, tiled: window.lastAppliedLayoutPhysicalRect?.axFrame, bounds: bounds,
                )
                window.bindAsFloatingWindow(to: workspace)
                window.lastFloatingSize = frame.size
                window.setAxFrame(frame.origin, frame.size)
                return .succ
        }
    }
}

func initialFloatingFrame(saved: CGSize?, tiled: CGRect?, bounds: CGRect) -> CGRect {
    var size = saved ?? .zero
    let sameAsTile = tiled.map { abs($0.width - size.width) < 1 && abs($0.height - size.height) < 1 } ?? false
    if size.width <= 0 || size.height <= 0 || sameAsTile || (size.width >= bounds.width * 0.97 && size.height >= bounds.height * 0.97) {
        size = CGSize(width: (bounds.width * 0.8).rounded(), height: (bounds.height * 0.8).rounded())
    }
    return CGRect(x: (bounds.midX - size.width / 2).rounded(), y: (bounds.midY - size.height / 2).rounded(), width: size.width, height: size.height).fitted(to: bounds)
}

@MainActor var global_layoutForNextDetectedWindow: LayoutCmdArgs.LayoutDescription? = nil

@MainActor private func changeTilingLayout(
    _ io: CmdIo,
    targetLayout: Layout?,
    targetOrientation: Orientation?,
    node: ConventionalWindowParentCases,
) -> BinaryExitCode {
    switch node {
        case .floatingWindowsContainer:
            return .fail(io.err("The window is non-tiling"))
        case .tilingContainer(let parent):
            let targetOrientation = targetOrientation ?? parent.orientation
            let targetLayout = targetLayout ?? parent.layout
            parent.layout = targetLayout
            parent.changeOrientation(targetOrientation)
            return .succ
    }
}

extension ConventionalWindowParentCases {
    fileprivate func matchesDescription(_ layout: LayoutCmdArgs.LayoutDescription) -> Bool {
        return switch layout {
            case .dwindle, .scrolling, .cycle: false // Handled at workspace level
            case .tiles:       tilingContainerOrNil?.layout == .tiles
            case .horizontal:  tilingContainerOrNil?.orientation == .h
            case .vertical:    tilingContainerOrNil?.orientation == .v
            case .h_tiles:     tilingContainerOrNil.map { $0.layout == .tiles && $0.orientation == .h } == true
            case .v_tiles:     tilingContainerOrNil.map { $0.layout == .tiles && $0.orientation == .v } == true
            case .tiling:      tilingContainerOrNil != nil
            case .floating:    floatingWindowsContainerOrNil != nil
        }
    }
}
