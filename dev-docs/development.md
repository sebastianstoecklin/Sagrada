# Development

[Architecture](architecture.md) · [Contributing](../CONTRIBUTING.md) · [Website](../website/README.md) · [Release history](../docs/release-notes/)

## 1. Install dependencies

Use a Mac with full Xcode 26 or newer, its license accepted, and a Swift toolchain compatible with [Package.swift](https://github.com/sebastianstoecklin/Sagrada/blob/main/Package.swift). Open `Package.swift` in Xcode for the app library, CLI and tests. The generated `xcode/Sagrada.xcodeproj` packages the actual macOS app and its resources.

```sh
swift test
swift build --product sagrada
swift build --product SagradaApp
```

The SwiftPM executable is not the packaged app. Test permissions, speech recognition and localization with a built `.app`. Do not run two window managers at the same time. Unit tests should never request macOS permissions, run personal startup commands or install event taps.

## 2. Build the app

For a local ad-hoc build without a signing certificate:

```sh
xcodebuild -project xcode/Sagrada.xcodeproj -scheme Sagrada \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath .build/local-app CODE_SIGN_IDENTITY=- build
open .build/local-app/Build/Products/Release
```

An ad-hoc signature changes on rebuild and can invalidate Accessibility approval. For a stable local identity, use **Keychain Access → Certificate Assistant → Create a Certificate**. Choose **Self-Signed Root**, **Code Signing** and the name `sagrada-codesign-certificate`. If required, set trust for code signing only. Verify with `security find-identity -v -p codesigning`. Keep private keys out of Git. A local certificate is not an Apple Developer ID and does not provide notarization.

## 3. Package a release

1. Update `Sources/Common/versionGenerated.swift`, the Xcode marketing version, website download links and `docs/release-notes/<version>.md`. Keep [the XcodeGen template](https://github.com/sebastianstoecklin/Sagrada/blob/main/xcode/project.yml) in sync with any project changes. Commit the intended tree.
2. Run `./script/package-signed.sh`. It archives **HEAD**, embeds that commit in both binaries, tests the clean snapshot, builds universal app and CLI binaries, checks the signatures, architectures and hashes, and writes the ZIP and SHA-256 file under a unique `.release/publish-*` directory. Override the signing name with `SAGRADA_SIGN_IDENTITY` if needed. No install or upload occurs.
3. Extract the ZIP, check both signatures with `codesign --verify --deep --strict --all-architectures`, verify `CFBundleShortVersionString` and the CLI/server versions, and check `Contents/Resources/legal/`. Compare the SHA-256 checksum with the published asset. Tag the exact tested commit; never move a published tag.

The older `./build-release.sh` pipeline also produces manual pages and shell completions. It regenerates tracked files and requires Bash 5, [swiftly](https://github.com/swiftlang/swiftly) with the pinned `.swift-version`, Rust/Cargo, Fish, Ruby and Bundler (`bundle install`). `./build-docs.sh` builds the inherited AsciiDoc reference, **not** the Pages website.

## Manual checks

- Fresh install and signed upgrade: Accessibility, menu strip, settings, app and CLI version agreement.
- Move, swap, float and restore windows across displays. Check red-button close, canceling a save prompt, and minimized windows.
- Try trackpad swipes and a discrete wheel mouse separately. Check shortcut conflicts, reduced motion and reduced transparency.
- Test dictation in a non-sensitive editor and terminal. Check model availability, pause/resume, focus changes and safe handling of missing targets. Use synthetic speech for repeatable file tests; never commit recordings or personal configuration.
