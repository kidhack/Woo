# Contributing to Woo

Thanks for wanting to help! Bug reports, ideas, new apps for the catalog and code are all welcome.

## Getting set up

You need macOS 14 or later on Apple silicon and Xcode or the Command Line Tools. A Wooting 80HE+
helps, but you can do a lot without one: the tests, the layout rules and the settings window all
run without a keyboard.

```sh
git clone https://github.com/kidhack/Woo.git
cd Woo
swift test                 # run the tests
sh build.sh                # build ./build/Woo.app
sh build.sh --install      # build, copy to /Applications and open it
```

To see the settings window without clicking through it, render every page to images:

```sh
swift build && mkdir -p /tmp/woo-snap && .build/debug/Woo --snapshot-settings /tmp/woo-snap
```

The README's **Development** section explains how the code is laid out, and **Command line**
lists the debugging tools built into the app (`--status`, `--probe`, and so on).

## Easy first contributions

- **Add an app to the catalog.** Any app with a Dock badge already works through *Add App…*, but
  adding it to `Sources/WooCore/Catalog.swift` gives it a proper name and color out of the box.
- **Try Woo with your apps** and report any app whose badge doesn't show up.
- **Fix the docs.** If something in the README confused you, it will confuse the next person too.

## Making a change

1. Fork the repo and create a branch.
2. Make your change, and add or update tests in `Tests/WooCoreTests` when you change behavior.
3. Run `swift test` and make sure everything passes.
4. Open a pull request that says what you changed, why, and how you tested it (with or without a
   keyboard, and which model).

Small, focused pull requests get reviewed fastest. For anything big, like a new source or a change
to how the bar is laid out, open an issue first so we can talk it through.

## A few house rules

- **No new permissions.** Woo needs no Accessibility, screen recording or microphone access, and
  that's a feature. A change that would make macOS ask for a permission needs a really good reason
  and a discussion first.
- **Never write to the keyboard's flash.** Woo only writes to RAM, so quitting always restores the
  user's own setup. Keep it that way.
- **Keep it calm.** No blinking or flashing for ordinary notifications.
- **Keep secrets out of the repo.** The calendar address is a secret and belongs in the Keychain.
  Never commit a real feed URL, email address or token, including in test fixtures (use
  `example.com`).
- **US English** in code, comments and docs.

## Reporting a bug

Open an issue with:

- your macOS version, Mac model and keyboard model
- what you expected and what happened
- the output of `/Applications/Woo.app/Contents/MacOS/Woo --status`
- the relevant lines from `~/Library/Logs/Woo.log`

Before pasting a log, look it over: it can include your Claude session titles and app names.
Remove anything you'd rather not share. Never paste your calendar address.

## Be kind

Be welcoming and patient with each other. Everyone here is doing this for fun.

## License

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
