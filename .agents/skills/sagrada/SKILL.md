---
name: sagrada
description: Use when operating or configuring Sagrada, the macOS tiling window manager. Covers keyboard shortcuts and conflicts, window and workspace control via the sagrada CLI, TOML configuration, scheduled script tasks, wake triggers, and Keep Awake (standby and display sleep).
compatibility: macOS 13+ with Sagrada. Live CLI operations require the matching sagrada client and a running app with Accessibility permission.
---

# Sagrada

Answer in the user's language. For a how-to question, explain the steps without changing the desktop. For an action, prefer explicit CLI commands over simulated keystrokes. Do not execute a binding just to discover its effect: it may launch a program.

## Inspect first

For live requests, use only the queries you need:

```sh
command -v sagrada
sagrada --version
sagrada config --config-path
sagrada list-modes --current
sagrada config --get mode.main.binding --json
sagrada config --get mode.main.binding.cmd-left
```

Compare client and server version and commit. If the CLI is missing, it ships as `bin/sagrada` in the release ZIP. If the server is unavailable, check that Sagrada.app is running and enabled under System Settings → Privacy & Security → Accessibility. Use `sagrada --help` and `sagrada <command> --help` for installed syntax. Some help text still says AeroSpace; use `sagrada`.

## Keyboard shortcuts

Check the current mode, substituting it for `main` above. For utilities and tasks inspect the corresponding TOML sections directly; the CLI config query does not expose every setting. The menu bar's **Keyboard Shortcuts…** shows current bindings. Label these **bundled defaults** when live settings are unknown:

| Keys | Action |
| --- | --- |
| ⌘⌥K / ⌘⌥R | Search shortcuts / reload config |
| ⌘ + arrow / ⌘⇧ + arrow / ⌘⌥ + arrow | Focus / swap tiles / join with neighbor |
| ⌘1–9 / ⌘⇧1–9 | Switch workspace / move window and follow |
| ⌥Tab / ⌥⇧Tab | Next / previous workspace across displays, wrapping |
| ⌘⌥F / ⌘⌥T | Toggle floating for one window / entire workspace |
| ⌘⇧, | Switch between Dwindle (splits) and Scrolling (horizontal columns) |
| ⌘⌥− / ⌘⇧= | Shrink / grow tile |
| ⌘⇧− / ⌘⇧; | Rotate split / reset splits or column widths |
| ⌘⌃ + arrow / ⌘⌃Return / ⌘⌃C | In Floating workspaces: snap to half / maximize / center |
| ⌥Space | Hold to dictate, double-tap for continuous input, press to stop |
| ⌥⇧3 / 4 / 5 | Capture screen / selection / show capture controls |
| ⌃⌥⇧ + backtick / ⌃⌥ + backtick | Store focused window / toggle scratchpad |

Use Settings → Shortcuts → mode or Utilities → Apply. In TOML, ⌘ = `cmd`, ⌥ = `alt`, ⇧ = `shift`, ⌃ = `ctrl`. Merge entries into existing tables, replacing the old key rather than duplicating it. Mode actions omit the `sagrada` prefix; arrays run in order. Utility aliases map in the opposite direction:

```toml
[mode.main.binding]
cmd-shift-3 = 'move-node-to-workspace --focus-follows-window 3'

[shortcuts]
shortcut-overview = 'cmd-alt-k'
```

Mode bindings override utility aliases. Set an alias to `'none'` to disable it. Check physical ANSI positions (especially punctuation on QWERTZ), the active mode, and macOS shortcuts. For example, ⌘⇧3–5 can conflict with screenshots. Prefer rebinding Sagrada over silently changing system-wide settings.

## Control windows from the CLI

```sh
sagrada list-monitors --json
sagrada list-workspaces --all --json
sagrada list-windows --all --format '%{window-id} %{app-name} %{workspace}' --json
sagrada list-windows --focused --json
```

Identify the target first. If multiple windows match, clarify rather than guessing. Avoid sharing unrelated titles. These are independent examples, **not** a sequence:

- `sagrada workspace 3` switches workspace. `sagrada workspace --all-monitors --wrap-around next` cycles across displays.
- `sagrada move-node-to-workspace --window-id 123 3` moves window 123 without following. Replace 123 with the observed ID. Add `--focus-follows-window` before the destination to follow.
- `sagrada focus left` changes focus; `sagrada swap left` exchanges tiles while preserving split sizes. `move` edits the tree instead.
- `sagrada layout --root scrolling` sets the workspace style. `sagrada layout floating tiling` toggles just the focused window. `sagrada float-window left` snaps in a Floating workspace.

Re-query the affected window or workspace after a change. Do not retry toggles blindly.

## Edit configuration safely

1. Use the path reported by the running app. Normally this is `~/.sagrada.toml` or `${XDG_CONFIG_HOME:-$HOME/.config}/sagrada/sagrada.toml`. Explicit paths and legacy files are possible. Don't create a competing file or edit bundled defaults. If needed, Settings → Configuration → Open in external editor… creates a user copy.
2. Resolve unsaved Settings edits first. Preserve comments, permissions and unrelated entries. Back up the original privately. If `auto-reload-config = true`, saving can apply changes immediately; prepare the complete edit before writing. Load only trusted configuration.
3. Run `sagrada reload-config --dry-run --no-gui` against the active file. On error, fix or revert your edit before proceeding. To apply a requested change, use `sagrada reload-config --no-gui` if not already applied. Verify the binding or Settings entry; a successful parse does not prove a script ran.

## Tasks: scheduled executable scripts

Use Settings → Tasks or one `[[tasks]]` block per unique name. Example for an existing trusted script:

```toml
[[tasks]]
name = 'Sync after wake'
script = '~/Scripts/sync.sh'
schedule = 'wake'
```

Choose **one** trigger per job:

- Omit the trigger or set `schedule = 'manual'` for menu-only runs.
- `schedule = 'startup'` runs on app start, not config reload. `schedule = 'wake'` runs after waking; it does not wake the Mac.
- `schedule = 'daily 20:00'` uses local time.
- `interval-minutes = 60` accepts 1–525600 minutes, starting when configured.
- `on-volume-mounted = 'BackupSSD'` matches the mount directory name, not a verified disk identity.

Use an absolute or `~/` executable path, not a shell command. Check the shebang and executable bit. Scripts run as the user from their home directory; put arguments, working-directory changes and PATH setup inside the script. Test manually only when authorized. Sagrada must be running. Missed timers fire once on wake, not after quitting. Overlapping runs of the same job are skipped.

Use the Tasks menu to start/stop and **Show logs…** for `~/Library/Logs/Sagrada/Tasks/` (stdout and stderr; redact secrets). Stop sends SIGTERM only to the launched process. Removing the task or quitting Sagrada does not stop a running script.

## Standby / Keep Awake

Distinguish preventing idle sleep from running a task after wake. In Sagrada 0.13, **Keep Awake** is session-only, off by default. For a running app use the menu bar → Keep Awake to select system only, system and display, or off. Quitting releases the assertion. Do not quit or restart a running session just to pass flags.

Only when the app is closed, choose **one** launch command:

```sh
open /Applications/Sagrada.app --args --keep-awake system   # allow display sleep
open /Applications/Sagrada.app --args --keep-awake display  # keep both awake
```

These are app launch arguments, not `sagrada` subcommands or TOML keys. For persistent behavior explain the session limit before proposing separate login automation. Do not change macOS power settings as a substitute.
