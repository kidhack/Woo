# Using Woo

Everything Woo shows, and every setting. For what Woo reads and sends, see [Privacy](privacy.md);
for building it and how it works inside, see [CONTRIBUTING.md](../CONTRIBUTING.md).

- [What lights up](#what-lights-up)
- [Setup](#setup)
- [Menu](#menu)
- [Updates](#updates)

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
are kept in a priority order (Settings → Apps): when the bar runs out of colors the lowest ones wait
until there's room.

The menu bar icon is a white pill of five segments, your notifications in miniature (two LEDs per
segment): a segment is solid while a notification in it is lit. Status (microphone, camera, screen
sharing, quick entry) doesn't show there, so the icon still shows what's waiting during a call. The
whole pill is faint while Woo is paused or the keyboard isn't connected.

## Setup

Open Woo from your Applications folder (or `sh build.sh --install`, which builds `Woo.app`, copies it
to `/Applications` and opens it). Then, from the menu bar icon, **Settings…**:

- **Apps**: turn apps on and off and drag them between the **Left**, **Middle** and **Right** lists
  (or use the ↑ ↓ that appear over a row; they cross into the next list at either end). Within a list,
  the top app is outermost. Read top to bottom, the lists are also the priority order: higher wins
  when the bar runs out of colors. **Add App…** for any other
  app with a Dock badge. Click an app for its colors and switches: *Mirror badge count* (off: any
  number lights one LED), *All notifications* (the badge without a number, like Slack's dot) and what
  it shows right now. Apps you turn off stay in the sidebar, grayed. Woo warns when two apps' colors
  look alike on the bar.
- **Gmail**: installed as an app from Chrome, Edge or Brave, Gmail doesn't badge its Dock icon on its
  own, so Woo comes with a small browser extension that does. Open Gmail's page in Settings and
  click **Install Extension…**; Woo shows the steps
  ([what the extension does](privacy.md#where-the-information-comes-from)).
- **Claude**: *Needs input* and *Complete* each have a switch and a color; turning both off turns
  Claude off, and turning Claude back on turns both on. **Remove app** takes Claude out entirely
  (quick entry and the Claude Code hook too), for people who use another assistant; **Add App…**
  brings it back.
- **Calendar**: paste your calendar's secret iCal address and click **Save and Test**. In Google
  Calendar it is under Settings → your calendar → Integrate calendar → *Secret address in iCal
  format* (it ends in `basic.ics`). It is stored in your Keychain, not in a file. Add your email so
  meetings you declined are skipped. Woo fetches the feed every 5 minutes; **Save and Test** fetches
  it right away.
- **General**: turn on **Open Woo at login**. **Show Test Pattern** previews your colors, 1.5
  seconds per step: Claude (needs input, then complete), each turned-on app on its side (three
  numbered items, then the no-number color), all notifications together, then each status and the
  meeting color across the whole bar. The menu says which step is showing.
  **Dim keys when idle** (on, 5 minutes, 30%; the time runs from 10 seconds to an hour): after that
  long without typing, Woo dims the keys and leaves the light bar bright, and the next key press
  brings them back within half a second. While dimmed the keys hold still (an animated effect
  pauses). Set Wootility's own RGB dim and sleep times longer than Woo's: the keyboard's sleep turns
  the light bar off too, and Woo can't light it then.
  **Device status** turns every status off at once (microphone, camera, screen sharing and Claude
  quick entry); under it are each status and how long notifications show during one.
  **Check for updates automatically** and **Check for Updates…** are at the bottom, with Woo's
  version ([Updates](#updates)).

Requirements: macOS 14 or later, a Mac with Apple silicon (the build is arm64), and the Wooting
Background Service is fine to leave running.

### On another Mac

Download the release there too, or copy `/Applications/Woo.app` over. A build of your own
(`sh build.sh`) is signed ad hoc, not notarized, so macOS may refuse to open a copy of it on another
Mac: right-click it → **Open**, or run `xattr -dr com.apple.quarantine /Applications/Woo.app`.
Settings don't travel with the app; paste the calendar address again.

## Menu

- **Your apps**: one row per app that's turned on, left to right as on the bar, each with a small
  dot in its color (Claude gets orange for sessions that need input and cyan for finished ones). A
  filled dot is lit on the bar now; an outlined dot means nothing's waiting and shows the color the
  app lights up in once something comes in. Active statuses come first. Click an app's row to open it. Below them, a line appears only
  when something needs attention: the keyboard isn't connected, or Claude or the calendar can't be
  read.
- **Snooze This Meeting**: stops the pulse until the meeting ends (only shown while it pulses)
- **Update to Woo X…**: shows the update an automatic check found (only shown then)
- **Settings…**
- **Pause**: give the bar back to the keyboard for 15 minutes, an hour, or until you resume
- **Quit Woo**: a rainbow flows into the middle of the bar and shrinks away there, then the
  keyboard's own saved light bar comes back. (On launch it grows out from the middle with its colors
  flowing outward, then the bar shows what's waiting.)

## Updates

Woo updates itself with [Sparkle](https://sparkle-project.org). The second time you open it, it asks
whether to check for updates automatically; you can change that later in Settings → General, or
click **Check for Updates…** there any time. When there's an update Woo shows what's new and installs
it when you say so. If an automatic check finds one while you're busy in another app, Woo doesn't
pop up a window: an **Update to Woo X…** item appears in its menu instead.

Keep Woo in your Applications folder: Sparkle can't update a copy that macOS runs from Downloads or
another quarantined location.

Builds you make with `sh build.sh` never check for updates (they have no feed address), so your own
build is never replaced by a release.

What an update check sends over the network is in [Privacy](privacy.md#on-the-network).
