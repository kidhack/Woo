// The top of the menu: what's on the bar right now, one row per app, each with colored dots that
// carry the count (an orange 2 and a cyan 1 for Claude, a magenta 5 for Slack).
import AppKit
import WooCore

/// One colored count in a menu row: a dot with the number inside, or a small plain dot when there
/// is no number (an app's badge without one, or a status).
struct MenuBadge: Equatable {
  let color: RGB
  let count: Int?
}

struct MenuRow: Equatable {
  /// the app's bundle id ("claude" for Claude), nil for a status
  let id: String?
  let name: String
  let badges: [MenuBadge]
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
      rows.statuses = s.compactMap { name, color in color.map { MenuRow(id: nil, name: name, badges: [MenuBadge(color: $0, count: nil)]) } }
    }
    if meeting.due(now: now) != nil {
      rows.statuses.insert(MenuRow(id: nil, name: "Meeting now", badges: [MenuBadge(color: config.meeting.color.rgb(), count: nil)]), at: 0)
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
      var b: [MenuBadge] = []
      if claude.needsInput > 0 { b.append(MenuBadge(color: c.needsInputColor.rgb(), count: claude.needsInput)) }
      if claude.unread > 0 { b.append(MenuBadge(color: c.unreadColor.rgb(), count: claude.unread)) }
      return MenuRow(id: id, name: "Claude", badges: b)
    }
    guard let a = apps.first(where: { $0.id == id }), a.lane != nil else { return nil }
    switch a.count {
    case .none: return nil
    case .dot: return MenuRow(id: id, name: a.name, badges: [MenuBadge(color: a.app.color.rgb(), count: nil)])
    // the real count, even when the bar shows one LED for it (Mirror badge count off)
    case .number(let n): return MenuRow(id: id, name: a.name, badges: [MenuBadge(color: a.app.color.rgb(), count: n)])
    }
  }
}

enum MenuBadgeImage {
  static let height: CGFloat = 16
  static let gap: CGFloat = 3
  static let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .bold)

  static func label(_ n: Int) -> String { n > 99 ? "99+" : "\(n)" }

  static func width(_ b: MenuBadge) -> CGFloat {
    guard let n = b.count else { return height }
    let w = (label(n) as NSString).size(withAttributes: [.font: font]).width
    return max(height, ceil(w) + 8)   // a circle for one digit, a pill for more
  }

  /// The dots side by side. `dim` for apps waiting for room on the bar.
  static func width(_ badges: [MenuBadge]) -> CGFloat {
    badges.map(width).reduce(0, +) + gap * CGFloat(max(0, badges.count - 1))
  }

  /// The dots side by side, left-aligned in `minWidth` so every row's name starts in the same place.
  /// `dim` for apps waiting for room on the bar.
  static func image(_ badges: [MenuBadge], minWidth: CGFloat = 0, dim: Bool = false) -> NSImage {
    let widths = badges.map(width)
    let size = NSSize(width: max(minWidth, width(badges)), height: height)
    return NSImage(size: size, flipped: false) { _ in
      var x: CGFloat = 0
      for (b, w) in zip(badges, widths) {
        let fill = NSColor(b.color).withAlphaComponent(dim ? 0.4 : 1)
        fill.setFill()
        if let n = b.count {
          let r = NSRect(x: x, y: 0, width: w, height: height)
          NSBezierPath(roundedRect: r, xRadius: height / 2, yRadius: height / 2).fill()
          let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor(on: b.color).withAlphaComponent(dim ? 0.7 : 1)]
          let text = label(n) as NSString, s = text.size(withAttributes: attrs)
          text.draw(at: NSPoint(x: r.midX - s.width / 2, y: r.midY - s.height / 2), withAttributes: attrs)
        } else {
          let d: CGFloat = 9
          NSBezierPath(ovalIn: NSRect(x: x + (w - d) / 2, y: (height - d) / 2, width: d, height: d)).fill()
        }
        x += w + gap
      }
      return true
    }
  }

  /// Black on light colors (yellow, cyan), white on dark ones.
  static func textColor(on c: RGB) -> NSColor {
    let l = 0.2126 * Double(c.r) + 0.7152 * Double(c.g) + 0.0722 * Double(c.b)
    return l > 150 ? .black : .white
  }
}

extension NSColor {
  convenience init(_ c: RGB) {
    self.init(srgbRed: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255, blue: CGFloat(c.b) / 255, alpha: 1)
  }
}
