# Sagrada user guide

[Shortcuts](shortcuts.md) · [Utilities and privacy](utilities.md) · [Configuration example](config-examples/default-config.toml) · [Release archive](release-notes/) · [Build instructions](development.md)

## Install and update

Download the ZIP and its matching `.sha256` from [GitHub Releases](https://github.com/sebastianstoecklin/Sagrada/releases/latest). In the download folder, verify the archive before extracting it:

```sh
shasum -a 256 -c Sagrada-v0.13.0.zip.sha256
```

Expect `Sagrada-v0.13.0.zip: OK`. Stop if it fails. The checksum checks the download against the published file; it is not Apple notarization.

1. Quit Sagrada and any other tiling window manager. Move **Sagrada.app** into **Applications** and open it. macOS 13+ on Apple Silicon or Intel is required.
2. If macOS blocks this self-signed app, review the source and release. Only if you trust the download, choose **System Settings → Privacy & Security → Open Anyway** after the first launch attempt. Do not disable Gatekeeper or install a root certificate.
3. Enable Sagrada in **Privacy & Security → Accessibility**. If it is missing, use **+** and select `/Applications/Sagrada.app`. Relaunch if macOS asks. Until permission is granted, normal window management and the CLI server are unavailable.
4. Optionally install `bin/sagrada` from the ZIP into a directory on your `PATH`. Update the app and CLI together. `sagrada --version` should report the same version and commit for both.

Updates preserve your configuration. Back it up before migrating; new example bindings are not automatically added to existing files.

**Local access:** The app and CLI now use a Unix socket in the private macOS temporary directory for your user account. Update both together; older clients use a different path. Other processes running as your user are not isolated from this interface. The socket does not require a TCP port.

## Agent skill

On first launch after installing or upgrading, choose **Install** to make the bundled instructions available to compatible AI agents across projects, or **Not now** to skip. The skill is a Markdown file at `~/.agents/skills/sagrada/SKILL.md`. No download, agent or CLI installation is required. Restart or reload your agent to discover it.

Use **Settings → Configuration → Sagrada agent skill** to install later, retry an update or remove the managed file before uninstalling Sagrada. Changes take effect immediately. At launch Sagrada updates only its own unmodified file. Existing or edited skills are left alone; move yours aside first if you want to switch to the bundled copy.

## Your first workspace

**Dwindle** splits the focused tile, alternating the split direction. Press `⌘⇧,` to switch between Dwindle and Scrolling. Press `⌘⌥T` to enter or leave Floating without losing your tiling style. Floating lets you position windows freely. In Scrolling, windows form a horizontal strip. A single tile fills the space between the side margins. More windows form a horizontal strip with previews at free display edges. Navigate with `⌘←` and `⌘→`. Switch back to restore the split tree. Choose the default layout, split orientation and individual workspace layouts in **Settings → Workspaces**. Adjust gaps and preview spacing in **Settings → Appearance**.

- **Menu bar:** on macOS 14.4+, click a number to switch workspaces, click the active number to cycle layouts, or right-click for the menu. A filled square marks Dwindle, an outlined square marks Scrolling, a circle marks floating, bold numbers mean occupied, and a dot means mixed. Older systems use a menu-only fallback.
- **Workspaces:** `⌥Tab` cycles through all workspaces across displays, including persistent empty ones. `⌥⇧Tab` runs the same cycle backwards. The HUD shows the active layout and window count to the right of the workspace tiles. `⌘⌥F` floats or tiles a single window. When no distinct floating size is known, the window opens centered at 80% of the display. Only focused tiles receive a border. Each workspace remembers its mode independently of the TOML file.
- **Displays:** the example keeps workspaces 1–5 visible and prefers a secondary display for workspace 5. Adjust this under **Workspaces**. Moving a window from a floating workspace to a tiled one inserts it into the layout.
- **Trackpad:** enable horizontal swipes under **Mouse & Trackpad**. Swipe with three fingers and lift, or hold Control and scroll sideways with two. The pointer selects the display. Empty workspaces are skipped by default; there is no wraparound. To avoid switching macOS Spaces at the same time, set **Trackpad → More Gestures → Swipe between full-screen applications** to four fingers. Direct detection uses the optional MultitouchSupport framework and falls back to AppKit swipe events. No touch data is logged.
- **Move a window:** drag its title bar onto a workspace box at the top of the screen or a workspace number in the menu bar (macOS 14.4+). Alternatively, hold the title bar and press **1–9** on the number row or keypad. The last number wins over the pointer position. Release the mouse to move and follow the window, or hold **Shift** when releasing to stay behind. The second tile on the destination workspace appears beside the first. The focus border disappears during the drag. Drop targets always appear at the top, even if the workspace switch overlay is disabled.
- **HUD:** status overlays appear at the top by default. Under **Appearance**, you can move the workspace switch overlay to the bottom, adjust the duration (0.5–3 seconds) or disable it. Keyboard switching and window dragging use the same workspace list and tile sizes. Each window has an app icon. Four or more icons share two rows, with extra rows if needed on narrow displays. The overlays use Liquid Glass on macOS 26+ and system materials on older versions, respecting Reduce Motion and Reduce Transparency.
- **Scratchpad:** choose **Scratchpad → Store Focused Window**. Show or hide it from another workspace, or return it to its original location. Storing another window releases the previous one. Hidden windows are minimized, not closed. This slot lasts for the session.

## Configure Sagrada

Opening **Settings** adds the window to the active workspace. It follows Dwindle, Scrolling or Floating like other windows. Sagrada appears in the Dock while Settings is open. Click its Dock icon to return to Settings. Closing the window releases its tile and removes the Dock icon without quitting the window manager. HUDs and configuration warnings remain outside the layout.

**Settings → General** changes the interface language independently of dictation. **Apply** (`⌘S`) validates edits, backs up the previous file as `<config>.sagrada-backup`, saves and reloads. **Revert** reloads from disk. **Reset one setting** changes only that entry in the draft. Live workspace modes and session controls take effect immediately.

Use **one** configuration file: `~/.sagrada.toml` or `$XDG_CONFIG_HOME/sagrada/sagrada.toml` (normally `~/.config/sagrada/sagrada.toml`). Without either, Sagrada also looks for older SagradaSpace and AeroSpace paths. Multiple matches at the same priority are ambiguous. Check `sagrada config --config-path` before editing, especially if you also use AeroSpace. An explicit `--config-path` takes precedence.

Use **Configuration → Open in external editor…** to edit the TOML source. Apply or revert any pending graphical edits first. If you have no custom file, Sagrada creates it from the bundled defaults. External changes refresh a clean draft when reloading or returning to Settings. If the file changed during an edit, note your unsaved changes before reloading. The [bundled defaults](config-examples/default-config.toml) include global app launchers; review them before copying. Only load trusted files: actions can run programs. Sagrada writes configuration files, backups, task logs and window records with owner-only permissions (`0600`). Check permissions separately for files created by another editor or an older version.

```toml
# Example changes. Merge into existing sections; do not duplicate table headers.
config-version = 2
default-tiling-style = 'dwindle' # dwindle, floating or scrolling
auto-reload-config = true

[desktop]
interface-language = 'system' # system, de, en, fr, es
workspace-swipe = true
skip-empty = false
quit-on-red-close = false

[borders]
enabled = true
width = 2
active-color = '0xffe2e2e3' # alpha, red, green, blue
```

The border follows reported corner radii with a version-specific fallback. `blacklist` and `whitelist` take comma-separated app names. Legacy `style`, `inactive-color`, `background-color`, `hidpi` and `ax-focus` keys are accepted but ignored. Missing desktop preferences can inherit settings from earlier versions.

### Closing windows

By default, the red close button requests a normal quit after the last standard window closes. Disable this in **General → Closing windows**, or turn off `quit-only-last-window` to request quitting even when other windows remain. Finder, Sagrada, dialogs, `⌘W` and unrecognized custom controls are excluded. Apps can decline a quit request. Pinned or recent apps may stay in the Dock.

## Window rules

In **Settings → Window Rules → Add rule**, choose an application or search open windows by app, title or workspace. Selecting a window fills in its app and type and shows the current behavior and reason. Its title is not a condition unless you explicitly add one. To open this editor for the focused window, assign **Create rule for focused window** under **Shortcuts** (`shortcuts.window-rule` in TOML; off by default).

Choose how to arrange the window and optionally move it to a workspace or display. **Additional actions** run on detection, not on each layout refresh. Drag rules to change their priority. Choose **Done**, then **Apply** to save. Changes apply to newly detected windows, not retroactively across your desktop.

Sagrada leaves sheets, transient popups and protected app panels alone. Modal dialogs float. For other windows the first matching personal rule wins, followed by app compatibility rules and automatic classification. Resizable standard windows tile, fixed-size windows float, and the fullscreen button is a fallback when resize support is unknown. Recognized browser Picture in Picture windows float. Turning off automatic detection skips optional heuristics, not system protections or personal rules. The workspace’s Floating mode still takes precedence over tiling.

```toml
# Place automatic-window-detection at the top level, before any tables.
automatic-window-detection = true

[[window-rules]]
app-id = 'com.example.Editor'
kind = 'dialog'  # all (default), standard, dialog, picture-in-picture
behavior = 'floating'  # automatic, tiling, floating, ignore
# Optional case-insensitive title filter and actions:
# title-regex = '^Search'
# run = ['move-node-to-workspace 2']
```

`app-id = '*'` matches all apps. Place specific rules before general ones. Nonmodal dialogs and recognized Picture in Picture windows float by default; personal rules can override both. A floating window belongs to a workspace but can be positioned freely. Ignored windows are excluded from workspace management and detection callbacks. Existing `[[on-window-detected]]` actions still run after initial placement for managed windows and can change it. Use `sagrada debug-windows --window-id ID` for diagnostics; review the output for private information before sharing it.

## Recovery and troubleshooting

**System Status** reports permissions, window counts, CPU and physical memory. Sampling runs while the page is visible. The diagnostic summary excludes window titles, dictated text, scripts and configuration contents.

Window state lives under `~/Library/Application Support/Sagrada/Windows/`:

- `parked-windows.json` stores original bounds, workspace and process identity before a window moves off-screen. If Sagrada stops unexpectedly, reopen it to recover matching windows. Inactive workspaces may be parked again. **Do not delete the journal while windows are parked.**
- `window-memory.json` stores identifiers, title fingerprints, frames, slots and split trees. Fingerprints are not encryption. A relaunched window needs an unambiguous app/title match; a split tree needs all its slots. Up to 128 historical title-bearing entries are kept alongside live windows. Disable memory or forget placements in **General** to clear this file without affecting recovery.

Native tabs can share a slot when exactly one window disappears and its replacement in the same app has matching bounds (within three points). Ambiguous changes use ordinary window detection.

**Uninstall:** turn off Start at login, apply, pause tiling to bring parked windows back, then quit. Remove the app, optional CLI and any remaining login item. Keep or delete the configuration separately.

## Reference

The [AsciiDoc guide](reference/guide.adoc) and [command pages](reference/commands.adoc) are inherited from AeroSpace. They describe the underlying model, not Sagrada’s defaults. Use `sagrada` instead of `aerospace`. `AEROSPACE_*` callback variables and `during-aerospace-startup` remain supported. See the [upstream guide](https://nikitabobko.github.io/AeroSpace/guide), [command reference](https://nikitabobko.github.io/AeroSpace/commands) and [upstream defaults](config-examples/upstream-default-config.toml).
