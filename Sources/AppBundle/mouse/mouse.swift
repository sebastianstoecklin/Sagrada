import AppKit

/// Resolve the event recipient before any background AX request. System-wide
/// hit testing can synchronously re-enter our own SwiftUI views off MainActor.
struct ExternalMouseTarget: Sendable {
    let pid: pid_t
    let windowID: CGWindowID?

    init?(pid: pid_t, windowID: CGWindowID?) {
        guard pid > 0, pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        self.pid = pid
        self.windowID = windowID
    }

    @MainActor init?(_ event: NSEvent) {
        guard let cg = event.cgEvent else { return nil }
        let hit = cg.getIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent)
        let number = hit > 0 ? hit : cg.getIntegerValueField(.mouseEventWindowUnderMousePointer)
        let id = number > 0 ? CGWindowID(exactly: number) : nil
        let owner = id.flatMap { Window.get(byId: $0)?.app.pid }
        let recipient = pid_t(exactly: cg.getIntegerValueField(.eventTargetUnixProcessID)) ?? 0
        if recipient > 0, let owner, owner != recipient { return nil }
        self.init(pid: owner ?? recipient, windowID: id)
    }

    func element(at point: CGPoint) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var element: AXUIElement?
        guard !Task.isCancelled,
              unsafe AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &element) == .success,
              let element, !Task.isCancelled else { return nil }
        AXUIElementSetMessagingTimeout(element, 0.25)
        return element
    }
}

@MainActor var currentlyManipulatedWithMouseWindowId: UInt32? = nil
var isLeftMouseButtonDown: Bool { NSEvent.pressedMouseButtons == 1 }

@MainActor
func isManipulatedWithMouse(_ window: Window) async throws -> Bool {
    try await (!window.isHiddenInCorner && // Don't allow to resize/move windows of hidden workspaces
        isLeftMouseButtonDown &&
        (currentlyManipulatedWithMouseWindowId == nil || window.windowId == currentlyManipulatedWithMouseWindowId))
        .andAsync { @Sendable @MainActor in try await getNativeFocusedWindow(.cancellable) == window }
}

/// Same motivation as in monitorFrameNormalized
var mouseLocation: CGPoint { NSEvent.mouseLocation.withYAxisFlipped }
