import Foundation

struct LayoutMemory: Equatable, Codable {
    var windows: [WindowRecord] = []
    var layouts: [String: FrozenContainer] = [:]
}

extension FrozenContainer {
    /// Restore only a complete, unambiguous layout. Never detach a live window
    /// until all nodes and all weights in the persisted tree have been checked.
    @MainActor @discardableResult
    func restore(on workspace: Workspace) -> Bool {
        guard workspace.windowMode == .tiling else { return false }
        let root = workspace.rootTilingContainer
        let windows = root.allLeafWindowsRecursive
        var live: [UUID: Window] = [:]
        for window in windows {
            guard live.updateValue(window, forKey: window.slot) == nil else { return false }
        }
        var available = Set(live.keys)
        guard validate(&available), available.isEmpty else { return false }
        let recent = root.mostRecentWindowRecursive
        for window in windows { window.unbindFromParent() }
        for child in root.children { child.unbindFromParent() }
        root.changeOrientation(orientation)
        root.layout = layout
        fill(root, live)
        recent?.markAsMostRecentChild()
        return true
    }

    private func validate(_ available: inout Set<UUID>) -> Bool {
        guard weight.isFinite, weight > 0, !children.isEmpty else { return false }
        for child in children {
            switch child {
                case .window(let leaf):
                    guard leaf.weight.isFinite, leaf.weight > 0, available.remove(leaf.slot) != nil else { return false }
                case .container(let node):
                    guard node.validate(&available) else { return false }
            }
        }
        return true
    }

    @MainActor private func fill(_ parent: TilingContainer, _ live: [UUID: Window]) {
        for child in children {
            switch child {
                case .window(let leaf):
                    live[leaf.slot]?.bind(to: parent, adaptiveWeight: leaf.weight, index: INDEX_BIND_LAST)
                case .container(let node):
                    let nested = TilingContainer(parent: parent, adaptiveWeight: node.weight, node.orientation, node.layout, index: INDEX_BIND_LAST)
                    node.fill(nested, live)
            }
        }
    }
}
