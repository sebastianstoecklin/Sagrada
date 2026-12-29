# System utilities

[User guide](README.md) · [Shortcuts](shortcuts.md) · [Default configuration](config-examples/default-config.toml)

## Dictation

On first use, grant microphone and speech recognition access to **Sagrada.app**, then press the shortcut again. The default uses local Apple Speech. The interface language does not change the selected speech model.

- **Short:** hold `⌥Space`, speak when the microphone appears, then release. Recording stops after 55 seconds. Sagrada inserts text only if it can identify the same eligible field at the start and end. Missing or protected input fields, Secure Input and focus changes prevent insertion.
- **Continuous:** double-tap `⌥Space` to start and press once to finish. Requires macOS 26+ with the selected local SpeechTranscriber model installed. There is no app-imposed duration limit. Use Pause and Resume in the overlay.

The overlay shows the active microphone’s name and input level, elapsed time, language, frontmost app and provisional text. Only confirmed segments are typed automatically. After a timeout, **Insert draft** may be available for 30 seconds; it checks the original field again. A stalled recognizer can stop the recording to keep memory bounded.

**Continuous dictation follows focus at delivery time.** If you switch windows mid-sentence, the next confirmed segment may land in the new window. Recognized password fields, macOS Secure Input and missing targets cause segments to be skipped, not queued. Pause before entering sensitive information. Terminal panes and password prompts are not always distinguishable.

Sagrada sends Unicode keystrokes, replacing controls and line breaks with spaces. It does not press Return, change the clipboard or write recordings or transcripts. Apps may ignore synthetic keystrokes. Only turn off local-only recognition if you accept that audio may be sent to Apple.

```toml
[dictation]
enabled = true
language = 'system' # or a locale such as de-DE
on-device-only = true
```

## Screenshots and recordings

Choose **Screenshots** in the menu bar, or use `⌥⇧3/4/5`. Sagrada forwards the request to the enabled macOS capture shortcut. macOS handles capture and file destinations. Sagrada needs Accessibility, not Screen Recording access, for this action.

If `⌘⇧3/4/5` conflicts with moving windows, rebind the workspace actions or use **Settings → Utilities** to set the three system shortcuts to `⌃⇧3/4/5`. This is optional and **persists after quitting**. Sagrada saves a backup under `~/Library/Application Support/Sagrada/Screenshot Shortcut Backups/`. Clipboard shortcuts are unchanged. See [conflicts](macos-shortcut-conflicts.md).

## Keep awake

Choose **Keep Awake** to prevent idle system sleep or keep both system and display awake. This is a session control. It defaults to off and quitting Sagrada releases the sleep assertion. To start a new session with both the system and display awake, use `open /Applications/Sagrada.app --args --keep-awake display` while the app is closed. Use `system` instead of `display` to allow display sleep. You can turn the blocker off from the menu at any time.

## Mouse wheel

Under **Mouse & Trackpad**, reverse either axis of discrete wheel events. Vertical reversal defaults to on, horizontal to off. This does not change macOS Natural Scrolling. Continuous scrolling, gestures and momentum pass through; smooth mouse drivers may therefore also pass through. Avoid running two scroll reversers.

If it stops working, choose **Check permissions**. Check Accessibility and, if requested, Input Monitoring. Turning both axes off, disabling the feature or quitting removes the filter.

```toml
[scroll-reverser]
enabled = false
```

## Scheduled scripts

Add a trusted executable in **Settings → Tasks**, or use one `[[tasks]]` block per job:

```toml
[[tasks]]
name = 'Backup'
script = '~/Scripts/backup.sh'
schedule = 'daily 20:00'

[[tasks]]
name = 'Sync'
script = '~/Scripts/sync.sh'
on-volume-mounted = 'BackupSSD'
```

Choose one trigger per unique name: `manual` (default), `startup` (not reload), `wake`, `daily HH:mm` in local time, `interval-minutes` (1–525600), or `on-volume-mounted` (mount directory name, not a verified disk identity). Sagrada must be running. Missed timers fire once on wake; there is no catch-up after quitting. Intervals start when configured. Overlapping runs of a job are skipped.

Scripts run as your user, from your home directory. Use an absolute or `~/` path, a shebang and executable permissions. Put arguments and PATH settings in the script. Test it manually first. The Tasks menu can start or stop it. Stop sends SIGTERM only to the launched process; removing a job or quitting Sagrada does not terminate an existing script.

**Show logs…** opens `~/Library/Logs/Sagrada/Tasks/`. Each run records stdout and stderr. Avoid printing secrets and remove old logs manually.
