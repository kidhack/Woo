import Foundation
import WooCore

enum Legacy {
  /// Map the Node daemon's config.json onto Woo's settings. Prints no secrets.
  static func importConfig(_ path: String, includeFeed: Bool = true) -> Int32 {
    guard Bundle.main.bundleIdentifier != nil else { print("run this from inside Woo.app (Woo.app/Contents/MacOS/Woo) so settings land in the app's defaults"); return 2 }
    guard let data = FileManager.default.contents(atPath: path.expandingTilde),
          let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { print("cannot read \(path)"); return 1 }
    var c = Config.load(UserDefaults.standard.data(forKey: Store.defaultsKey))
    let cl = j["claude"] as? [String: Any] ?? [:], sl = j["slack"] as? [String: Any] ?? [:]
    let inv = j["invoke"] as? [String: Any] ?? [:], m = j["meeting"] as? [String: Any] ?? [:]
    if let v = j["brightness"] as? Int { c.brightness = v }
    if let v = j["globalEffect"] as? Bool { c.globalEffect = v }
    if let v = cl["waitingColor"] as? String { c.claude.needsInputColor = v }
    if let v = cl["doneColor"] as? String { c.claude.unreadColor = v }
    if let v = cl["doneAlert"] as? Bool { c.claude.showUnread = v }
    if let v = cl["staleMinutes"] as? Int { c.claude.staleMinutes = v }
    if let i = c.apps.firstIndex(where: { $0.id == Catalog.slack.id }) {
      if let v = sl["color"] as? String { c.apps[i].color = v }
      if let v = sl["dotColor"] as? String { c.apps[i].dotColor = v }
    }
    if let v = inv["enabled"] as? Bool { c.quickEntry.enabled = v }
    if let v = inv["app"] as? String { c.quickEntry.app = v }
    if let v = inv["color"] as? String { c.quickEntry.color = v }
    if let l = inv["layers"] as? [Int], l.count == 2 { c.quickEntry.minLayer = l[0]; c.quickEntry.maxLayer = l[1] }
    for (k, kp) in [("refreshMinutes", \Config.Meeting.refreshMinutes), ("leadMinutes", \.leadMinutes), ("giveUpMinutes", \.giveUpMinutes), ("pulseMs", \.pulseMs)] {
      if let v = m[k] as? Int { c.meeting[keyPath: kp] = v }
    }
    if let v = m["zoomOnly"] as? Bool { c.meeting.zoomOnly = v }
    if let v = m["skipFree"] as? Bool { c.meeting.skipFree = v }
    if let v = m["myEmail"] as? String { c.meeting.myEmail = v }
    if let v = m["inCallProcess"] as? String { c.meeting.inCallProcess = v }
    if let v = m["color"] as? String { c.meeting.color = v }
    if let v = m["lowColor"] as? String { c.meeting.lowColor = v }
    UserDefaults.standard.set(c.data(), forKey: Store.defaultsKey)
    print("settings imported")
    if includeFeed, let url = m["icsUrl"] as? String, !url.isEmpty {
      print(Keychain.setFeedURL(url) ? "calendar feed URL stored in the Keychain" : "could not store the calendar feed URL")
    }
    return 0
  }

  static func status() -> Int32 {
    let e = Engine()
    let c = Config.load(UserDefaults.standard.data(forKey: Store.defaultsKey))
    e.apply(c, feedURL: "")   // the calendar needs a fetch; see the menu for it
    let now = Date()
    for s in e.sources { _ = s.poll(now: now) }
    for s in e.sources where s.id != "meeting" { print(s.summary) }
    for s in e.claude.sessions { print("  \(s.state == .needsInput ? "needs input" : "unread     ")  \(s.title)") }
    let bar = e.compose(now: now)
    print("bar (left to right):", bar.pixels.map { $0?.description ?? "off" }.joined(separator: " "))
    print("LEDs:", bar.allocation.sorted { $0.key < $1.key }.map { "\(e.displayName($0.key)) \($0.value)" }.joined(separator: ", "))
    if !bar.hidden.isEmpty { print("not on the bar:", bar.hidden.map(e.displayName).joined(separator: ", ")) }
    return 0
  }
}
