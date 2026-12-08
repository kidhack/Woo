# Woo

**Your keyboard's light bar, finally telling you something useful.**

<!-- logo coming soon -->

Woo is a tiny macOS menu bar app that turns the light bar on a Wooting 80HE+ into an attention
light you can read without looking away from your work. Claude waiting on you? Orange on the left.
Three unread in Slack? Three red LEDs on the right. Mic hot? The whole bar goes yellow.

```
🟧 🟧 🟦 ⬛ ⬛ ⬛ ⬛ 🟥 🟥 🟥    two Claude sessions need you, one finished, three Slack unreads
🟨 🟨 🟨 🟨 🟨 🟨 🟨 🟨 🟨 🟨    you're on a call and the mic is open
```

- **No permissions, no peeking.** Woo reads the same signals as the orange and green dots in your
  menu bar. It knows *that* your mic is on, never what it hears. Your calendar address lives in the
  Keychain.
- **Nothing gets saved to the keyboard.** Woo only writes to the keyboard's memory, so quitting
  puts your own light bar right back.
- **Calm by default.** Nothing blinks except a gentle pulse when a meeting starts and you haven't
  joined.

> Woo is a fan project, not made by or affiliated with Wooting. It talks to the keyboard with a
> reverse-engineered protocol. It's built and tested on an 80HE+; use it at your own risk.

## Quick start

```sh
git clone https://github.com/kidhack/Woo.git
cd Woo
sh build.sh --install
```

You need a Wooting 80HE+ (the one with the light bar), macOS 14 or later on Apple silicon, and
Xcode or the Command Line Tools. Woo opens its settings on first run; the rest of this page is the
details.

Want to help? See [CONTRIBUTING.md](CONTRIBUTING.md).

## What lights up

**Notifications**: something is waiting for you, until you deal with it. The bar is horizontal and
LED 1 is on the left. One LED per item, filled from each app's place on the bar: from the left end,
from the right end, or (middle) out from the center.

| What | Where (default) | Color |
|---|---|---|
| A Claude session needs your input | from the left, one LED each | orange `ff6a00` |
| A Claude session finished and you haven't opened it | after those, one LED each | cyan `00c8ff` |
| Slack unread messages (the Dock badge number) | from the right, one LED each | Slack red `e01e5a` |
| Slack unread channels only (the dot badge) | one LED | dim red `5a0c24` |
| Any other app you add: its Dock badge number | from the right, one LED each | the app's color |
| A Zoom meeting has started and you haven't joined | whole bar pulses, over everything | white / dim |

**Status**: something is happening right now, and it ends on its own. While a status is on it takes
over the whole bar; notifications come back when it ends. If a notification arrives during a status,
the notifications slide in from the right, pushing the status out, stay for 5 seconds, and then the
status slides back in from the left (Settings → General; 0 turns this off). Several statuses at once
split the bar, with blended LEDs where they meet (two: four LEDs each and two in-between colors;
three: one in-between LED).

| What | Color |
|---|---|
| Claude's quick entry is open (the global shortcut) | orange `ff8c00` |
| An app is using the microphone (the orange dot in the menu bar) | yellow `ffc800` |
| A camera is on (the green dot) | green `00d25a` |
| Your screen is being shared or recorded | purple `8c50ff` |

With more than ten things to show, the apps shrink in proportion (each keeps at least one LED), so
the split still shows which side is busier. The keyboard shows at most four colors at once, so apps
are kept in a priority order (Settings → Apps): when the bar runs out of colors the lowest ones wait,
and the menu lists them under *Not on the bar right now*.

The menu bar icon is a white pill of five segments, your notifications in miniature (two LEDs per
segment): a segment is solid while a notification in it is lit. Status (microphone, camera, screen
sharing, quick entry) doesn't show there, so the icon still shows what's waiting during a call. The
whole pill is faint while Woo is paused or the keyboard isn't connected.

## Setup

`sh build.sh --install` builds `Woo.app`, copies it to `/Applications` and opens it. Then, from the menu bar icon,
**Settings…**:

- **Apps**: turn apps on and off and drag them between the **Left**, **Middle** and **Right** lists
  (or use the ↑ ↓ that appear over a row; they cross into the next list at either end). Within a list,
  the top app is outermost. Read top to bottom, the lists are also the priority order: higher wins
  when the bar runs out of colors. **Add App…** for any other
  app with a Dock badge. Click an app for its colors and switches: *Mirror badge count* (off: any
  number lights one LED), *All notifications* (the badge without a number, like Slack's dot) and what
  it shows right now. Apps you turn off stay in the sidebar, grayed. Woo warns when two apps' colors
  look alike on the bar.
- **Claude**: *Needs input* and *Complete* each have a switch and a color; turning both off turns
  Claude off, and turning Claude back on turns both on. **Remove app** takes Claude out entirely
  (quick entry and the Claude Code hook too), for people who use another assistant; **Add App…**
  brings it back.
- **Calendar**: paste your calendar's secret iCal address and click **Save and Test**. In Google
  Calendar it is under Settings → your calendar → Integrate calendar → *Secret address in iCal
  format* (it ends in `basic.ics`). It is stored in your Keychain, not in a file. Add your email so
  meetings you declined are skipped.
- **General**: turn on **Open Woo at login**.
  **Dim keys when idle** (on, 5 minutes, 30%; the time runs from 10 seconds to an hour): after that
  long without typing, Woo dims the keys and leaves the light bar bright, and the next key press
  brings them back within half a second. While dimmed the keys hold still (an animated effect
  pauses). Set Wootility's own RGB dim and sleep times longer than Woo's: the keyboard's sleep turns
  the light bar off too, and Woo can't light it then.
  **Device status** turns every status off at once (microphone, camera, screen sharing and Claude
  quick entry); under it are each status and how long notifications show during one.

Requirements: macOS 14 or later, a Mac with Apple silicon (the build is arm64), and the Wooting
Background Service is fine to leave running.

### On another Mac

Copy `/Applications/Woo.app` over (or copy this folder and run `sh build.sh --install`; that needs
Xcode or the Command Line Tools). Woo is signed ad hoc, not notarized, so the first time macOS may
refuse to open a copied app: right-click it → **Open**, or run
`xattr -dr com.apple.quarantine /Applications/Woo.app`. Settings don't travel with the app; paste
the calendar address again.

## Menu

- **What's on the bar**: one row per app with something lit, left to right as on the bar, each with
  colored dots that carry the count (Claude: an orange dot for sessions that need input and a cyan one
  for finished sessions; an app: its color with the badge number, or a small dot when the badge has no
  number). Active statuses come first, and apps waiting for room on the bar are listed, dimmed,
  under *Not on the bar right now*. Click an app's row to open it. Below them, a line appears only
  when something needs attention: the keyboard isn't connected, or Claude or the calendar can't be
  read.
- **Snooze This Meeting**: stops the pulse until the meeting ends (only shown while it pulses)
- **Refresh Calendar**: fetch the feed now (it is also refreshed every 5 minutes)
- **Pause**: give the bar back to the keyboard for 15 minutes, an hour, or until you resume
- **Show Test Pattern**: a preview in your colors, 1.5 seconds per step: Claude (needs input, then
  complete), each turned-on app on its side (three numbered items, then the no-number color), all
  notifications together, then each status and the meeting color across the whole bar. The menu says
  which step is showing.
- **Quit Woo**: the keyboard's own saved light bar comes back

## Where the information comes from

No permissions are needed for any of these.

- **Claude**: the desktop app's own session records,
  `~/Library/Application Support/Claude/claude-code-sessions/<org>/<user>/local_*.json`, read only
  when a file changes. *Needs input* is the `standingAsk` marker; *unread* is a turn that ended
  after the session was last focused (more than 2 seconds after, so a turn you watched finish
  counts as read). The session you have open gets no LED, archived sessions and sessions idle for
  4 hours are ignored.
- **Claude, mid-turn**: an approval prompt or a question in the middle of a turn is not in those
  files, so Woo adds a small Claude Code hook (Settings → Claude → *Include mid-response*, on by
  default here). `woo-hook`, inside the app, leaves a marker in
  `~/Library/Application Support/Woo/claude-waiting/` when a session stops for an approval
  (`PermissionRequest`, or the `permission_prompt` notification), a question (`AskUserQuestion`) or
  an elicitation, and removes it when the tool finishes, you send a message, or the turn ends. A
  marker from an earlier turn is ignored. It takes about 10 ms per call and logs to
  `~/Library/Logs/Woo-hook.log`. Turning the setting off removes the hook from
  `~/.claude/settings.json` (Woo keeps a copy of the file before each change as `settings.json.bak-woo`).
- **Slack and other apps**: the Dock badge, `lsappinfo info -only StatusLabel <bundle id>`, every
  2 seconds while the app is running. Woo knows the bundle IDs and colors of common work apps
  (Teams, Outlook, Mail, Messages, WhatsApp, Discord, Telegram, Signal, Zoom, Notion, Linear, Figma,
  Asana, ChatGPT, Superhuman; `Catalog.swift`), and **Add App…** also lists every other running
  app. Whether an app shows a Dock badge is up to the app. Web apps (Gmail, Jira, Zendesk,
  Intercom) have none in a browser tab; installed as a web app (Chrome: *Install page as app*,
  Safari: *Add to Dock*) many do, and then they appear under *Other running apps*.
- **Microphone**: CoreAudio's per-app audio list (macOS 14), the same thing behind the orange dot: on
  while any app has audio input running, including while you're muted in a call. Woo learns only
  which apps have the microphone open, never what it hears. A helper counts as its app (Chrome's
  helper is Google Chrome); `com.apple.WebKit.GPU` is shown as "a web page". CoreAudio announces
  changes, and Woo also looks every 5 seconds in case one went unannounced.
- **Camera**: CoreMediaIO's per-camera *running somewhere* flag, the same thing behind the green dot,
  every second. It says which camera, not which app.
- **Screen sharing**: the window server's "screen watcher present" flag (`SLSIsScreenWatcherPresent`,
  private, looked up at run time), every second, no permission. It is on while anything watches the
  screen and doesn't say which app. The window list can't be used instead: window names are hidden
  from apps without screen-recording permission.
- **Quick entry**: the window list; the panel is a Claude window at a floating layer (1–1000).
- **Meetings**: the iCalendar feed (time zones, recurring events, exceptions and moved instances
  are handled; all-day, cancelled, free and declined events are skipped; by default only events
  with a `zoom.us` link). The pulse runs from 1 minute before the start until you join (Zoom's
  in-meeting process `CptHost` is running), the meeting ends, 10 minutes pass, or you snooze it.

## Keyboard notes

Woo talks to the keyboard's 0xFF55 HID interface with the protocol from
[remy33/WootingLangBar](https://github.com/remy33/WootingLangBar) (reverse engineered, unofficial).
It only writes the light bar profile to the keyboard's RAM; nothing is saved to it. Learned the
hard way:

- a bar profile with more than 4 layers is silently rejected, so Woo composes the bar per LED and
  sends one solid layer per run of one color
- every upload must carry a brightness: the keyboard keeps the last one it was given
- alpha is ignored; with *Show background effect* off, unlit LEDs are dark
- to hand the bar back, Woo re-activates the saved profile (an empty upload would lose the saved
  indicator layers and keep Woo's brightness)
- IOKit opens the interface shared, so Wootility and the Background Service keep working
- the keys are dimmed with the RGB SDK's commands
  ([WootingKb/wooting-rgb-sdk](https://github.com/WootingKb/wooting-rgb-sdk)): a dimmed copy of what the
  keys show, then "reset all" to give them back; the light bar profile is untouched
- the keyboard's RGB sleep turns the light bar off with the keys, and uploads while it sleeps neither
  show nor wake it (`Woo --probe sleepwatch`)

## Command line

The app binary has a few tools, handy for checking things without the menu:

```sh
W=/Applications/Woo.app/Contents/MacOS/Woo
$W --status                    # what each source sees and the bar it would show
$W --probe read                # the keyboard's active profile and rendered bar
$W --probe restore             # re-activate the saved profile (if the bar is ever left lit)
$W --probe                     # paint the bar red for 3 seconds, then reset
$W --ics feed.ics FROM_MS TO_MS  # the meetings the calendar parser finds
$W --install-hooks / --remove-hooks  # the Claude Code hook, same as the Settings toggle
WOO_FEED=~/test.ics $W         # run with a local test feed instead of the Keychain one
```

Logs: `~/Library/Logs/Woo.log` (also **Settings → General → Open Log**).

## Development

```sh
swift test          # protocol bytes, LED allocation, calendar recurrence, Claude state rules
sh build.sh         # build ./build/Woo.app
```

- `Sources/WooCore`: the keyboard protocol (`Lightbar.swift`, `Protobuf.swift`), the layout
  (`Compose.swift`), the calendar parser (`ICS.swift`), settings (`Config.swift`) and the sources.
- `Sources/Woo`: the menu bar app, the engine that polls and uploads, the settings window, the
  hook installer (`ClaudeHooks.swift`).
- `Sources/WooHook`: the Claude Code hook (Foundation only, so it starts fast).

An app with a Dock badge needs no code: add it in Settings, or to `Catalog.swift` to give it a
name and color. For anything else, write a class conforming to `AttentionSource` (return a `lane` of
notification colors for its side of the bar, a `status` color that takes over the bar, or paint an
`overlay`), add it to `Engine.sources`, give it a section in `Config` and a pane in
`SettingsView.swift`. The layout rules (status, sides, priority, the four-color limit) are in
`Compose.swift`.

macOS asks once whether Woo can read its Keychain item; choose **Always Allow**. The bar works while
the question is open; only the calendar waits for the answer. `build.sh` signs ad hoc but pins the
signature's requirement to the bundle id, so later builds count as the same app and don't ask again
(the default ad hoc requirement is the build's hash, which changes every time). The trade-off: any
app signed with Woo's bundle id could read the item without asking.

## Legacy

`legacy/` holds the Node daemon Woo replaced, for reference. Its `config.json` (which held the
calendar URL) and its compiled helper are kept out of git. `Woo --import-legacy <path to config.json>`
reads that config.json if you have one.

## License

MIT. See [LICENSE](LICENSE).
