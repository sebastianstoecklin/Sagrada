# When a shortcut does the wrong thing

Sagrada registers global shortcuts. Some take priority over an app’s usual keys; macOS can also reserve a combination before Sagrada sees it. **Settings → Shortcuts** flags potential system conflicts in orange, but cannot detect every app-specific binding.

1. Open **Keyboard Shortcuts…** in the Sagrada menu (`⌘⌥K` by default) and check the active mode.
2. In **Settings → Shortcuts**, select the conflicting entry and record a new combination, remove the binding or disable the utility. Press **Apply**.
3. If necessary, compare **System Settings → Keyboard → Keyboard Shortcuts**. Disable or change only the specific shortcut you want to replace.

| Bundled binding | Common overlap |
| --- | --- |
| `⌘⇧3/4/5` | macOS screenshots and recording controls |
| `⌘` + arrow | Text navigation, Finder navigation and browser history |
| `⌘⇧` + arrow | Selecting text to a line or document boundary |
| `⌘1`–`⌘9` | Finder views and numbered browser tabs |
| `⌘⌥F` / `⌘⌥T` | Search fields or toolbar visibility in some apps |
| `⌘⇧F`, `⌘⇧W`, `⌘⇧O` | Search, close window or open document; the example binds app launchers |
| `⌘⇧;` | Reset workspace splits or scrolling widths. |
| `⌘⇧,` | Switch between Dwindle and Scrolling. |
| `⌥Tab` / `⌥⇧Tab` | Cycle workspaces forward / backward. May conflict with third-party app switchers. |
| `⌘⌥R` | Reload configuration. |

## Screenshots

The menu and `⌥⇧3/4/5` aliases invoke the configured macOS shortcuts. They **do not** disable the originals. To keep numbered workspace moves, optionally assign the three capture shortcuts to `⌃⇧3/4/5` in **Settings → Utilities**. This changes system preferences persistently, not just for the current session. The previous preferences are backed up; restore individual combinations in macOS Keyboard Shortcuts. Clipboard and Touch Bar captures are unaffected.

[All bundled shortcuts](shortcuts.md) · [Utilities](utilities.md)
