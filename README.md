<div align="center">

<img src="resources/assets.xcassets/appicon.appiconset/sagrada-256.png" width="112" height="112" alt="Sagrada stained-glass icon">

# Sagrada

**Every window in its place.**

Hyprland-style tiling for macOS, with numbered workspaces, keyboard navigation and built-in system utilities.

[Website](https://sebastianstoecklin.github.io/Sagrada/) · [Download for Mac](https://github.com/sebastianstoecklin/Sagrada/releases/latest) · [User guide](docs/README.md) · [Shortcuts](docs/shortcuts.md) · [Release notes](docs/release-notes/0.13.1.md)

</div>

![Dwindle on macOS: Zen on the left, with Ghostty above VS Code on the right](docs/assets/screenshots/dwindle.png)

<details>
<summary>More screenshots: Scrolling, layout settings and configuration</summary>

| Scrolling | After moving right |
| --- | --- |
| [![Zen and Ghostty in two columns](docs/assets/screenshots/scrolling.png)](docs/assets/screenshots/scrolling.png) | [![Ghostty and VS Code with a sliver of Zen at the left edge](docs/assets/screenshots/scrolling-detail.png)](docs/assets/screenshots/scrolling-detail.png) |
| **Layout settings** | **Configuration** |
| [![Default layout and gap preview in dark mode](docs/assets/screenshots/settings.png)](docs/assets/screenshots/settings.png) | [![Configuration file and validation controls in light mode](docs/assets/screenshots/configuration.png)](docs/assets/screenshots/configuration.png) |

</details>

## One Mac. Many workspaces.

- **Dynamic tiling.** Choose Dwindle for splits, Floating for free placement or Scrolling for a horizontal row of windows. Each workspace remembers its layout. Navigate and swap windows from the keyboard or float a single window.
- **Numbered workspaces.** Keep code on 1, research on 2 and messages on 3. Switch with `⌘` and a number, the menu bar or a three-finger swipe. The workspace overlay shows which apps are open on each display.
- **Move windows with the mouse.** Drag a title bar onto a workspace in the top overlay, or hold the title bar and press `1`–`9`. Release to follow the window, or hold `⇧` on release to stay behind.
- **[Window rules](docs/README.md#window-rules).** Inspect how Sagrada classifies a window, then choose which windows to tile, float or ignore by app and window type.
- **Window memory.** Restore matching layouts after a restart and summon a scratchpad window wherever you’re working.
- **System utilities.** Dictate with `⌥Space`, capture the screen, keep the Mac awake, reverse mouse-wheel scrolling or schedule scripts. Check permissions and resource use in System Status.
- **Your shortcuts and settings.** Search shortcuts with `⌘⌥K`. Use graphical settings or edit the same TOML file externally. The interface supports English, German, French and Spanish.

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
| `⌘⇧,` | Switch between Dwindle and Scrolling |
| `⌘⌥T` | Toggle Floating for the workspace |
| `⌥Tab` / `⌥⇧Tab` | Cycle forward / backward through all workspaces across displays |
| `⌘⌥K` | Search your active shortcuts |

**Check the defaults:** some global shortcuts replace familiar app actions. By default, clicking the red button on the last standard window requests that the app quit. Change this in **General → Closing windows**. See [shortcut conflicts](docs/macos-shortcut-conflicts.md) and the [bundled configuration](docs/config-examples/default-config.toml).

## Agent skill

The optional [Sagrada skill](https://github.com/sebastianstoecklin/Sagrada/blob/main/.agents/skills/sagrada/SKILL.md) helps compatible agents inspect shortcuts, manage windows with the CLI, configure scheduled tasks and explain Keep Awake. Install it offline at first launch or in **Settings → Configuration**. Sagrada updates only unmodified copies it installed. [Manage the skill](docs/README.md#agent-skill).

## Project

[Configuration & recovery](docs/README.md) · [Utilities & privacy](docs/utilities.md) · [Build from source](docs/development.md) · [Architecture](docs/development.md#architecture) · [Website & hosting](website/README.md) · [Contributing](CONTRIBUTING.md)

Sagrada is an independent fork of [AeroSpace](https://github.com/nikitabobko/AeroSpace). Thanks to Nikita Bobko and the AeroSpace contributors for the window manager, CLI and original documentation. Report Sagrada issues [here](https://github.com/sebastianstoecklin/Sagrada/issues).

[MIT license](LICENSE.txt) · [Third-party notices](legal/README.md). Historical [JankyBorders sources](https://github.com/sebastianstoecklin/Sagrada/tree/main/vendor/jankyborders) retain their GPLv3 license. Sagrada draws its own focus ring.
