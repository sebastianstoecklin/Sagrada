import AppKit

/// Observe, never intercept: let the app handle close, save prompts and cancellation.
@MainActor enum RedClose {
    struct Hit: Sendable {
        let pid: pid_t
        let window: CGWindowID
        let button: CGRect
        let windows: Set<CGWindowID>
    }

    private static var press: Task<Hit?, Never>?
    private static var pending: Task<Void, Never>?

    static func mouseDown(at point: CGPoint) {
        press?.cancel()
        press = nil
        guard enabled else { return }
        press = Task { await hitTest(at: point) }
    }

    static func mouseUp(at point: CGPoint) {
        guard let click = press else { return }
        press = nil
        Task {
            guard let hit = await click.value, hit.button.contains(point), enabled,
                  let app = NSRunningApplication(processIdentifier: hit.pid),
                  app.activationPolicy == .regular, app != .current, !app.isTerminated,
                  let id = app.bundleIdentifier, id != "com.apple.finder",
                  !config.desktop.onlyLastWindow || hit.windows.count == 1 else { return }
            pending?.cancel()
            pending = Task {
                // Require two consistent observations. A transient empty list during
                // a native tab switch must not be interpreted as the last window.
                var previous: Set<CGWindowID>?
                for delay in [200, 200, 350, 500, 750] {
                    do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
                    guard enabled, !app.isTerminated, let current = await windowIDs(hit.pid),
                          !Task.isCancelled, !app.isTerminated, enabled else { return }
                    if current == previous && shouldQuit(hit, remaining: current, onlyLast: config.desktop.onlyLastWindow) {
                        _ = app.terminate() // Normal quit, never force-quit.
                        return
                    }
                    previous = current
                }
            }
        }
    }

    private static var enabled: Bool {
        config.desktop.quitOnRedClose && TrayMenuModel.shared.isEnabled && !serverArgs.isReadOnly
    }

    nonisolated static func shouldQuit(_ hit: Hit, remaining: Set<CGWindowID>, onlyLast: Bool) -> Bool {
        guard hit.windows.contains(hit.window), !remaining.contains(hit.window),
              remaining == hit.windows.subtracting([hit.window]) else { return false }
        return !onlyLast || remaining.isEmpty
    }

    @concurrent private static func hitTest(at point: CGPoint) async -> Hit? {
        let system = AXUIElementCreateSystemWide()
        var element: AXUIElement?
        guard !Task.isCancelled,
              unsafe AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &element) == .success,
              let element, !Task.isCancelled else { return nil }
        AXUIElementSetMessagingTimeout(element, 0.25)
        guard element.get(Ax.subroleAttr) == kAXCloseButtonSubrole,
              element.get(Ax.enabledAttr) == true,
              let origin = element.get(Ax.topLeftCornerAttr), let size = element.get(Ax.sizeAttr),
              let window = element.get(Ax.parentWindowRecursive), window.get(Ax.subroleAttr) == kAXStandardWindowSubrole,
              window.get(Ax.closeButtonAttr)?.cast == element,
              let number = window.containingWindowId() else { return nil }
        let button = CGRect(origin: origin, size: size)
        var pid: pid_t = 0
        guard button.contains(point), unsafe AXUIElementGetPid(window, &pid) == .success, pid > 0,
              let windows = await windowIDs(pid), windows.contains(number) else { return nil }
        return Hit(pid: pid, window: number, button: button, windows: windows)
    }

    // Don't filter out minimized windows, windows on other desktops, or unknown
    // elements. If an app cannot provide a reliable list, leave it running.
    @concurrent private static func windowIDs(_ pid: pid_t) async -> Set<CGWindowID>? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var raw: CFTypeRef?
        guard unsafe AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &raw) == .success,
              let windows = raw as? [AXUIElement] else { return nil }
        var ids = Set<CGWindowID>()
        for window in windows {
            guard let id = window.containingWindowId() else { return nil }
            ids.insert(id)
        }
        return ids
    }
}
