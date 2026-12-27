# Keyboard shortcuts

Press **⌘⌥K** or choose **Keyboard Shortcuts…** in the menu bar to search your current bindings. Escape closes the overview. The tables below describe the [bundled configuration](config-examples/default-config.toml), not necessarily your existing file.

`⌘` Command · `⌥` Option · `⇧` Shift · `⌃` Control

## Workspaces and windows

| Shortcut | Action |
| --- | --- |
| `⌘` + arrow | Focus a neighboring window |
| `⌘⇧` + arrow | Swap windows without changing split sizes |
| `⌘⌥` + arrow | Join with the nearest node in that direction |
| `⌘1`–`⌘9` | Switch workspace |
| `⌘⇧1`–`⌘⇧9` | Move the focused window and follow it |
| `⌥Tab` | Return to the previous workspace |
| `⌥⇧Tab` | Send the workspace to the next display |
| `⌘⌥F` | Toggle floating for one window |
| `⌘⌥T` | Toggle tiling or floating for the whole workspace |
| `⌘⌥−` / `⌘⇧=` | Shrink / grow the focused tile |
| `⌘⇧−` / `⌘⇧,` | Select tiles / accordion and cycle orientation |

## Floating workspaces

| Shortcut | Action |
| --- | --- |
| `⌘⌃` + arrow | Snap to a half |
| `⌘⌃U/I/J/K` | Top left / top right / bottom left / bottom right |
| `⌘⌃F/G/H` | Left / center / right third |
| `⌘⌃Return` | Maximize within the usable display area |
| `⌘⌃C` | Center |
| `⌘⌃+` / `⌘⌃−` | Grow / shrink |

## Utilities

| Shortcut | Action |
| --- | --- |
| `⌘⌥K` | Open or close the searchable shortcut overview |
| `⌥Space` | Hold to dictate, double-tap for continuous input, press once to stop |
| `⌥⇧3/4/5` | Capture the screen, choose a region/window, or open the capture toolbar |
| `⌃⌥⇧` + grave accent | Store the focused window in the scratchpad |
| `⌃⌥` + grave accent | Show or hide the scratchpad |

**Service mode:** enter with `⌘⇧;`. `Esc` reloads the config, `R` resets splits, `F` toggles floating and **Backspace closes all other windows**. Each returns to main mode. The up and down arrows adjust volume.

## Change a binding

In **Settings → Shortcuts**, choose a mode or Utilities. Select a row to record a combination, or use **+** to add a binding. Actions run in order. Press **Apply** to save. Mode bindings win over utility aliases; set a utility to `none` in `[shortcuts]` to disable it. Some keys refer to physical ANSI positions, including the grave accent key.

The equivalent workspace command is `sagrada layout --root floating tiling`. For one window, omit `--root`. Check [shortcut conflicts](macos-shortcut-conflicts.md) if macOS or another app responds instead.
