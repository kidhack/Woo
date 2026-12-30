# Privacy

Woo is built to know as little about you as it can.

- **No permissions.** Woo never asks for Accessibility, screen recording, microphone or camera
  access. It reads the same signals as the orange and green dots in your menu bar: it knows *that*
  your mic is on, never what it hears.
- **Nothing about you leaves your Mac.** Woo makes two kinds of network request: it fetches your
  calendar feed, and it checks GitHub for updates.
- **Your calendar address is a secret**, so it lives in your Keychain, not in a file.
- **Nothing is saved to the keyboard.** Woo writes only to the keyboard's memory, so quitting puts
  your own light bar right back.

The rest of this page is the detail.

## On the network

**Your calendar feed.** If you add a calendar, Woo fetches its iCal address every 5 minutes. That's
a request to your calendar provider, the same one any calendar app makes.

**Update checks.** Woo updates itself with [Sparkle](https://sparkle-project.org).

- It downloads `appcast.xml` from the latest GitHub release
  (`https://github.com/kidhack/Woo/releases/latest/download/appcast.xml`), about once a day if you
  turned automatic checks on, otherwise only when you click **Check for Updates…**. Like any web
  request it reaches GitHub with your IP address, plus a user agent naming Woo's and Sparkle's
  versions. Sparkle's optional system profile (Mac model, macOS version and so on) is turned off.
- Only when you choose to install an update does it download `Woo.zip` from that release.

Updates are signed twice: Apple's Developer ID signature and notarization, and Sparkle's own key, which
Woo checks for both the feed and the download before installing anything.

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
- **Slack and other apps**: the Dock badge, `lsappinfo info -only StatusLabel -long <bundle id>`, every
  2 seconds while the app is running. Woo knows the bundle IDs and colors of common work apps
  (Teams, Outlook, Mail, Gmail from Chrome, Messages, WhatsApp, Discord, Telegram, Signal, Zoom,
  Notion, Linear, Figma, Asana, ChatGPT, Superhuman; `Catalog.swift`), and **Add App…** also lists
  every other running app. Whether an app shows a Dock badge is up to the app. Web apps (Gmail, Jira,
  Zendesk, Intercom) have none in a browser tab; installed as a web app (Chrome: *Install page as
  app*, Safari: *Add to Dock*) many do, and then they appear under *Other running apps*.
- **Gmail**: installed as an app from Chrome, Edge or Brave, Gmail still doesn't badge its Dock icon,
  so Woo comes with a small extension that does (`Extensions/GmailBadge`). It reads the Inbox's
  unread count from Gmail's sidebar and sets the app's badge to it; it asks for no permissions and
  sends nothing anywhere. To install it, open Gmail's page in Woo's settings and click **Install
  Extension…**: Woo copies it to `~/Library/Application Support/Woo/Woo Gmail Badge`, shows that
  folder in Finder and opens the browser's extensions page. There, turn on *Developer mode*, click
  *Load unpacked* and choose the folder, then reload Gmail. Browsers only install extensions in one
  click from their store, which is why it takes these steps (and your organization may not allow
  them). Woo keeps the copy up to date when it updates; the browser loads the new version the next
  time it starts.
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

## The Keychain

Your calendar address is the only thing Woo stores in the Keychain. macOS asks once whether Woo can
read it; choose **Always Allow**. The bar works while the question is open; only the calendar waits
for the answer.

## The log

Woo's log (`~/Library/Logs/Woo.log`) never includes Claude session titles, meeting titles or your
calendar address, but it does name the apps you've added.
