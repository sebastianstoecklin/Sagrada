import AppKit
import Common
import Speech
import SwiftUI

@MainActor struct SettingsPane: View {
    let page: SettingsPage
    @Environment(\.locale) private var interfaceLocale
    @ObservedObject var settings: WorkspacePreferences
    @ObservedObject var draft: SettingsDraft
    @ObservedObject private var tray = TrayMenuModel.shared
    @ObservedObject private var helpers = DesktopHelpers.shared
    @ObservedObject private var screenshots = Screenshots.shared
    @ObservedObject private var reverser = ScrollReverser.shared
    @ObservedObject private var scripts = ScriptManager.shared
    @State private var forget = false
    @State private var remap = false
    @State private var editValue: ValueEdit?
    private var doc: SettingsDocument { draft.document }

    var body: some View {
        Form {
            switch page {
                case .general: general
                case .appearance: appearance
                case .layout: layout
                case .workspaces: workspaces
                case .input: input
                case .speech: dictation
                case .tools: utilities
                case .tasks: tasks
                case .rules: rules
                default: EmptyView()
            }
        }.formStyle(.grouped).scrollContentBackground(.hidden).toggleStyle(.switch).id(page)
            .sheet(item: $editValue) { item in ValueEditor(draft: draft, item: item) }
    }

    private func flag(_ section: String, _ key: String, _ fallback: Bool) -> Binding<Bool> {
        Binding(get: { draft.document.value(section, key, String(fallback)) == "true" }, set: { draft.put(section, key, String($0)) })
    }
    private func bool(_ name: String, _ key: String, _ section: String = "", fallback: Bool = false) -> some View {
        Toggle(LocalizedStringKey(name), isOn: flag(section, key, fallback))
    }
    private func string(_ section: String, _ key: String, _ fallback: String = "") -> Binding<String> {
        Binding(get: { draft.document.value(section, key, fallback) }, set: { draft.put(section, key, SettingsDocument.quoted($0)) })
    }
    private func number(_ title: String, _ key: String, section: String = "", fallback: Int = 0) -> some View {
        let raw = doc.value(section, key, String(fallback))
        return Group {
            if let value = Int(raw) {
                HStack {
                    Stepper("\(InterfaceStrings.text(title)) · \(value) pt", value: Binding(get: { value }, set: { draft.put(section, key, String($0)) }), in: 0...max(value, 200))
                    if section == "gaps" {
                        Button { editValue = ValueEdit(label: title, section: section, key: key, raw: raw) } label: { Image(systemName: "display.2") }.help("Set spacing per display")
                    }
                }
            } else { field(title, section, key) }
        }
    }
    private func field(_ title: String, _ section: String, _ key: String, fallback: String = "") -> some View {
        let raw = doc.field(section, key)?.value ?? fallback
        let item = ValueEdit(label: title, section: section, key: key, raw: raw)
        return Button { editValue = item } label: {
            HStack {
                Text(LocalizedStringKey(title))
                Spacer()
                Text(item.summary).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).frame(maxWidth: 255, alignment: .trailing)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func mapRows(_ name: String, _ section: String) -> some View {
        Section(LocalizedStringKey(name)) {
            ForEach(doc.fields.filter { $0.section == section }) { row in field(row.key, section, row.key) }
            Button("Add entry…") { editValue = ValueEdit(label: name, section: section, key: "", raw: "") }
        }
    }
    @ViewBuilder private var general: some View {
        Section("Language") {
            Picker("Interface language", selection: string("desktop", "interface-language", "system")) {
                ForEach(InterfaceLanguage.allCases, id: \.rawValue) { language in
                    Text(language == .system ? InterfaceStrings.text(language.displayName) : language.displayName).tag(language.rawValue)
                }
            }
            Text("Apply changes the display language only. Dictation has its own language setting.").font(.caption).foregroundStyle(.secondary)
        }
        Section("Startup") {
            bool("Start at login", "start-at-login")
            bool("Reload configuration when the file changes", "auto-reload-config")
            bool("Automatically unhide apps", "automatically-unhide-macos-hidden-apps")
            field("Startup commands", "", "after-startup-command", fallback: "[]")
        }
        Section("Closing windows") {
            let quit = flag("desktop", "quit-on-red-close", true)
            Toggle("Quit apps with the red close button", isOn: quit)
            bool("Only when closing the last window", "quit-only-last-window", "desktop", fallback: true).disabled(!quit.wrappedValue)
            Text("Applies to standard app windows, not Finder or ⌘W. Pinned apps stay in the Dock.").font(.caption).foregroundStyle(.secondary)
        }
        Section("Keyboard layout") {
            Picker("Key mapping", selection: string("key-mapping", "preset", "qwerty")) {
                ForEach(KeyMapping.Preset.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0.rawValue) }
            }
        }
        mapRows("Custom key codes", "key-mapping.key-notation-to-key-code")
        Section("Window memory") {
            bool("Remember workspaces, splits and floating frames", "remember-windows", "desktop", fallback: settings.memory)
            bool("Keep tile positions on native tab changes", "stable-tabs", "desktop", fallback: settings.stableTabs)
            Text("Placement data and title fingerprints stay on this Mac. Turning memory off clears saved placements.").font(.caption).foregroundStyle(.secondary)
            Button("Forget saved placements…") { forget = true }
                .confirmationDialog("Forget saved placements?", isPresented: $forget) {
                    Button("Forget", role: .destructive) { WindowJournal.shared.forget() }
                }
        }
        Section("Crash recovery") {
            Label(WindowJournal.shared.error ?? InterfaceStrings.text("Original frames are saved before windows move off screen."), systemImage: "shield.lefthalf.filled")
        }
    }

    private var ringWidth: Int { Int(doc.value("borders", "width")) ?? 2 }
    private var ringEnabled: Bool { flag("borders", "enabled", false).wrappedValue }
    private var ringColor: Binding<Color> {
        Binding(get: {
            let argb = UInt32(draft.document.value("borders", "active-color", "0xffe2e2e3").dropFirst(2), radix: 16) ?? 0xffe2e2e3
            func c(_ shift: Int) -> Double { Double((argb >> shift) & 255) / 255 }
            return Color(.sRGB, red: c(16), green: c(8), blue: c(0), opacity: c(24))
        }, set: { color in
            guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
            let bytes = [rgb.alphaComponent, rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
            let hexColor = "0x" + bytes.map { value in
                let hex = String(Int((min(1, max(0, value)) * 255).rounded()), radix: 16)
                return hex.count == 1 ? "0" + hex : hex
            }.joined()
            string("borders", "active-color").wrappedValue = hexColor
        })
    }
    @ViewBuilder private var appearance: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18).fill(LinearGradient(colors: [.indigo, .teal.opacity(0.7), .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
            HStack(spacing: 10) {
                ForEach(0..<2, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 9).fill(.ultraThinMaterial).frame(width: 94, height: 66)
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(i == 0 && ringEnabled ? ringColor.wrappedValue : Color.clear, lineWidth: CGFloat(min(10, ringWidth))))
                        .overlay(alignment: .topLeading) { HStack(spacing: 3) { ForEach(0..<3, id: \.self) { _ in Circle().fill(.white.opacity(0.7)).frame(width: 5, height: 5) } }.padding(9) }
                }
            }.offset(y: -15)
            WorkspaceHUD(items: (1...5).map { .init(id: String($0), occupied: $0 < 4) }, selected: "2", floating: false, count: 2).scaleEffect(0.78).offset(y: 36)
        }.frame(height: 154).listRowInsets(EdgeInsets())
        Section("Focus border · Tiling only") {
            bool("Show focus border", "enabled", "borders")
            Stepper("Width · \(ringWidth) pt", value: Binding(get: { ringWidth }, set: { draft.put("borders", "width", String($0)) }), in: 0...100)
            ColorPicker("Color", selection: ringColor)
            Text("Corners follow the focused window automatically.").font(.caption).foregroundStyle(.secondary)
            TextField("Exclude apps", text: string("borders", "blacklist"), prompt: Text("Finder, Preview"))
            TextField("Only include", text: string("borders", "whitelist"), prompt: Text("All apps"))
            Button("Reset color and width") { draft.put("borders", "width", "2"); string("borders", "active-color").wrappedValue = "0xffe2e2e3" }
        }
        Section("Workspace HUD") {
            bool("Show when switching workspaces", "show-hud", "desktop", fallback: settings.hud)
            Picker("Position", selection: flag("desktop", "hud-at-top", settings.hudTop)) { Text("Top").tag(true); Text("Bottom").tag(false) }.pickerStyle(.segmented)
            let duration = Double(doc.value("desktop", "hud-duration-ms")).map { $0 / 1000 } ?? settings.hudDuration
            Slider(value: Binding(get: { duration }, set: { draft.put("desktop", "hud-duration-ms", String(Int(($0 * 1000).rounded()))) }), in: 0.5...3, step: 0.1) { Text("Duration · \(duration, specifier: "%.1f") s").monospacedDigit() }
            Button("Preview HUD") { WorkspaceOverlays.shared.showHUD(focus.workspace, top: flag("desktop", "hud-at-top", settings.hudTop).wrappedValue, duration: duration) }
        }
    }
    @ViewBuilder private var layout: some View {
        Section("Tiling") {
            Picker("Default layout", selection: string("", "default-tiling-style", "dwindle")) {
                ForEach(TilingStyle.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0.rawValue) }
            }
            Picker("Orientation", selection: string("", "default-root-container-orientation", "auto")) {
                Text("Automatic").tag("auto"); Text("Horizontal").tag("horizontal"); Text("Vertical").tag("vertical")
            }
            bool("Flatten redundant containers", "enable-normalization-flatten-containers", fallback: true)
            bool("Alternate nested split direction", "enable-normalization-opposite-orientation-for-nested-containers", fallback: true)
        }
        Section("Gaps") {
            GapPreview(document: doc)
            ForEach(["inner.horizontal", "inner.vertical", "outer.left", "outer.top", "outer.right", "outer.bottom"], id: \.self) { key in
                number(key.replacingOccurrences(of: ".", with: " ").capitalized, key, section: "gaps")
            }
        }
    }
    @ViewBuilder private var workspaces: some View {
        Section("Workspace modes · live") {
            ForEach(tray.workspaces, id: \.name) { row in
                Picker("\(row.name)\(row.suffix)", selection: Binding(get: { row.windowMode }, set: { value in
                    workspaceAction { try await Workspace.get(byName: row.name).setWindowMode(value) }
                })) {
                    ForEach(WorkspaceWindowMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).disabled(!tray.isEnabled)
            }
            Text("Mode changes take effect immediately and are remembered for each workspace.").font(.caption).foregroundStyle(.secondary)
        }
        Section("Tiling layout · live") {
            ForEach(tray.workspaces, id: \.name) { row in
                Picker(row.name, selection: Binding(get: { row.tilingStyle }, set: { style in
                    workspaceAction { Workspace.get(byName: row.name).tilingStyle = style }
                })) {
                    ForEach(TilingStyle.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }.pickerStyle(.segmented).disabled(!tray.isEnabled)
            }
        }
        Section("Always visible") {
            field("Persistent workspaces", "", "persistent-workspaces", fallback: "['1', '2', '3', '4', '5']")
        }
        mapRows("Display assignments", "workspace-to-monitor-force-assignment")
        Section("Scratchpad") {
            bool("Enable scratchpad shortcuts", "scratchpad-shortcuts", "desktop", fallback: settings.scratchKeys)
            Text("Use the Scratchpad menu to store a window or bring it back. Change the key combinations in Shortcuts → Utilities.").font(.caption).foregroundStyle(.secondary)
        }
    }
    @ViewBuilder private var input: some View {
        Section("Pointer") { bool("Focus follows mouse", "enabled", "focus-follows-mouse") }
        Section("Mouse wheel") {
            bool("Reverse scrolling", "enabled", "scroll-reverser", fallback: true)
            bool("Vertical axis", "reverse-vertical", "scroll-reverser", fallback: true)
            bool("Horizontal axis", "reverse-horizontal", "scroll-reverser")
            if let error = reverser.errorMessage {
                Text(error).foregroundStyle(.red)
                Button("Check permissions") { reverser.requestPermissionsAndRetry() }
            }
        }
        Section("Trackpad") {
            let swipe = flag("desktop", "workspace-swipe", settings.swipe)
            Toggle("Switch workspaces with horizontal swipes", isOn: swipe)
            bool("Skip empty workspaces", "skip-empty", "desktop", fallback: settings.skipEmpty).disabled(!swipe.wrappedValue)
            bool("Reverse direction", "reverse-swipe", "desktop", fallback: settings.reverseSwipe).disabled(!swipe.wrappedValue)
            Text("Swipe horizontally with three fingers, or hold Control and scroll sideways with two. Set macOS full-screen app switching to four fingers to avoid conflicts.").font(.caption).foregroundStyle(.secondary)
            if settings.swipe {
                Label(WorkspaceSwipe.shared.hasDirectInput ? "Three-finger detection active" : "Using macOS swipe events", systemImage: "hand.draw")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button("Trackpad settings…") { openSettings("com.apple.Trackpad-Settings.extension") }
        }
    }
    @ViewBuilder private var dictation: some View {
        Section("Apple Speech") {
            bool("Dictation", "enabled", "dictation", fallback: true)
            Text("Hold to dictate, or double-tap for continuous input and press once to stop. Continuous input follows focus across windows and skips detected password fields. Requires a local speech model on macOS 26+.").font(.caption).foregroundStyle(.secondary)
            Picker("Language", selection: string("dictation", "language", "system")) {
                Text("System language").tag("system")
                let codes = Set(SFSpeechRecognizer.supportedLocales().map { $0.identifier(.bcp47) } + [doc.value("dictation", "language", "system")]).subtracting(["system"])
                ForEach(codes.sorted(), id: \.self) { code in Text(interfaceLocale.localizedString(forIdentifier: code) ?? code).tag(code) }
            }
            bool("On-device recognition only", "on-device-only", "dictation", fallback: true)
            Text("If disabled, Apple Speech may send audio to Apple. The shortcut is editable under Shortcuts → Utilities.").font(.caption).foregroundStyle(.secondary)
        }
        Section("Audio input") {
            Button("Select system microphone…") { openSettings("com.apple.Sound-Settings.extension?input") }
            Button("Microphone permissions…") { openSettings("com.apple.preference.security?Privacy_Microphone") }
            Button("Speech recognition permissions…") { openSettings("com.apple.preference.security?Privacy_SpeechRecognition") }
        }
    }
    private func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:" + pane) { NSWorkspace.shared.open(url) }
    }
    @ViewBuilder private var utilities: some View {
        Section("Keep awake · this session") {
            Picker("Prevent sleep", selection: Binding(get: { helpers.caffeinateMode }, set: { helpers.setCaffeinate($0) })) {
                ForEach(DesktopHelpers.CaffeinateMode.allCases) { Text($0.rawValue).tag($0) }
            }
            if let error = helpers.errorMessage { Text(error).foregroundStyle(.red) }
        }
        Section("Screenshots") {
            ForEach(Screenshots.Capture.allCases) { capture in
                Button(InterfaceStrings.text(capture.rawValue)) { NSApp.keyWindow?.orderOut(nil); screenshots.captureAfterMenuCloses(capture) }
            }
            Button(InterfaceStrings.text(Screenshots.remapTitle)) { remap = true }.confirmationDialog(InterfaceStrings.text("Change system-wide screenshot shortcuts?"), isPresented: $remap) {
                Button(InterfaceStrings.text("Change macOS shortcuts")) { screenshots.remapToControlShift() }
            }
            if let error = screenshots.errorMessage { Text(error).foregroundStyle(.red) }
        }
        Section("Permissions") { Button("Accessibility settings…") { openSettings("com.apple.preference.security?Privacy_Accessibility") } }
    }
    @ViewBuilder private var tasks: some View {
        Section("Automation") {
            Button("Add task…") {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = false
                guard panel.runModal() == .OK, let url = panel.url else { return }
                draft.text += "\n[[tasks]]\nname = \(SettingsDocument.quoted(url.deletingPathExtension().lastPathComponent))\nscript = \(SettingsDocument.quoted(url.path))\nschedule = 'manual'\n"
            }
            Button("Show logs…") { scripts.showLogs() }
            Text("Choose a trusted program and decide when it should run. Changes take effect after Apply.").font(.caption).foregroundStyle(.secondary)
        }
        ForEach(doc.order.filter { $0.hasPrefix("tasks#") }, id: \.self) { section in
            Section(doc.value(section, "name", "Task")) {
                TextField("Name", text: string(section, "name"))
                TextField("Script", text: string(section, "script"))
                TaskTriggerEditor(draft: draft, section: section)
                HStack {
                    if let job = scripts.jobs.first(where: { $0.name == doc.value(section, "name") }) {
                        Button(scripts.title(job)) { scripts.toggle(job) }.disabled(draft.dirty)
                    }
                    Spacer()
                    Button("Remove", role: .destructive) { draft.text = doc.removingTable(section) }
                }
            }
        }
    }
    @ViewBuilder private var rules: some View {
        Section("Window detection") {
            Button("Add rule") { draft.text += "\n[[on-window-detected]]\nif.app-id = 'com.apple.finder'\nrun = 'layout floating'\n" }
            Text("Rules run from top to bottom. Match an app, window title or workspace, then choose what happens.").font(.caption).foregroundStyle(.secondary)
        }
        ForEach(doc.order.filter { $0.hasPrefix("on-window-detected#") }, id: \.self) { section in
            Section("Rule " + String(section.split(separator: "#").last ?? "")) {
                ForEach(doc.fields.filter { $0.section == section && $0.key != "check-further-callbacks" }) { row in field(ValueEdit.labels[row.key] ?? row.key, section, row.key) }
                bool("Continue matching", "check-further-callbacks", section)
                HStack {
                    Button("Add condition…") { editValue = ValueEdit(label: "Condition", section: section, key: "", raw: "") }
                        .disabled(doc.field(section, "if") != nil || ValueEdit.conditions.allSatisfy { doc.field(section, $0) != nil })
                    Spacer()
                    Button("Remove rule", role: .destructive) { draft.text = doc.removingTable(section) }
                }
            }
        }
        Section("Event actions") {
            ForEach(["on-focus-changed", "on-mode-changed", "on-focused-monitor-changed", "exec-on-workspace-change"], id: \.self) { field(ValueEdit.labels[$0] ?? $0, "", $0) }
        }
        Section("Command environment") {
            bool("Inherit environment variables", "inherit-env-vars", "exec", fallback: true)
        }
        mapRows("Environment overrides", "exec.env-vars")
    }
}
