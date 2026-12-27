<div align="center">

<img src="docs/assets/branding/sagrada.png" alt="Sagrada — stained-glass windows inspired by Sagrada Família" width="200" height="200">

# Sagrada

A keyboard-first tiling window manager for macOS that builds your layout around your focus.
New windows split the active tile instead of reshuffling your workspace, with integrated borders and compact workspace controls.
Built on [AeroSpace](https://github.com/nikitabobko/AeroSpace).

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-111827?style=flat-square&logo=apple&logoColor=white)
[![License: MIT](https://img.shields.io/badge/License-MIT-8B5CF6?style=flat-square)](LICENSE.txt)

[Download](https://github.com/sebastianstoecklin/Sagrada/releases/latest) · [Configuration](#configuration) · [Keybindings](#keybindings) · [Development](dev-docs/development.md)

</div>

![Sagrada desktop with tiled windows, integrated borders, and workspace indicators](docs/assets/screenshots/sagrada-desktop.png)

## Features

- **Native dwindle:** new tiled windows split the most recently focused tile equally, alternating split directions. Existing outer split sizes and manually edited layouts stay intact; floating windows and accordion containers keep their behavior.
- **Workspace indicators:** Circled Numbers with a circle for active Floating, a lightly rounded rectangle for active Tiling, and bold numbers for occupied workspaces (macOS 14+).
- **Floating window snapping:** arrange windows manually in quadrants, thirds, halves or maximized with Cmd–Control shortcuts. Center, grow and shrink without enabling automatic tiling.
- **Native focus border:** a click-through AppKit ring follows the focused window on Tiling workspaces. No external border process.
- **Window memory and recovery:** restore known windows, matching split layouts and floating frames. A separate recovery journal protects off-screen windows.
- **Workspace controls:** graphical settings, workspace HUD, optional trackpad navigation, native tab replacement and a single-window scratchpad.
- **Screenshots:** the menu triggers macOS’s own screenshot shortcuts. Sagrada does not capture the screen and needs no Screen Recording permission.
- **Keep awake:** menu controls to prevent idle sleep or keep the display awake. Off by default; quitting releases the sleep assertions.
- **Reverse scrolling:** vertical mouse-wheel reversal is on by default, with independent axis controls and continuous gesture passthrough.
- **AeroSpace controls:** virtual workspaces, multiple displays, a scriptable CLI, and plain-text configuration without disabling SIP.

This is a personal fork, not an official AeroSpace release.

## Install

Requires **macOS 13+** on **Apple Silicon or Intel**. No Xcode is needed for the download.

1. Download and extract the ZIP from [GitHub Releases](https://github.com/sebastianstoecklin/Sagrada/releases/latest). Release notes and checksums are available there.
2. Quit any other tiling window manager.
3. Drag **Sagrada.app** into **Applications**, then open it.
4. Grant access in **System Settings → Privacy & Security → Accessibility**.

> [!NOTE]
> The app is not notarized by Apple. If macOS blocks it and you trust the download, try opening it, then choose **System Settings → Privacy & Security → Open Anyway**. Do not disable Gatekeeper.

**Update:** quit Sagrada, replace the app with the new download, and reopen it. Your configuration is not overwritten. This fork does not receive upstream Homebrew updates.

**Uninstall:** disable `start-at-login` in your config, reload, and quit. Move the app to the Trash and remove any remaining login item in System Settings. Keep or remove your configuration and helper state as desired.

## New in 0.6

- **Manual window arrangement in Floating workspaces:** `⌘⌃U/I/J/K` for top-left/top-right/bottom-left/bottom-right quadrants; `⌘⌃F/G/H` for left/center/right thirds; `⌘⌃` + arrows for halves; `⌘⌃Enter` to maximize within the usable display area.
- `⌘⌃C` centers; `⌘⌃+` grows and `⌘⌃-` shrinks by 40 points per dimension, centered and constrained to the display. App minimum sizes still apply.
- **`⌘⌥T` toggles workspace Tiling / Floating**, while `⌘⌥F` still toggles a single window. Snapping actions only apply in Floating workspaces.
- Floating workspaces have **no JankyBorders**, even alongside a tiled workspace on another display. Returning to Tiling restores borders.
- Existing users: update your shortcuts from the bundled config; configuration files are not overwritten on app update. Join now uses `⌘⌥` + arrows in all four directions; `⌘⌃` + arrows arrange Floating halves. Service-mode joins remain available.
- See [0.6 release notes](docs/release-notes/0.6.0.md).

## New in 0.5.6

- Compact Circled Numbers: bold occupied workspaces, light empty workspaces, with a 19-point circle (Floating) or rounded rectangle (Tiling) around the active workspace. Stroke width is 1.5 points.
- Left-click to select a workspace; click the active workspace to toggle Tiling / Floating. Right-click opens the native Sagrada dropdown. Interactive indicators require macOS 14.4+.
- **Workspaces → workspace → Tiling / Floating** controls each workspace independently, including inactive/empty workspaces. Choices persist; new workspaces default to Tiling.
- Workspaces 1–5 are persistent defaults and visible when empty. Explicit `persistent-workspaces` lists remain supported.
- Native CLI toggle: `sagrada layout --root floating tiling`. Replace the legacy helper callback/shortcut as described in the release notes.
- See [0.5.6 release notes](docs/release-notes/0.5.6.md).

## Local development build 0.5.5

- Compact-strip clicks now go through the native status button, not child views ignored by the macOS menu-bar host.
- Workspace selection uses screen mouse coordinates converted into the button’s actual image rectangle, accounting for padding/scaling. Left-click misses do nothing.
- No separate logo: right-click the workspace strip for the dropdown. New workspaces default to Tiling; saved layout choices are retained.
- See [0.5.5 release notes](docs/release-notes/0.5.5.md).

## Local development build 0.5.4

- Compact workspace buttons share one menu-bar host: 22-point cells with 3-point spacing, without system gaps between individual status items.
- A separate Sagrada app logo opens the dropdown with a normal click. Workspace right-clicks no longer open menus.
- No five-workspace default: only occupied, visible or focused workspaces appear. Empty persistent placeholders are hidden, even when explicitly configured.
- Each workspace remains a real button with its own target/action; no event-coordinate hit testing is reintroduced. Existing startup and multi-click protections remain.

See [0.5.4 release notes](docs/release-notes/0.5.4.md).

## Local development build 0.5.3

- Fix automatic termination after startup when replacing status-item host windows. Sagrada now explicitly stays running after the last window closes.
- Replace the crashing `NSHostingMenu` integration with a plain AppKit dropdown, retaining all workspace/config/helper actions.
- See [0.5.3 release notes](docs/release-notes/0.5.3.md) for the debugger-confirmed causes.

## Local development build 0.5.2

- Each workspace now has its own native status button. Target/action identifies the workspace without relying on coordinates forwarded from the system menu-bar host.
- Rapid/double clicks cannot overlap workspace operations or queue unexpected layout toggles. Click errors are handled without terminating the app.
- Right-click uses native status-item menu tracking/placement instead of manually positioning a popup. Left-clicking a workspace never falls through to the dropdown.

See [0.5.2 release notes](docs/release-notes/0.5.2.md).

## Local development build 0.5.1

- Left-click a workspace to select it; clicking the focused workspace toggles Tiling / Floating.
- Right-click any workspace (or Control-click) to open the full Sagrada dropdown. Interactive indicators require macOS 14.4+; older macOS versions retain the menu-only fallback.
- Workspaces 1–5 are now persistent by default for version-2 configs. An explicit `persistent-workspaces` list still overrides this default.
- Numbers are centered using their visible glyph bounds rather than the font’s ascender/descender box, with pixel-level tests for both font weights.

See [0.5.1 release notes](docs/release-notes/0.5.1.md).

## Local development build 0.5.0

- **Circled Numbers** workspace indicators follow the [refined design study](http://mini-server.local/designstudien/workspace-status/circled-numbers/): only the focused workspace has an outline; occupancy controls font weight. Nonexistent workspaces leave no gaps.
- **Workspaces → workspace → Tiling / Floating** switches all its managed windows, including on inactive and empty workspaces. Settings persist by workspace name across restarts; new windows inherit the mode. Native minimized/fullscreen/hidden windows are left alone until restored.
- `sagrada layout --root floating tiling` toggles the focused workspace, or use `--workspace NAME --root tiling|floating`. Normal Tiling still supports dialog windows and explicit per-window floating.
- The old helper is now a compatibility wrapper. Remove its `on-window-detected` callback and replace its toggle binding with `layout --root floating tiling`, or install the updated helper. Its old marker files are no longer used.

See [0.5.0 release notes](docs/release-notes/0.5.0.md). Ad-hoc signed builds may require renewed Accessibility approval.

## New in 0.4.5

- The dropdown header now shows **Sagrada + version**, with shorter menu and submenu entries.
- **Keep awake** offers Off, System, and System & display; **Reverse scrolling** offers independent axis controls.
- A desktop screenshot now showcases the tiled layout, borders, and workspace indicators above.

No configuration migration is required. See the [0.4.5 release notes](docs/release-notes/0.4.5.md). The app is ad-hoc signed; macOS may require renewed Accessibility approval after updating.

## Configuration

[Version 0.7.0](docs/release-notes/0.7.0.md) includes the workspace HUD, graphical settings, shortcut overview, local dictation and window recovery. The distributed app and CLI are self-signed, not notarized.

Use `~/.sagrada.toml` or `$XDG_CONFIG_HOME/sagrada/sagrada.toml`, then choose **Settings → Configuration → Reload**. See the [bundled config](docs/config-examples/default-config.toml) and [upstream guide](https://nikitabobko.github.io/AeroSpace/guide) for the full settings.

Top-level options belong before any `[table]` headers:

```toml
start-at-login = true
# Enabled by default; set false to restore upstream sibling insertion.
enable-dwindle = true
```

### Bundled setup

The bundled config is deliberately personal: Cmd-based navigation, app launch shortcuts, 10-point gaps, workspace 5 on the secondary display, and integrated borders. **Review it before copying**: shortcuts can override familiar macOS and app actions, and launchers require the corresponding apps.

From a source checkout:

```sh
if [ -f "$HOME/.sagrada.toml" ]; then
    cp "$HOME/.sagrada.toml" "$HOME/.sagrada.toml.backup-$(date +%Y%m%d-%H%M%S)"
fi
cp docs/config-examples/default-config.toml "$HOME/.sagrada.toml"
```

Workspace-wide floating is native; no helper or detection callback is required. Layout choices are stored in Sagrada’s user preferences, not the config file. Reload the configuration after changing shortcuts.

### Workspace features (feature branch)

Right-click the workspace indicators and choose **Settings…**. The sidebar uses native Liquid Glass on macOS 26+ and system materials on older systems. **Apply** (⌘S) validates, saves and reloads the same TOML file, including `[desktop]` preferences for gestures, HUD and window memory, and `[borders]` for the focus ring. When a desktop key is absent, preferences from earlier versions are used as fallback. Workspace mode changes and session controls are live actions. The previous file is copied to `<config>.sagrada-backup`. External changes refresh a clean draft on reload or when returning to Settings. Unsaved changes are protected against overwrites. **Revert** reloads the file. **Configuration → Advanced** keeps the full source available for custom configurations.

**⌘⌥K** or **Keyboard Shortcuts…** in the status menu opens a searchable overview of loaded bindings. Press Escape to close it. Under **Shortcuts**, record a combination, pick actions in order or use **+** to add a binding. The Utilities group edits `[shortcuts]` aliases for the overview (`shortcut-overview`), dictation, scratchpad and screenshots; use `'none'` to disable an alias. Mode bindings take priority. System and third-party shortcuts can still conflict. Use **General** to change the key mapping and **Window Rules** for detection rules, callbacks and command environment.

**Workspaces** changes the persisted Tiling/Floating mode for each workspace. Moving from a Floating workspace to a Tiling workspace immediately inserts the window into the destination layout, including moves between monitors. An individual floating window moved between two Tiling workspaces stays floating.

- **Recovery:** before a window is parked off-screen, its original bounds, workspace and process identity are written atomically to `~/Library/Application Support/Sagrada/Windows/parked-windows.json`. If writing fails the window is not parked. Reopen Sagrada after a crash. Live matching windows are recovered and clamped to available screens; windows assigned to inactive workspaces may be parked again. A restored entry clears after on-screen confirmation. Disable Sagrada to bring parked windows back before removal. Do not delete the journal while windows are parked.
- **Memory:** by default `window-memory.json` stores app and process identifiers, title fingerprints (SHA-256, not plain text), workspace names, sizes, slots and split trees. Fingerprints are not encryption. A new process must match an unambiguous app/title pair. A complete matching set of tiled slots restores the split tree at startup; otherwise the current layout is kept. The last 128 historical title-bearing entries are retained in addition to live entries. Turn memory off to clear these records without removing recovery protection.
- **Tabs:** one disappearing window and one newly focused window from the same app at the same bounds (±3 points) can share one logical slot. The workspace, parent, index and weight stay in place. Ambiguous changes use normal window detection instead.
- **Trackpad:** enable horizontal swipes under **Mouse & Trackpad**. Swipe left or right with three fingers and lift to switch once, or hold Control and scroll horizontally with two fingers. The display under the pointer is used; empty workspaces are skipped by default, with no wrap. Direct recognition uses the optional private MultitouchSupport framework while enabled; if unavailable, Sagrada falls back to AppKit swipe events. No touch data is logged. Sagrada does not suppress macOS gestures: set **Trackpad → More Gestures → Swipe between full-screen applications** to four fingers to avoid simultaneous Spaces switches.
- **HUDs:** workspace, volume, Secure Input, dictation and shortcut search share Liquid Glass on macOS 26+, a material fallback on older systems and an opaque surface with Reduce Transparency. The workspace HUD is a nonactivating strip that shows nearby workspaces with one app icon per window (up to three icons plus an overflow count), the active mode and window count. Choose top or bottom, adjust duration (0.5–3 seconds), preview or disable it under **Appearance**. Animations respect Reduce Motion.
- **Scratchpad:** use **Scratchpad → Store Focused Window** (Control–Option–Shift–backtick), then **Show / Hide** (Control–Option–backtick) to summon it centered on the current workspace or minimize it. **Return to Original Workspace** releases it. Only one window is stored; assigning another returns the previous one. The slot is session-only and uses native minimization, so a hidden window remains accessible in the Dock. Explicit bindings have priority; shortcuts use the physical ANSI grave key.

### Closing windows

**General → Closing windows** requests a normal quit after the red close button successfully closes the last standard application window. Set `[desktop]` → `quit-on-red-close = false` to restore macOS behavior, or `quit-only-last-window = false` to request quitting even if other windows remain. Finder, Sagrada, dialogs, keyboard shortcuts and unrecognized custom close controls are excluded. Apps can decline a quit request; macOS keeps pinned and recent Dock icons independently of running state.

### Diagnostics and interaction (development branch)

- Choose **General → Interface language** and click **Apply** to switch between the system language, English, German, French or Spanish without restarting. The `[desktop]` key `interface-language` accepts `system`, `en`, `de`, `fr` and `es` independently of the `language` key in `[dictation]`. Search Settings in the selected language or English. **Reset one setting** restores a single bundled default in the draft; use Apply to save it. Layout previews update as you edit gaps. Orange warnings in Shortcuts compare bindings with enabled macOS symbolic shortcuts; they cannot detect every third-party conflict.
- **System Status** samples process CPU and physical memory only while visible. Its copyable report leaves out window titles, dictated text, scripts and configuration contents. The native menu and core settings have English, German, French and Spanish resources; custom commands remain unchanged.
- A small dot marks workspaces containing both tiled and floating windows. When toggling a single tile to floating, Sagrada restores its prior floating frame, or centers it at 80% of the available display if no distinct size exists.
- Read-only workspace, mode, monitor, environment and configuration queries use the current model without forcing layout. Accessibility events are coalesced, the focus ring and HUD cache geometry or icons, and layout memory batches resize bursts.

### Dictation

On the development branch the recording panel shows microphone activity, language, frontmost app and provisional text. Only final segments are typed automatically. A timeout can offer an unconfirmed draft for 30 seconds; **Insert draft** checks the original field again. Audio buffering is bounded; a stalled recognizer stops recording instead of accumulating audio indefinitely.

Hold **⌥Space** to dictate with Apple Speech. Release to insert the final text (55 seconds maximum). On first use, grant microphone and speech recognition access, then hold the shortcut again. A configured `alt-space` binding takes precedence.

Double-tap **⌥Space** for continuous dictation without an app-imposed time limit. Press the shortcut once to stop and finish the last segment. The timer shows recording time; click Pause or Resume to control recording. Requires macOS 26+ and an installed local SpeechTranscriber model for the selected language. Continuous dictation stays active across app, window and workspace switches. Each confirmed segment goes to the field focused when recognition finishes, including terminal prompts. Segments without a recognized input target, in detected password fields or during macOS Secure Input are skipped, not queued. Pause before entering sensitive information: the microphone remains active and not all apps identify passwords. Short dictation still discards the result if the original app or detected field has changed.

Both modes send Unicode keystrokes, replacing line breaks and control characters with spaces. Sagrada does not press Enter, write a recording or transcript file, or change the clipboard. Some apps ignore synthetic keystrokes. In a terminal, check the active prompt before speaking: accessibility focus may not distinguish panes or indicate a shell password prompt.

```toml
[dictation]
enabled = true
language = 'system' # or 'de-DE', 'en-US', etc.
on-device-only = true
```

The default requires local recognition support for the selected language. Only set `on-device-only = false` if you allow audio to be sent to Apple. Use the built app bundle, not a bare SwiftPM executable, for permission prompts.

### Scheduled scripts

```toml
[[tasks]]
name = 'Backup'
script = '~/Scripts/backup.sh'
schedule = 'daily 20:00'

[[tasks]]
name = 'Sync'
script = '/Users/me/Scripts/sync'
on-volume-mounted = 'BackupSSD'
```

Choose one trigger per unique name: `schedule = 'daily HH:mm'` (local time), `'startup'` (not reload), `'wake'`, `'manual'` (default), `interval-minutes = 60` (1–525600), or `on-volume-mounted = 'VolumeName'` (mount directory name, not a verified disk identity). Sagrada must be running. Missed timers fire once on wake; there is no catch-up after quitting. Intervals start when configured. Overlapping runs of the same task are skipped.

**Tasks** in the menu runs or stops a script and shows its last status. **Settings → Tasks → Show logs…** opens `~/Library/Logs/Sagrada/Tasks/` (one file per run, including stdout/stderr; delete old logs manually). Stop sends SIGTERM to the launched process only. Removing a task or quitting Sagrada does not terminate an existing script.

Only use trusted configs and scripts. Sagrada launches the executable directly as your user with your home directory as the working directory. Use an absolute or `~/` path, a shebang such as `#!/bin/zsh`, and `chmod +x` on the script. Put arguments and any required PATH settings inside it. Test backup scripts manually before scheduling.

### Screenshots

Use your usual macOS screenshot shortcuts (by default **⌘⇧3/4/5**) or the **Screenshots** menu. The menu invokes the enabled shortcuts configured in **System Settings → Keyboard → Keyboard Shortcuts → Screenshots** using Sagrada's existing Accessibility permission. macOS handles capture and the configured destination; Sagrada neither changes system shortcuts nor needs Screen Recording permission.

The existing **⌥⇧3/4/5** aliases also forward to macOS. Workspace bindings remain unchanged: the bundled **⌘⇧3/4/5** bindings may conflict with the standard macOS screenshot shortcuts. If they do, choose **Settings → Utilities → Set macOS Screenshot Shortcuts to ⌃⇧3/4/5**, set different shortcuts in macOS yourself, or adjust your Sagrada config. The menu action changes only the three macOS capture shortcuts (entire screen, selection/window, and toolbar) and backs up the previous settings in `~/Library/Application Support/Sagrada/Screenshot Shortcut Backups/`. The change persists after quitting Sagrada; clipboard shortcuts are not changed.

### Borders

The native focus ring uses `[borders]` → `enabled`, `width` (default 2 pt, range 0–100), `active-color` (`0xAARRGGBB`) and comma-separated app names in `blacklist` / `whitelist`. Corners follow the focused window’s reported radii automatically, with a system-version fallback when unavailable. The legacy `style` key is accepted but ignored. Appearance edits these values directly in the configuration file. Older `inactive-color`, `background-color`, `hidpi` and `ax-focus` fields are accepted for compatibility but do not change this focus-only ring.

### Reverse scrolling

Vertical reversal for classic mouse wheels is enabled by default; horizontal reversal is off. Sagrada does not change macOS’s Natural Scrolling preference. Configure it in **Settings → Mouse & Trackpad** and click **Apply**. To turn reversal off persistently, set `enabled = false` in `[scroll-reverser]`. The defaults are:

```toml
[scroll-reverser]
enabled = true
reverse-vertical = true
reverse-horizontal = false
```

Continuous scrolling, gesture phases, and momentum from trackpads and Magic Mouse pass through. This filters discrete events, not physical devices: smooth-scrolling mouse drivers may also pass through. Do not run another scroll-reversal tool at the same time.

If the event tap cannot start, use **Check permissions** under **Mouse & Trackpad**. Check Accessibility and, if requested, Input Monitoring in System Settings, then retry or restart. Disabling the feature, turning off both axes, or quitting removes the filter.

## Keybindings

These are the main shortcuts in the [bundled config](docs/config-examples/default-config.toml); your configuration may differ. `⌘` = Cmd, `⌥` = Option, `⇧` = Shift, `⌃` = Control.

| Shortcut | Action |
| :--- | :--- |
| `⌘` + arrow | Focus a window |
| `⌘ ⇧` + arrow | Swap with a neighboring tile, preserving splits and sizes |
| `⌘` + `1`–`9` | Switch workspace |
| `⌘ ⇧` + `1`–`9` | Move a window to a workspace and follow it |
| `⌥ Tab` | Return to the previous workspace |
| `⌥ ⇧ Tab` | Move the workspace to the next monitor |
| `⌘ ⌥ -` / `⌘ ⇧ =` | Shrink / grow a tile |
| `⌘ ⇧ -` | Select tiles layout; cycle orientation |
| `⌘ ⇧ ,` | Select accordion layout; cycle orientation |
| `⌘ ⌥ F` | Toggle floating for the focused window |
| `⌘ ⌃ Space` | Toggle native Tiling / Floating for the workspace |
| `⌘ ⌃ U/I/J/K` | Floating: top-left / top-right / bottom-left / bottom-right quadrant |
| `⌘ ⌃ F/G/H` | Floating: left / center / right third |
| `⌘ ⌃` + arrow | Floating: corresponding half |
| `⌘ ⌃ Enter` | Floating: maximize (not macOS fullscreen) |
| `⌘ ⌃ C` | Floating: center |
| `⌘ ⌃ +` / `⌘ ⌃ -` | Floating: grow / shrink |
| `⌘ ⌥` + arrow | Join with the nearest node in that direction |
| `⌘ ⇧ ;` | Enter service mode |

In service mode, `Esc` reloads config, `R` flattens the tree, `F` toggles floating, and `Backspace` closes all other windows. These return to main mode. See the config for launchers, join commands, and volume controls. `⌘ Backspace` is deliberately unbound to preserve Finder’s Move to Trash shortcut.

Swapping preserves the layout; AeroSpace’s `move` command instead edits the tree. Existing configs can adopt this behavior by changing `cmd-shift-<arrow>` bindings from `move <direction>` to `swap <direction>` and adding `--focus-follows-window` to numbered `move-node-to-workspace` bindings.

## Build from source

Install full Xcode, accept its license, and follow the [build prerequisites](dev-docs/development.md#1-install-dependencies), including docs and shell-completion dependencies. The Swift toolchain is specified in [`.swift-version`](.swift-version).

```sh
git clone https://github.com/sebastianstoecklin/Sagrada.git
cd Sagrada
./build-release.sh --codesign-identity -
open .release
```

Copy **Sagrada.app** to Applications. This produces an ad-hoc signed local build; no Apple Developer membership is required. For a signed universal package from the committed tree, use `./script/package-signed.sh` with the `sagrada-codesign-certificate` identity in your keychain. It writes to a new directory under `.release` and does not publish or install anything.

For development and testing, see [development notes](dev-docs/development.md), [architecture](dev-docs/architecture.md), and [contributing](CONTRIBUTING.md). Artwork regeneration is documented in the [branding notes](docs/assets/branding/README.md).

## Credits and license

Thanks to **[Nikita Bobko](https://github.com/nikitabobko) and the AeroSpace contributors** for the underlying window manager, workspace model, CLI, and documentation.

- [Upstream guide](https://nikitabobko.github.io/AeroSpace/guide) · [Command reference](https://nikitabobko.github.io/AeroSpace/commands) · [Sponsor upstream](https://github.com/sponsors/nikitabobko)
- Report fork-specific problems [here](https://github.com/sebastianstoecklin/Sagrada/issues). Only report upstream after reproducing on an upstream build.

Sagrada is [MIT-licensed](LICENSE.txt); original notices are retained in [legal/](legal). The [GPLv3-licensed](vendor/JankyBorders/LICENSE) JankyBorders sources used in previous releases remain in the repository but are no longer built or bundled.
