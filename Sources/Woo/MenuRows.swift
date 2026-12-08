// The top of the menu: what's on the bar right now, one row per app, each with small dots in the
// bar's colors (orange and cyan for Claude, magenta for Slack).
import AppKit
import WooCore

struct MenuRow: Equatable {
  /// the app's bundle id ("claude" for Claude), nil for a status
  let id: String?
  let name: String
  /// one per color the app has lit (Claude: needs input, then complete)
  let dots: [RGB]
}

struct MenuRows: Equatable {
  /// statuses that have the bar (or would, but for a pause)
  var statuses: [MenuRow] = []
  /// notifications, left to right as they sit on the bar
  var onBar: [MenuRow] = []
  /// notifications waiting because the keyboard ran out of colors
  var waiting: [MenuRow] = []
  var isEmpty: Bool { statuses.isEmpty && onBar.isEmpty && waiting.isEmpty }
}

extension Engine {
  func menuRows(now: Date = Date()) -> MenuRows {
    var rows = MenuRows()
    if config.statusEnabled {
      let s: [(String, RGB?)] = [
        ("Claude quick entry", quickEntry.status), ("Microphone", mic.status),
        ("Camera", camera.status), ("Screen sharing", screen.status),
      ]
      rows.statuses = s.compactMap { name, color in color.map { MenuRow(id: nil, name: name, dots: [$0]) } }
    }
    if meeting.due(now: now) != nil {
      rows.statuses.insert(MenuRow(id: nil, name: "Meeting now", dots: [config.meeting.color.rgb()]), at: 0)
    }

    // left to right: the Left list outermost first, the Middle list, then the Right list innermost first
    let barOrder = config.column(.left) + config.column(.middle) + config.column(.right).reversed()
    // while a status has the bar every lane is "hidden"; only a shortage of colors means waiting
    let short = rows.statuses.isEmpty ? Set(composeBar(lanes: lanes(), statuses: []).hidden) : []
    for id in barOrder {
      guard let row = notificationRow(id) else { continue }
      if short.contains(id) { rows.waiting.append(row) } else { rows.onBar.append(row) }
    }
    return rows
  }

  /// The row for an app with something lit, nil when it shows nothing.
  private func notificationRow(_ id: String) -> MenuRow? {
    if id == claude.id {
      guard claude.lane != nil else { return nil }
      let c = claude.config
      var d: [RGB] = []
      if claude.needsInput > 0 { d.append(c.needsInputColor.rgb()) }
      if claude.unread > 0 { d.append(c.unreadColor.rgb()) }
      return MenuRow(id: id, name: "Claude", dots: d)
    }
    guard let a = apps.first(where: { $0.id == id }), a.lane != nil else { return nil }
    return MenuRow(id: id, name: a.name, dots: [a.app.color.rgb()])
  }
}

enum MenuDots {
  static let height: CGFloat = 16, diameter: CGFloat = 8, gap: CGFloat = 4

  static func width(_ dots: [RGB]) -> CGFloat {
    CGFloat(dots.count) * diameter + gap * CGFloat(max(0, dots.count - 1))
  }

  /// The dots side by side, left-aligned in `minWidth` so every row's name starts in the same place.
  /// `dim` for apps waiting for room on the bar.
  static func image(_ dots: [RGB], minWidth: CGFloat = 0, dim: Bool = false) -> NSImage {
    NSImage(size: NSSize(width: max(minWidth, width(dots)), height: height), flipped: false) { _ in
      for (i, c) in dots.enumerated() {
        NSColor(c).withAlphaComponent(dim ? 0.4 : 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: CGFloat(i) * (diameter + gap), y: (height - diameter) / 2, width: diameter, height: diameter)).fill()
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
