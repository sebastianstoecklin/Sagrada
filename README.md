<div align="center">

<img src="resources/Assets.xcassets/AppIcon.appiconset/sagrada-256.png" width="112" height="112" alt="Sagrada stained-glass icon">

# Sagrada

**Arrange your windows like panes of stained glass.**

A keyboard-first tiling window manager for macOS with everyday system utilities built in.

[Download for Mac](https://github.com/sebastianstoecklin/Sagrada/releases/latest) · [User guide](docs/README.md) · [Shortcuts](docs/shortcuts.md) · [Release notes](docs/release-notes/1.0.0.md)

</div>

![A Mac desktop tiled with Sagrada](docs/assets/screenshots/sagrada-desktop.png)

## How it works

Open a new window and Sagrada splits the focused tile. Your other windows stay in place. Switch a single window to floating for a quick reference, or give an entire workspace a free-form layout.

- **Arrange windows** with directional focus, swaps, adjustable splits, snapping and a visible focus ring.
- **Move between workspaces** with shortcuts, the menu bar or a trackpad. The workspace overlay shows which apps are where.
- **Keep a window close** in the scratchpad. Sagrada remembers matching layouts and can recover windows parked off-screen.
- **Use everyday utilities** for dictation, screenshots, mouse-wheel direction, sleep prevention and scheduled scripts.
- **Make it yours** in Settings or TOML. Both edit the same file. The interface supports English, German, French and Spanish.

## Install

1. Download the [latest ZIP](https://github.com/sebastianstoecklin/Sagrada/releases/latest) for **macOS 13 or later**, Apple Silicon or Intel. Quit other tiling window managers.
2. Extract the archive, drag **Sagrada.app** to **Applications** and open it.
3. Enable Sagrada in **System Settings → Privacy & Security → Accessibility**. Use the menu bar to open **Settings**.

The release is self-signed, not notarized by Apple. [Verify the download](docs/README.md#install-and-update) before approving it. You do not need to disable SIP or Gatekeeper or install a root certificate.

## Try it

| Default shortcut | Action |
| --- | --- |
| `⌘` + arrow | Focus a neighboring window |
| `⌘⇧` + arrow | Swap two windows |
| `⌘` + `1`–`9` | Switch workspace |
| `⌘⌥F` | Float or tile one window |
| `⌘⌥T` | Switch the whole workspace between tiling and floating |
| `⌘⌥K` | Search your active shortcuts |

**Check the defaults:** some global shortcuts replace familiar app actions. By default, clicking the red button on the last standard window requests that the app quit. Change this in **General → Closing windows**. See [shortcut conflicts](docs/macos-shortcut-conflicts.md) and the [bundled configuration](docs/config-examples/default-config.toml).

## Project

[Configuration & recovery](docs/README.md) · [Utilities & privacy](docs/utilities.md) · [Build from source](dev-docs/development.md) · [Architecture](dev-docs/architecture.md) · [Website & hosting](website/README.md) · [Contributing](CONTRIBUTING.md)

Sagrada is an independent fork of [AeroSpace](https://github.com/nikitabobko/AeroSpace). Thanks to Nikita Bobko and the AeroSpace contributors for the window manager, CLI and original documentation. Report Sagrada issues [here](https://github.com/sebastianstoecklin/Sagrada/issues).

[MIT license](LICENSE.txt) · [Third-party notices](legal/README.md). Historical [JankyBorders sources](https://github.com/sebastianstoecklin/Sagrada/tree/main/vendor/JankyBorders) retain their GPLv3 license. Sagrada draws its own focus ring.
