import AppKit
import Foundation
import WooCore

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "--probe":
  exit(Probe.run(Array(args.dropFirst())))
case "--ics":
  // Woo --ics <file> <fromMs> <toMs>: the instances the calendar parser finds, one per line (compare with ics.js)
  guard args.count == 4, let text = try? String(contentsOfFile: args[1], encoding: .utf8), let from = Int64(args[2]), let to = Int64(args[3]) else {
    print("usage: Woo --ics <file> <fromMs> <toMs>"); exit(2)
  }
  let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
  for i in ICS.instances(text, from: from, to: to) {
    print([iso.string(from: i.startDate), iso.string(from: i.endDate), i.uid, i.title, i.status, i.transp, i.mentionsZoom ? "zoom" : "-",
           i.attendees.map { "\($0.email):\($0.partstat)" }.joined(separator: ",")].joined(separator: " | "))
  }
  exit(0)
case "--import-legacy":
  // Woo --import-legacy <config.json>: take settings (and the calendar URL, into the Keychain) from the Node version
  //   --no-feed leaves the calendar URL out
  exit(Legacy.importConfig(args.dropFirst().first(where: { !$0.hasPrefix("--") }) ?? "", includeFeed: !args.contains("--no-feed")))
case "--status":
  // Woo --status: what each source sees right now and the bar it would compose (no keyboard needed)
  exit(Legacy.status())
case "--install-hooks", "--remove-hooks":
  do {
    try args.first == "--install-hooks" ? ClaudeHooks.install() : ClaudeHooks.remove()
    print(args.first == "--install-hooks" ? "hook installed: \(ClaudeHooks.command)" : "hook removed"); exit(0)
  } catch { print("error: \(error)"); exit(1) }
case "--snapshot-settings":
  exit(SettingsSnapshot.run(args.dropFirst().first ?? "."))
default:
  break
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
