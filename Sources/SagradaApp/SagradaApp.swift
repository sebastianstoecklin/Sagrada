import AppBundle
import SwiftUI

// This file is shared between SPM and xcode project

final class SagradaAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !CommandLine.arguments.contains("--check-local-speech") else { return }
        showWorkspaceStatusItem()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWorkspaceStatusItem()
        reopenSettingsIfOpen()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Status-item host windows are replaced during workspace/permission changes.
        // Closing one must never terminate this background window manager.
        false
    }
}

// A disabled MenuBarExtra still registers an anonymous AppKit status item.
// Select the scene graph before launch so that there is exactly one owner.
@main
@MainActor enum SagradaMain {
    static func main() {
        if #available(macOS 14.4, *) {
            SagradaApp.main()
        } else {
            LegacySagradaApp.main()
        }
    }
}

struct SagradaApp: App {
    @NSApplicationDelegateAdaptor(SagradaAppDelegate.self) private var appDelegate
    init() { initAppBundle() }
    var body: some Scene { MessageScene() }
}

private struct LegacySagradaApp: App {
    @NSApplicationDelegateAdaptor(SagradaAppDelegate.self) private var appDelegate
    @StateObject var viewModel = TrayMenuModel.shared
    init() { initAppBundle() }
    var body: some Scene {
        menuBar(viewModel: viewModel)
        MessageScene()
    }
}

private struct MessageScene: Scene {
    @StateObject var messageModel = MessageModel.shared
    @Environment(\.openWindow) var openWindow: OpenWindowAction

    var body: some Scene {
        getMessageWindow(messageModel: messageModel)
            .commands { CommandGroup(replacing: .appTermination) {} }
            .onChange(of: messageModel.message) { message in
                if message != nil {
                    openWindow(id: messageWindowId)
                }
            }
    }
}
