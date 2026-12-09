<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Resources/woo-logomark-white.svg">
    <img src="Resources/woo-logomark.svg" alt="Woo" width="320">
  </picture>
</h1>

**Your keyboard's light bar, finally telling you something useful.**

Woo is a tiny macOS menu bar app that turns the light bar on a Wooting 80HE+ into an attention
light you can read without looking away from your work.

<img src="docs/images/lightbar.jpg" alt="The light bar on a Wooting 80HE+: one cyan LED on the left, four pink LEDs on the right, and the keyboard's own blue glow between them" width="100%">

<sup>One app waiting on the left (cyan), four unread messages in another on the right (pink).</sup>

## At a glance

- **Someone's trying to reach you.** Any app that puts a number on its Dock icon, such as Messages,
  Mail, Slack, Teams, WhatsApp or Discord, gets one LED per unread, in a color you choose. Common
  apps come with their colors; add any other app in a click.
- **You're live.** The whole bar changes color while your mic, camera or screen share is on.
- **Your meeting started.** A gentle pulse when a meeting on your calendar begins, from any calendar
  you can share as an iCal link. It stops when you join a Zoom call. Use another meeting app? Turn
  off *Only meetings with a Zoom link* in Settings and snooze the pulse from the menu.
- **Your AI assistant is done.** If you use Claude, one LED for every session that needs your input
  or finished while you were away. Don't use it? Remove it in Settings.

## Made to stay out of your way

- **Private.** No permissions and no peeking: Woo knows *that* your mic is on, never what it hears.
- **Calm.** Nothing blinks or flashes for ordinary notifications.
- **Yours.** Only the apps you pick, in your colors, on the side of the bar you choose.
- **Leaves no trace.** Nothing is saved to the keyboard. Quit Woo and your own light bar is back.

## Get Woo

**[Download the latest release](https://github.com/kidhack/Woo/releases/latest)**, unzip it, move
`Woo.app` to your Applications folder and open it. Woo keeps itself up to date from there.

You need a Wooting 80HE+ and macOS 14 or later on Apple silicon.

## Learn more

- [Using Woo](docs/guide.md): everything it shows and every setting
- [Privacy](docs/privacy.md): what Woo reads, and the little it sends
- [Contributing](CONTRIBUTING.md): build it yourself, add an app, how it talks to the keyboard

> Woo is a fan project, not made by or affiliated with Wooting. It talks to the keyboard with a
> reverse-engineered protocol. It's built and tested on an 80HE+; use it at your own risk.

[MIT License](LICENSE)
