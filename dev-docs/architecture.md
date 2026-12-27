# Architecture

Sagrada consists of a macOS menu bar app and a command-line client. The Swift package contains the implementation; Xcode packages the app, localized resources, privacy declarations and notices.

| Area | Responsibility |
| --- | --- |
| `Sources/SagradaApp` | SwiftUI entry point and application delegate |
| `Sources/AppBundle` | Window management, configuration, commands, preferences and utilities |
| `Sources/Common` | Shared arguments, protocol types and formatting |
| `Sources/Cli` | Command-line parsing and client transport |
| `Sources/PrivateApi` | Accessibility window IDs and optional system geometry, gesture and process information |
| `Sources/AppBundleTests` | Model, configuration, command and view tests |
| `docs` / `website` | User and command reference / public static site |

## Window lifecycle

The app waits for Accessibility access before starting its socket and observers. Accessibility and workspace notifications feed `layout/refresh.swift`. Refresh reconciles native windows with the tree, updates focus, normalizes containers and computes the layout. Tiled windows split the focused tile by default. Floating windows live in a separate container. The menu bar and overlays display the resulting state.

`workspace/WindowJournal.swift` keeps off-screen recovery separate from optional layout memory. A failed parking write must not move a window off-screen. Restore a split tree only if every slot can be matched; ambiguous app or title matches should not move windows.

## Commands and configuration

The CLI talks to the app through a Unix socket identified by the bundle ID (`com.sebastianstoecklin.sagrada`, plus `.debug` for debug builds). The client parses arguments and handles help locally. The server validates and executes the command, then returns stdout, stderr and the exit code. Selected read-only queries use a model snapshot instead of triggering a new layout.

Command changes typically touch `Sources/Common/cmdArgs`, `Sources/AppBundle/command`, tests, `grammar/commands-bnf-grammar.txt` and the corresponding `docs/aerospace-*.adoc` reference. Regenerate help when changing command syntax.

`config/ConfigFile.swift` resolves the active TOML file. `config/parseConfig.swift` validates its contents. Graphical edits use `workspace/SettingsDocument.swift` to replace individual assignments instead of serializing the entire model. Apply checks for external edits, writes a backup, saves atomically and reloads. Per-workspace live modes and session-only controls are not configuration drafts.

## Native integrations

Use public AppKit and SwiftUI APIs where possible. Optional private APIs are loaded at runtime: window corners fall back to a version-specific radius, and direct three-finger input falls back to AppKit. Event monitors must be removed when disabled. HUDs share a glass surface and accessibility fallbacks. See [manual checks](development.md#manual-checks) for behavior that requires a real desktop.
