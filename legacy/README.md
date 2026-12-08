# wootattn: Wooting 80HE+ light bar as an attention indicator

Lights the keyboard's light bar when a Claude Code session needs you, when the Claude quick-entry
panel is open, when Slack has unread messages, and when a meeting is on but you are not in a Zoom
call. Top LEDs are Claude, bottom LEDs are Slack. The global bar animation keeps running
underneath; everything is RAM-only on the keyboard (nothing is written to flash).

| Signal | LEDs | Color |
| --- | --- | --- |
| Claude session needs your input (orange dot in the app) | one per session, from the top | orange (blinks if `blinkMs` > 0) |
| Claude turn finished, not yet looked at (blue dot in the app) | one per session, after the waiting ones | cyan |
| Slack unread count | one per message, from the bottom | Slack pink |
| Slack dot badge (unread channel activity) | bottom LED | dim pink |
| Claude quick entry / voice panel open | top `invoke.leds` LEDs | solid orange |
| Meeting started (calendar) and no Zoom call running | whole bar | white pulse, up to `giveUpMinutes` |

## Files

- `attnd.js` the daemon: owns the bar, listens on a unix socket, polls Slack's Dock badge
- `wootattn-hook.sh` Claude Code hook relay (stdin JSON to socket, never blocks Claude)
- `attn.js` CLI, installed on the PATH as `wootattn`: `status`, `clear`, `test [secs] [badge]`, `snooze [min]`, `refresh`, `events [min]`, `probe`, `send '<json>'`
- `helper.swift` / `wootattn-helper` macOS probe: Claude's on-screen windows and mic state (built by install.sh)
- `ics.js` iCalendar feed reader with recurrence expansion (`node ics.js <url|file> [minutes]`)
- `wootbar.js` the HID protocol (ported from remy33/WootingLangBar, unofficial)
- `probe.js` low-level bar probe: `--read`, `--alert RRGGBB start end secs`, `--reset`
- `config.json` colors, blink, stale timeout, Slack app name, `invoke` and `meeting` sections
- `install.sh` / `uninstall.sh` hooks in `~/.claude/settings.json` plus a launchd agent

## Install

```bash
sh install.sh
```

Writes absolute paths into this folder, so re-run it after moving the folder. The launchd agent
`com.wootattn.daemon` starts at login and logs to `~/Library/Logs/wootattn.log`. The Claude hooks
(Notification, Stop, UserPromptSubmit, PostToolUse, SessionStart, SessionEnd) are async and
guarded with `|| true`, so a missing daemon or folder never affects Claude. `sh uninstall.sh`
removes both.

Run in the foreground instead: `node attnd.js`. Ctrl-C clears the bar.

## Meetings

Set `meeting.icsUrl` in `config.json` to a calendar feed. For Google Calendar: calendar settings,
"Integrate calendar", copy the **Secret address in iCal format** (keep it private; it is the
calendar). The daemon fetches it every `refreshMinutes` and pulses the bar white from
`leadMinutes` before a meeting starts until you are in a Zoom call (the `CptHost` process
exists while Zoom is in a meeting), the meeting ends, `giveUpMinutes` pass, or you run
`node attn.js snooze`. With `zoomOnly` only events whose location, description or URL mention
zoom.us count; `skipFree` drops events marked free; set `myEmail` to skip meetings you declined.
`node attn.js events` lists what the feed yields for the next hours.

## Claude panel

`wootattn-helper probe` lists Claude's on-screen windows; the daemon treats any window with a
layer inside `invoke.layers` (the quick entry shows as a screen-sized overlay window at layer 1000; the main window is layer 0) as the quick entry or
voice panel being open and turns the Claude LEDs solid orange. If it misfires, run
`node attn.js probe`, open the quick entry with your shortcut (typed and voice), and narrow
`invoke.layers` to the layer it prints.

## How signals clear

- Claude state mirrors the desktop app: the daemon reads the app's per-session files
  (`~/Library/Application Support/Claude/claude-code-sessions`) every poll and derives the same
  states as the sidebar dots. "Needs input" clears when you send the next message; "unread"
  clears when you open the session. The session currently open in the app gets no LED, like
  the sidebar.
- LEDs are shared: Claude fills from the top, Slack from the bottom, one LED per item. When they
  would need more than ten, both are scaled down proportionally (at least one each), so two
  Claude alerts and seven Slack unreads show as 2 + 7, but 4 and 12 show as 3 + 7. Sessions idle longer than `claude.staleMinutes` are ignored.
- `claude.source: "hooks"` uses only the Claude Code hook events instead (no app needed): a
  waiting session clears on your next prompt or tool call, a finished turn on the next prompt.
- Slack follows the Dock badge, read with `lsappinfo` (no Accessibility permission needed).

## Caveats

- A bar profile may hold at most 4 layers; the keyboard silently drops a bigger upload and keeps
  showing the previous state. The daemon composes per LED and sends one layer per run of color.
- `globalEffect: false` (default) makes the daemon own the bar: unlit LEDs are off (or
  `background`), no animation. Set it to true to draw alerts over the keyboard's animation.
- The bar protocol is reverse engineered and could change with a firmware update. If the bar is
  ever left lit: `node probe.js --reset`, or replug the keyboard.
- The daemon opens the keyboard only for each write, so Wootility and the Background Service keep
  working. Each write makes the Background Service restart its data task (harmless log noise).
- While the daemon runs, the slot's stored Light Indicator layers (volume, mute) are not shown.
  They render black from a host upload on the 80HE+, so the daemon layers over the global bar
  instead. Replug the keyboard to get them back when the daemon is stopped.
- Dependencies: node and the local `node-hid` package (`npm install` in this folder); `swiftc` for the helper.
- Dimming the global effect while alerts stay bright is not possible from the host: the profile
  brightness field scales the whole bar, alert layers included, and the alpha byte is ignored.
  `brightness` in `config.json` sets the whole-bar brightness the daemon sends with every upload
  (the firmware keeps the last value it was given, so the daemon always sends one).
