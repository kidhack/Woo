# Contributing to Woo

Thanks for wanting to help! Bug reports, ideas, new apps for the catalog and code are all welcome.

## Getting set up

You need macOS 14 or later on Apple silicon and Xcode or the Command Line Tools (the app icon needs
Xcode: it's an Icon Composer file, `Resources/AppIcon.icon`, compiled by `actool`). A Wooting 80HE+
helps, but you can do a lot without one: the tests, the layout rules and the settings window all
run without a keyboard.

```sh
git clone https://github.com/kidhack/Woo.git
cd Woo
swift test                 # run the tests
node Tests/Extensions/gmail-badge.test.js   # the Gmail badge extension's test (needs Node)
sh build.sh                # build ./build/Woo.app
sh build.sh --install      # build, copy to /Applications and open it
```

`build.sh` signs the app ad hoc, so you don't need a certificate. Your builds don't check for updates,
so a release never replaces them; `swift build` fetches [Sparkle](https://sparkle-project.org), the
update framework, the first time.

To see the settings window without clicking through it, render every page to images:

```sh
swift build && mkdir -p /tmp/woo-snap && .build/debug/Woo --snapshot-settings /tmp/woo-snap
```

[How the code is laid out](#how-the-code-is-laid-out) is below, and [Command line](#command-line)
lists the debugging tools built into the app (`--status`, `--probe`, and so on).

## Easy first contributions

- **Add an app to the catalog.** Any app with a Dock badge already works through *Add App…*, but
  adding it to `Sources/WooCore/Catalog.swift` gives it a proper name and color out of the box.
- **Try Woo with your apps** and report any app whose badge doesn't show up.
- **Fix the docs.** If something in the README or [docs](docs) confused you, it will confuse the next
  person too.

## Making a change

1. Fork the repo and create a branch.
2. Make your change, and add or update tests in `Tests/WooCoreTests` when you change behavior
   (`Tests/Extensions` for the Gmail badge extension).
3. Run `swift test` (and the extension's test, if you changed it) and make sure everything passes.
4. Open a pull request that says what you changed, why, and how you tested it (with or without a
   keyboard, and which model).
   CI runs the tests and builds `Woo.app` on every pull request.

Found a security problem? Report it privately: see [SECURITY.md](SECURITY.md).

Small, focused pull requests get reviewed fastest. For anything big, like a new source or a change
to how the bar is laid out, open an issue first so we can talk it through.

## A few house rules

- **No new permissions.** Woo needs no Accessibility, screen recording or microphone access, and
  that's a feature. A change that would make macOS ask for a permission needs a really good reason
  and a discussion first.
- **Never write to the keyboard's flash.** Woo only writes to RAM, so quitting always restores the
  user's own setup. Keep it that way.
- **Keep it calm.** No blinking or flashing for ordinary notifications.
- **No new network requests.** Woo fetches the calendar feed and checks GitHub for updates, and
  that's all. Anything more needs a discussion first, and [docs/privacy.md](docs/privacy.md) must say
  what it sends.
- **Keep secrets out of the repo.** The calendar address is a secret and belongs in the Keychain.
  Never commit a real feed URL, email address or token, including in test fixtures (use
  `example.com`).
- **US English** in code, comments and docs.

## How the code is laid out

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

## Signing and the Keychain

macOS asks once whether Woo can read its Keychain item; choose **Always Allow**. The bar works while
the question is open; only the calendar waits for the answer. Releases are signed with a Developer
ID, so every release counts as the same app and updates don't ask again. `build.sh` signs ad hoc but
pins the signature's requirement to the bundle id, so later builds of your own count as the same app
too (the default ad hoc requirement is the build's hash, which changes every time). The trade-off:
any app signed with Woo's bundle id could read the item without asking. Switching between a release
and a build of your own changes the signature, so macOS asks once more; choose **Always Allow** again.

## Legacy

`legacy/` holds the Node daemon Woo replaced, for reference. Its `config.json` (which held the
calendar URL) and its compiled helper are kept out of git. `Woo --import-legacy <path to config.json>`
reads that config.json if you have one.

## Releasing

Releases are published by the maintainer with `release.sh`, which needs things that only exist on the
maintainer's Mac:

- a **Developer ID Application** certificate in the login Keychain (`release.sh` finds it, or takes
  `WOO_SIGN_IDENTITY`; it's never written in the repo)
- notarization credentials saved as the notarytool profile `woo`
  (`xcrun notarytool store-credentials woo`)
- Sparkle's private signing key in the login Keychain (made once with Sparkle's `generate_keys`, in
  `.build/artifacts/sparkle/Sparkle/bin/`); its public key is `SPARKLE_PUBLIC_KEY` in `build.sh`. A
  backup is kept outside the Keychain: without the key, existing installs can't update.

```sh
git switch main && git pull
sh release.sh 1.2.0 notes.md      # notes.md: the release notes, in Markdown
```

It builds with the hardened runtime, notarizes and staples the app, zips it, signs the zip and the
appcast with Sparkle's key, and creates the GitHub release `v1.2.0` with `Woo.zip` and `appcast.xml`
attached. Nothing is committed: installed copies read the appcast from the latest release. Versions
are `X.Y.Z` (Y and Z under 100), and each release must be higher than the last.

## Reporting a bug

Open an issue with:

- your macOS version, Mac model and keyboard model
- what you expected and what happened
- the output of `/Applications/Woo.app/Contents/MacOS/Woo --status`
- the relevant lines from `~/Library/Logs/Woo.log`

Woo's log never includes Claude session titles, meeting titles or your calendar address, but it
does name the apps you've added. Look it over before pasting.

## Be kind

Be welcoming and patient with each other. Everyone here is doing this for fun.

## License

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
