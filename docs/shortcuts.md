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
| Hold the title bar + `1`–`9` | Choose a destination. Release the mouse to move and follow, or hold `⇧` on release to stay. |
| `⌥Tab` | Cycle through all workspaces across displays, wrapping back to the first |
| `⌥⇧Tab` | Cycle backwards across displays, wrapping from the first to the last workspace |
| `⌘⌥F` | Toggle floating for one window |
| `⌘⇧,` | Switch the tiling style between Dwindle and Scrolling |
| `⌘⌥T` | Switch between Floating and the last tiling style |
| `⌘⌥−` / `⌘⇧=` | Shrink / grow the focused tile |
| `⌘⇧−` | Rotate the current split |
| `⌘⇧;` | Reset splits or scrolling widths |
| `⌘⌥R` | Reload configuration |

Dwindle splits the focused tile. Scrolling gives a single tiled window the full width between the side margins. A second tile splits that space into two columns; further tiles extend the horizontal strip. Use `⌘←` / `⌘→` to bring a column into view. The side margins reveal a slice of the next column where there is no adjacent display. The active workspace has a filled rectangle for Dwindle, an outlined rectangle for Scrolling, or a circle for floating mode. Click the active workspace number to cycle layouts. Returning from Floating restores the split tree if the tiled windows still match.

For an existing configuration, set `default-tiling-style` to `'dwindle'`, `'floating'` or `'scrolling'` at the top level. Replace the corresponding entries in `[mode.main.binding]`:

```toml
cmd-shift-comma = 'layout --root dwindle scrolling'
cmd-alt-t = 'layout --root floating tiling'
alt-tab = 'workspace --all-monitors --wrap-around next'
alt-shift-tab = 'workspace --all-monitors --wrap-around prev'
```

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

## Change a binding

In **Settings → Shortcuts**, choose a mode or Utilities. Select a row to record a combination, or use **+** to add a binding. Actions run in order. Press **Apply** to save. Mode bindings win over utility aliases; set a utility to `none` in `[shortcuts]` to disable it. Some keys refer to physical ANSI positions, including the grave accent key.

Use `sagrada layout --root cycle` for the workspace or `sagrada layout floating tiling` to toggle a single window. Check [shortcut conflicts](macos-shortcut-conflicts.md) if macOS or another app responds instead.
