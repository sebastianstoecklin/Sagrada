# Sagrada development guide

[Build](#build-and-test) · [Architecture](#architecture) · [Manual checks](#manual-checks) · [Release](#package-a-release) · [Contributing](../CONTRIBUTING.md) · [Website](../website/README.md)

## Build and test

Use a Mac with full Xcode 26 or newer, its license accepted and a Swift toolchain compatible with [Package.swift](https://github.com/sebastianstoecklin/Sagrada/blob/main/Package.swift). Run these commands from the repository root:

```sh
swift test
swift build --product sagrada
swift build --product SagradaApp
```

Open `Package.swift` in Xcode for the app library, CLI and tests. The SwiftPM executable does not include the packaged resources. For permissions, speech recognition and localization, build the actual app using the generated Xcode project:

```sh
xcodebuild -project xcode/Sagrada.xcodeproj -scheme Sagrada \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath .build/local-app CODE_SIGN_IDENTITY=- build
open .build/local-app/Build/Products/Release
```

An ad-hoc signature changes on rebuild and can invalidate Accessibility approval. For a stable local identity, use **Keychain Access → Certificate Assistant → Create a Certificate**. Choose **Self-Signed Root**, **Code Signing** and the name `sagrada-codesign-certificate`. If required, set trust for code signing only. Verify with `security find-identity -v -p codesigning`. Keep private keys out of Git. A local certificate is not an Apple Developer ID and does not provide notarization.

## Architecture

| Path | Responsibility |
| --- | --- |
| `Sources/SagradaApp` | SwiftUI entry point and application delegate |
| `Sources/AppBundle` | Window management, configuration, commands, preferences and utilities |
| `Sources/Common` | Shared arguments, protocol types and formatting |
| `Sources/Cli` | Command-line parsing and client transport |
| `Sources/PrivateApi` | Accessibility window IDs and optional geometry, gesture and process information |
| `Sources/AppBundleTests`, `axDumps/` | Unit tests and Accessibility fixtures |
| `xcode/`, `resources/`, `legal/` | App packaging, localized resources and license notices |
| `script/` | Build, generation, testing and distribution scripts |
| `docs/`, `docs/reference/`, `website/` | User guide, inherited AeroSpace reference and public static site |

### Window lifecycle

The app waits for Accessibility access before starting its socket and observers. Accessibility and workspace notifications feed `layout/refresh.swift`. Refresh reconciles native windows with the tree, updates focus, normalizes containers and computes the layout. Tiled windows split the focused tile by default. Floating windows live in a separate container. The menu bar and overlays display the resulting state.

`workspace/WindowJournal.swift` keeps off-screen recovery separate from optional layout memory. A failed parking write must not move a window off-screen. Restore a split tree only if every slot can be matched; ambiguous app or title matches should not move windows.

### Commands and configuration

The CLI talks to the app through a Unix socket identified by the bundle ID (`com.sebastianstoecklin.sagrada`, plus `.debug` for debug builds). The client parses arguments and handles help locally. The server validates and executes the command, then returns stdout, stderr and the exit code. Selected read-only queries use a model snapshot instead of triggering a new layout.

When changing command syntax, update `Sources/Common/cmdArgs`, `Sources/AppBundle/command`, tests, `grammar/commands-bnf-grammar.txt` and the corresponding `docs/reference/aerospace-*.adoc`. Run `./script/generate.sh --ignore-xcodeproj` to regenerate help and descriptions. This also rewrites version and commit metadata with snapshot defaults; review the diff before committing.

`config/ConfigFile.swift` resolves the active TOML file. `config/parseConfig.swift` validates its contents. Graphical edits use `workspace/SettingsDocument.swift` to replace individual assignments instead of serializing the entire model. Apply checks for external edits, writes a backup, saves atomically and reloads. Per-workspace live modes and session-only controls are not configuration drafts.

### Native integrations

Use public AppKit and SwiftUI APIs where possible. Optional private APIs are loaded at runtime: window corners fall back to a version-specific radius, and direct three-finger input falls back to AppKit. Remove event monitors when disabled. HUDs share a glass surface and accessibility fallbacks.

## Manual checks

Do not run two window managers at the same time. Unit tests should never request macOS permissions, run personal startup commands or install event taps. Use a real desktop for these checks:

- Fresh install and signed upgrade: Accessibility, menu strip, settings, app and CLI version agreement.
- Move, swap, float and restore windows across displays. Check red-button close, canceling a save prompt and minimized windows.
- Try trackpad swipes and a discrete wheel mouse separately. Check shortcut conflicts, reduced motion and reduced transparency.
- Test dictation in a non-sensitive editor and terminal. Check model availability, pause/resume, focus changes and safe handling of missing targets. Use synthetic speech for repeatable file tests; never commit recordings or personal configuration.

## Package a release

1. Update `Sources/Common/versionGenerated.swift`, the Xcode marketing version, website download links and `docs/release-notes/<version>.md`. Keep [the XcodeGen template](https://github.com/sebastianstoecklin/Sagrada/blob/main/xcode/project.yml) in sync with project changes. Commit the intended tree.
2. Run `./script/package-signed.sh`. It archives **HEAD**, embeds that commit in both binaries, tests the clean snapshot, builds universal app and CLI binaries, checks signatures, architectures and hashes, and writes the ZIP and SHA-256 file under a unique `.release/publish-*` directory. Override the signing name with `SAGRADA_SIGN_IDENTITY` if needed. No install or upload occurs.
3. Extract the ZIP, check both signatures with `codesign --verify --deep --strict --all-architectures`, verify `CFBundleShortVersionString` and the CLI/server versions, and check `Contents/Resources/legal/` against the [notices](../legal/README.md). Compare the SHA-256 checksum with the published asset. Tag the exact tested commit; never move a published tag.

The older `./script/build-release.sh` pipeline also produces manual pages and shell completions. It regenerates tracked files and requires Bash 5, [swiftly](https://github.com/swiftlang/swiftly) with the pinned `.swift-version`, Rust/Cargo, Fish, Ruby and Bundler (`bundle install`). `./script/build-docs.sh` builds the inherited AsciiDoc reference, **not** the Pages website.
