// The top of the menu: statuses that have the bar, then every app that's turned on, each with small
// dots in its bar colors (orange and cyan for Claude, magenta for Slack). A filled dot is lit on the
// bar now; an outlined one shows the color the app lights up in once something comes in.
import AppKit
import WooCore

struct MenuDot: Equatable {
  let color: RGB
  /// on the bar now (filled), or not (outlined)
  var lit = true
}

struct MenuRow: Equatable {
  /// the app's bundle id ("claude" for Claude), nil for a status
  let id: String?
  let name: String
  /// one per color the app can light (Claude: needs input, then complete)
  let dots: [MenuDot]
}

struct MenuRows: Equatable {
  /// statuses that have the bar (or would, but for a pause)
  var statuses: [MenuRow] = []
  /// every app that's turned on, left to right in bar order, lit or not
  var apps: [MenuRow] = []
  var isEmpty: Bool { statuses.isEmpty && apps.isEmpty }
}

extension Engine {
  func menuRows(now: Date = Date()) -> MenuRows {
    var rows = MenuRows()
    if config.statusEnabled {
      let s: [(String, RGB?)] = [
        ("Claude quick entry", quickEntry.status), ("Microphone", mic.status),
        ("Camera", camera.status), ("Screen sharing", screen.status),
      ]
      rows.statuses = s.compactMap { name, color in color.map { MenuRow(id: nil, name: name, dots: [MenuDot(color: $0)]) } }
    }
    if meeting.due(now: now) != nil {
      rows.statuses.insert(MenuRow(id: nil, name: "Meeting now", dots: [MenuDot(color: config.meeting.color.rgb())]), at: 0)
    }

    // left to right: the Left list outermost first, the Middle list, then the Right list innermost first
    let barOrder = config.column(.left) + config.column(.middle) + config.column(.right).reversed()
    // apps left off the bar for lack of colors get outlines (while a status has the bar every lane
    // is "hidden", so that only counts without one)
    let short = rows.statuses.isEmpty ? Set(composeBar(lanes: lanes(), statuses: []).hidden) : []
    rows.apps = barOrder.compactMap { appRow($0, onBar: !short.contains($0)) }
    return rows
  }

  /// The row for an app that's turned on, nil for one that's off.
  private func appRow(_ id: String, onBar: Bool) -> MenuRow? {
    if id == claude.id {
      let c = claude.config
      guard c.enabled, !c.removed else { return nil }
      var d: [MenuDot] = []
      if c.showNeedsInput { d.append(MenuDot(color: c.needsInputColor.rgb(), lit: onBar && claude.needsInput > 0)) }
      if c.showUnread { d.append(MenuDot(color: c.unreadColor.rgb(), lit: onBar && claude.unread > 0)) }
      return MenuRow(id: id, name: "Claude", dots: d)
    }
    guard let a = apps.first(where: { $0.id == id }), a.app.enabled else { return nil }
    return MenuRow(id: id, name: a.name, dots: [MenuDot(color: a.app.color.rgb(), lit: onBar && a.lane != nil)])
  }
}

enum MenuDots {
  static let height: CGFloat = 16, diameter: CGFloat = 8, gap: CGFloat = 4, outline: CGFloat = 1.25

  static func width(_ dots: [MenuDot]) -> CGFloat {
    CGFloat(dots.count) * diameter + gap * CGFloat(max(0, dots.count - 1))
  }

  /// The dots side by side, left-aligned in `minWidth` so every row's name starts in the same place.
  static func image(_ dots: [MenuDot], minWidth: CGFloat = 0) -> NSImage {
    NSImage(size: NSSize(width: max(minWidth, width(dots)), height: height), flipped: false) { _ in
      for (i, d) in dots.enumerated() {
        let r = NSRect(x: CGFloat(i) * (diameter + gap), y: (height - diameter) / 2, width: diameter, height: diameter)
        if d.lit {
          NSColor(d.color).setFill()
          NSBezierPath(ovalIn: r).fill()
        } else {
          // inset by half the line, so the ring is the same size as a filled dot
          let ring = NSBezierPath(ovalIn: r.insetBy(dx: outline / 2, dy: outline / 2))
          ring.lineWidth = outline
          NSColor(d.color).setStroke()
          ring.stroke()
        }
      }
      return true
    }
  }
}

extension NSColor {
  convenience init(_ c: RGB) {
    self.init(srgbRed: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255, blue: CGFloat(c.b) / 255, alpha: 1)
  }
}
