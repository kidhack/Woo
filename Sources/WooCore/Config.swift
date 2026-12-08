import Foundation

/// Everything Woo can be told, stored as one JSON value in the app's defaults. The calendar feed URL is
/// a secret and lives in the Keychain instead.
public struct Config: Codable, Equatable {
  public var brightness = 255
  /// true: alerts sit over the keyboard's own bar animation. false: Woo owns the bar and unlit LEDs are off.
  public var globalEffect = false
  public var claude = Claude()
  /// Apps whose Dock badge lights the bar (Slack, Teams, Mail, ...).
  public var apps: [App] = [Catalog.slack]
  /// Notification priority, highest first: "claude" and app ids. When the bar runs out of colors the
  /// lowest are left off. Ids not listed go last.
  public var order: [String] = ["claude", Catalog.slack.id]
  public var quickEntry = QuickEntry()
  public var mic = Mic()
  public var camera = Camera()
  public var screen = Screen()
  /// false: no status lights the bar (microphone, camera, screen sharing, quick entry)
  public var statusEnabled = true
  /// During a status, a new notification shows the notifications for this long (0: never).
  public var peekSeconds = 5
  /// After this long without typing, dim the keys (the light bar stays as it is).
  public var dimKeys = DimKeys()
  public var meeting = Meeting()

  public struct Claude: Codable, Equatable {
    public var enabled = true
    /// Taken out of Woo (Settings → Remove app): off, and listed only under Add App.
    public var removed = false
    public var side = Side.left
    public var needsInputColor = "ff6a00"
    public var unreadColor = "00c8ff"
    public var showNeedsInput = true
    public var showUnread = true
    /// sessions with no activity for this long are ignored
    public var staleMinutes = 240
    public var sessionsDir = "~/Library/Application Support/Claude/claude-code-sessions"

    // The Settings switches. Turning off both kinds of session turns Claude off; turning Claude back on with
    // both off turns both on, so the switch never means "on, showing nothing".
    public var sessionsOn: Bool {
      get { enabled }
      set { enabled = newValue; if newValue, !showNeedsInput, !showUnread { showNeedsInput = true; showUnread = true } }
    }
    public var needsInputOn: Bool {
      get { showNeedsInput }
      set { showNeedsInput = newValue; if !newValue, !showUnread { enabled = false } }
    }
    public var completeOn: Bool {
      get { showUnread }
      set { showUnread = newValue; if !newValue, !showNeedsInput { enabled = false } }
    }
  }
  /// An app whose Dock badge Woo reads: a number lights that many LEDs (one with `mirrorCount` off),
  /// anything else (Slack's dot, "!") lights one LED in `dotColor` (none with `showDot` off).
  public struct App: Codable, Equatable, Identifiable {
    /// bundle identifier
    public var id: String
    public var name: String
    public var enabled = true
    public var side = Side.right
    public var color: String
    /// "" means a dim version of `color`
    public var dotColor = ""
    /// false: a numbered badge lights one LED, whatever the number
    public var mirrorCount = true
    /// false: a badge without a number (Slack's unread channels) lights nothing
    public var showDot = true
    public init(id: String, name: String, color: String, dotColor: String = "", side: Side = .right, enabled: Bool = true) {
      self.id = id; self.name = name; self.color = color; self.dotColor = dotColor; self.side = side; self.enabled = enabled
    }
    // tolerant decoding, so an app saved by an older Woo (missing newer keys) still loads
    public init(from d: Decoder) throws {
      let c = try d.container(keyedBy: CodingKeys.self)
      id = try c.decode(String.self, forKey: .id)
      name = try c.decodeIfPresent(String.self, forKey: .name) ?? id
      enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
      side = try c.decodeIfPresent(Side.self, forKey: .side) ?? .right
      color = try c.decodeIfPresent(String.self, forKey: .color) ?? "ffffff"
      dotColor = try c.decodeIfPresent(String.self, forKey: .dotColor) ?? ""
      mirrorCount = try c.decodeIfPresent(Bool.self, forKey: .mirrorCount) ?? true
      showDot = try c.decodeIfPresent(Bool.self, forKey: .showDot) ?? true
    }
    public var dot: RGB { RGB(hex: dotColor) ?? color.rgb().scaled(0.35) }
  }
  public struct QuickEntry: Codable, Equatable {
    public var enabled = true
    public var app = "Claude"
    public var minLayer = 1
    public var maxLayer = 1000
    public var color = "ff8c00"
  }
  public struct Mic: Codable, Equatable {
    public var enabled = true
    public var color = "ffc800"
  }
  public struct Camera: Codable, Equatable {
    public var enabled = true
    public var color = "00d25a"
  }
  public struct Screen: Codable, Equatable {
    public var enabled = true
    public var color = "8c50ff"
  }
  public struct DimKeys: Codable, Equatable {
    public var enabled = true
    /// seconds without typing before the keys dim
    public var seconds = 300
    /// brightness while dimmed, percent of normal
    public var percent = 30
  }
  public struct Meeting: Codable, Equatable {
    public var enabled = true
    public var refreshMinutes = 5
    public var leadMinutes = 1
    public var giveUpMinutes = 10
    public var zoomOnly = true
    public var skipFree = true
    public var myEmail = ""
    public var inCallProcess = "CptHost"
    public var color = "ffffff"
    public var lowColor = "303030"
    public var pulseMs = 700
  }

  /// Remove Claude, for people who use another assistant. Quick entry goes too: it's Claude's.
  public mutating func removeClaude() {
    claude.removed = true; claude.enabled = false; quickEntry.enabled = false
    order.removeAll { $0 == "claude" }
  }
  /// Add Claude back, on, at the bottom of the priority order (like any app added).
  public mutating func addClaude() {
    claude.removed = false; claude.sessionsOn = true; quickEntry.enabled = true
    order = order.filter { $0 != "claude" } + ["claude"]
  }

  /// Where `id` ("claude" or an app id) sits in the priority order.
  public func rank(_ id: String) -> Int { order.firstIndex(of: id) ?? order.count }

  // ----- where notifications go (Settings → Apps: Left, Middle and Right lists) -----

  /// "claude" (unless removed) and every app, in priority order.
  public var ordered: [String] {
    let ids = (claude.removed ? [] : ["claude"]) + apps.map(\.id)
    return ids.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
  }
  public func side(of id: String) -> Side {
    id == "claude" ? claude.side : apps.first { $0.id == id }?.side ?? .right
  }
  /// The ids on one side, in order (outermost first; for the middle, left to right).
  public func column(_ side: Side) -> [String] { ordered.filter { self.side(of: $0) == side } }

  /// Put `id` at `index` in `side`'s list. The priority order becomes the lists read top to bottom:
  /// Left, then Middle, then Right.
  public mutating func place(_ id: String, side: Side, at index: Int) {
    if id == "claude" { claude.side = side } else if let i = apps.firstIndex(where: { $0.id == id }) { apps[i].side = side }
    var lists = Side.allCases.map { s in column(s).filter { $0 != id } }
    let k = Side.allCases.firstIndex(of: side)!
    lists[k].insert(id, at: max(0, min(index, lists[k].count)))
    order = lists.flatMap { $0 }
  }
  /// One step up or down the lists, across into the next list at either end.
  public mutating func step(_ id: String, by d: Int) {
    let s = side(of: id), list = column(s), i = list.firstIndex(of: id) ?? 0
    let k = Side.allCases.firstIndex(of: s)!
    if list.indices.contains(i + d) { place(id, side: s, at: i + d) }
    else if Side.allCases.indices.contains(k + d) {
      let next = Side.allCases[k + d]
      place(id, side: next, at: d < 0 ? column(next).count : 0)
    }
  }
  public func canStep(_ id: String, by d: Int) -> Bool {
    let all = Side.allCases.flatMap { column($0) }
    guard let i = all.firstIndex(of: id) else { return false }
    return d < 0 ? (i > 0 || side(of: id) != .left) : (i < all.count - 1 || side(of: id) != .right)
  }

  public init() {}

  /// Decode stored settings over the defaults, so settings saved by an older Woo (missing newer keys) still load.
  public static func load(_ data: Data?) -> Config {
    guard let data, var stored = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let defaults = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(Config())) as? [String: Any] else { return Config() }
    func merge(_ a: [String: Any], _ b: [String: Any]) -> [String: Any] {
      var out = a
      for (k, v) in b where a[k] != nil {
        if let av = a[k] as? [String: Any], let bv = v as? [String: Any] { out[k] = merge(av, bv) } else { out[k] = v }
      }
      return out
    }
    // settings from before the apps list had a "slack" section
    if stored["apps"] == nil, let sl = stored["slack"] as? [String: Any] {
      var app = (defaults["apps"] as? [[String: Any]])?.first ?? [:]
      for k in ["enabled", "color", "dotColor"] { if let v = sl[k] { app[k] = v } }
      stored["apps"] = [app]
    }
    // dimKeys.minutes became dimKeys.seconds
    if var d = stored["dimKeys"] as? [String: Any], d["seconds"] == nil, let m = d["minutes"] as? Int {
      d["seconds"] = m * 60; stored["dimKeys"] = d
    }
    guard let merged = try? JSONSerialization.data(withJSONObject: merge(defaults, stored)),
          let c = try? JSONDecoder().decode(Config.self, from: merged) else { return Config() }
    return c
  }
  public func data() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }
}

public extension String {
  /// "ff6a00" -> RGB, falling back to `fallback` for anything that does not parse.
  func rgb(_ fallback: RGB = .black) -> RGB { RGB(hex: self) ?? fallback }
  var expandingTilde: String { (self as NSString).expandingTildeInPath }
}
