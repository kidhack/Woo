// Apps Woo knows by name, with a default color close to each brand that still reads on an LED. Any other
// app with a Dock badge can be added too (Settings → Apps → Add App → another running app). Web apps
// such as Gmail, Jira, Asana, Zendesk or Intercom have no Dock badge in a browser tab; installed as a
// web app (Chrome: Install page as app; Safari: Add to Dock) many of them show one.
import Foundation

public enum Catalog {
  public static let slack = Config.App(id: "com.tinyspeck.slackmacgap", name: "Slack", color: "e01e5a", dotColor: "5a0c24")

  public static let apps: [Config.App] = [
    slack,
    .init(id: "com.microsoft.teams2", name: "Microsoft Teams", color: "6264ff"),
    .init(id: "com.microsoft.Outlook", name: "Microsoft Outlook", color: "0078d4"),
    .init(id: "com.apple.mail", name: "Mail", color: "1e90ff"),
    // Gmail installed from Chrome (Install page as app): its badge needs Woo's extension
    .init(id: "com.google.Chrome.app.fmgjjmmmlfnkbppncabfkddbjimcfncm", name: "Gmail", color: "ea4335"),
    .init(id: "com.apple.MobileSMS", name: "Messages", color: "30d158"),
    .init(id: "net.whatsapp.WhatsApp", name: "WhatsApp", color: "25d366"),
    .init(id: "com.hnc.Discord", name: "Discord", color: "5865f2"),
    .init(id: "ru.keepcoder.Telegram", name: "Telegram", color: "2aabee"),
    .init(id: "org.whispersystems.signal-desktop", name: "Signal", color: "3a76f0"),
    .init(id: "us.zoom.xos", name: "Zoom", color: "0b5cff"),
    .init(id: "notion.id", name: "Notion", color: "c8c8c8"),
    .init(id: "com.linear", name: "Linear", color: "5e6ad2"),
    .init(id: "com.figma.Desktop", name: "Figma", color: "a259ff"),
    .init(id: "com.electron.asana", name: "Asana", color: "f06a6a"),
    .init(id: "com.openai.chat", name: "ChatGPT", color: "10a37f"),
    .init(id: "com.superhuman.electron", name: "Superhuman", color: "7b61ff"),
  ]

  /// The catalog entry for `id`, if Woo knows it.
  public static func app(_ id: String) -> Config.App? { apps.first { $0.id == id } }
}

public extension RGB {
  func scaled(_ f: Double) -> RGB {
    func s(_ v: UInt8) -> UInt8 { UInt8(max(0, min(255, (Double(v) * f).rounded()))) }
    return RGB(s(r), s(g), s(b))
  }
  /// A rough perceptual distance ("redmean"); under about 120, two colors are hard to tell apart on the bar.
  func distance(to o: RGB) -> Double {
    let rm = (Double(r) + Double(o.r)) / 2
    let dr = Double(r) - Double(o.r), dg = Double(g) - Double(o.g), db = Double(b) - Double(o.b)
    return ((2 + rm / 256) * dr * dr + 4 * dg * dg + (2 + (255 - rm) / 256) * db * db).squareRoot()
  }
}
