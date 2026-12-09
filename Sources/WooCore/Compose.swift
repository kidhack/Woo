// Turning what each source wants into light bar layers. The bar is horizontal: LED 0 is on the left.
//
// Status (the microphone, the camera, Claude's quick entry: something happening right now) takes over the
// whole bar; with more than one, they split it, and the colors left under the four-layer limit go to
// in-between LEDs where two statuses meet (two at once: 4 + 2 blended + 4; three: one blended LED,
// at the first edge). A notification that arrives during a status gets the bar back for a few seconds
// (NotificationPeek, sliding in and out as a push), then the status returns. The keyboard can't draw a gradient in colors of our choosing, so a blend is a solid
// layer in a mixed color. Otherwise notification lanes (Claude, Slack, other apps)
// each get a run of LEDs, one per item, filled from their side: left lanes stack rightward from LED 0,
// right lanes leftward from LED 9, and middle lanes sit side by side in a block centered on the bar,
// which grows outward (and shifts over when the sides need the room). When they need more LEDs than the bar has, every lane is scaled down
// proportionally (largest remainder, at least one LED for each lane with items), so the split still
// shows the balance between them. Overlays (the meeting pulse) then paint over the result.
//
// The 80HE+ rejects a bar profile with more than four layers (the whole upload is dropped and the bar
// keeps its previous state), so the bar is composed per LED and then compressed into runs of one color,
// one solid layer per run. Lanes come in priority order, and the lowest ones are left off when the bar
// would need more than four runs.

import Foundation

public enum Side: String, Codable, CaseIterable { case left, middle, right }

public struct Lane: Equatable {
  public let id: String
  public let side: Side
  public let colors: [RGB]   // most important first; one LED each
  public init(id: String, side: Side, colors: [RGB]) { self.id = id; self.side = side; self.colors = colors }
}

public typealias Pixels = [RGB?]
public let maxBarLayers = 4

/// LEDs per lane for item counts `counts` on a bar of `total` LEDs.
public func allocate(_ counts: [Int], total: Int) -> [Int] {
  let sum = counts.reduce(0, +)
  if sum <= total { return counts }
  let shares = counts.map { Double(total) * Double($0) / Double(sum) }
  var out = shares.map { Int($0.rounded(.down)) }
  var left = total - out.reduce(0, +)
  // largest remainder first; ties go to the earlier lane
  let order = shares.indices.sorted { a, b in
    let ra = shares[a] - Double(out[a]), rb = shares[b] - Double(out[b])
    return ra != rb ? ra > rb : a < b
  }
  for i in order where left > 0 { out[i] += 1; left -= 1 }
  // every lane with items keeps at least one LED, taken from the largest lane
  for i in counts.indices where counts[i] > 0 && out[i] == 0 {
    if let j = out.indices.filter({ out[$0] > 1 }).max(by: { out[$0] < out[$1] }) { out[j] -= 1; out[i] = 1 }
  }
  return out
}

/// Paint `colors` starting at LED `from`, moving toward `toward`, without leaving the bar.
public func paint(_ px: inout Pixels, from: Int, toward: Int, _ colors: [RGB]) {
  let step = from <= toward ? 1 : -1, room = abs(toward - from) + 1
  for (i, c) in colors.prefix(room).enumerated() { px[from + i * step] = c }
}

/// Lay the lanes out on a bar of `ledCount` LEDs. Returns the pixels and the LEDs each lane got.
public func layout(_ lanes: [Lane], ledCount: Int = Lightbar.ledCount, background: RGB? = nil) -> (pixels: Pixels, allocation: [String: Int]) {
  var px = Pixels(repeating: background, count: ledCount)
  let counts = allocate(lanes.map(\.colors.count), total: ledCount)
  func total(_ side: Side) -> Int { zip(lanes, counts).filter { $0.0.side == side }.reduce(0) { $0 + $1.1 } }
  let l = total(.left), m = total(.middle), r = total(.right)
  // centered (the extra LED of an odd split goes right), but never over the sides
  var left = 0, right = ledCount - 1, middle = max(l, min((ledCount - m + 1) / 2, ledCount - r - m))
  var alloc: [String: Int] = [:]
  for (lane, n) in zip(lanes, counts) {
    alloc[lane.id] = n
    guard n > 0 else { continue }
    let colors = Array(lane.colors.prefix(n))
    switch lane.side {
    case .left: paint(&px, from: left, toward: ledCount - 1, colors); left += n
    case .middle: paint(&px, from: middle, toward: ledCount - 1, colors); middle += n
    case .right: paint(&px, from: right, toward: 0, colors); right -= n
    }
  }
  return (px, alloc)
}

/// Number of runs of one color (each needs a layer).
public func runCount(_ px: Pixels) -> Int {
  px.indices.filter { i in px[i] != nil && (i == 0 || px[i - 1] != px[i]) }.count
}

public struct Composition: Equatable {
  public var pixels: Pixels
  /// LEDs per lane id (empty while status has the bar).
  public var allocation: [String: Int]
  /// Lanes with something to show that were left off: status had the bar, or there were no colors left.
  public var hidden: [String]

  public init(pixels: Pixels, allocation: [String: Int] = [:], hidden: [String] = []) {
    self.pixels = pixels; self.allocation = allocation; self.hidden = hidden
  }
}

/// The bar for `statuses` (whole bar, split evenly, first on the left, blended where they meet) or else `lanes` in priority order,
/// keeping as many lanes as fit in `maxRuns` colors.
public func composeBar(lanes: [Lane], statuses: [RGB], ledCount: Int = Lightbar.ledCount, background: RGB? = nil, maxRuns: Int = maxBarLayers) -> Composition {
  let lanes = lanes.filter { !$0.colors.isEmpty }
  if !statuses.isEmpty {
    let shown = Array(statuses.prefix(min(maxRuns, ledCount)))
    // spare colors become blended LEDs at the edges between statuses, first edge first
    var blends = Array(repeating: 0, count: max(0, shown.count - 1))
    var spare = min(maxRuns - shown.count, ledCount - 2 * shown.count)
    while spare > 0 && !blends.isEmpty {
      for e in blends.indices where spare > 0 { blends[e] += 1; spare -= 1 }
      if shown.count > 2 { break }   // with three or more, one blended LED per edge at most
    }
    let solid = ledCount - blends.reduce(0, +)
    var px = Pixels(repeating: background, count: ledCount)
    var at = 0
    for (i, c) in shown.enumerated() {
      let n = solid / shown.count + (i < solid % shown.count ? 1 : 0)
      paint(&px, from: at, toward: ledCount - 1, Array(repeating: c, count: n)); at += n
      guard i < blends.count else { continue }
      let m = blends[i]
      paint(&px, from: at, toward: ledCount - 1, (0..<m).map { c.mixed(with: shown[i + 1], Double($0 + 1) / Double(m + 1)) })
      at += m
    }
    return Composition(pixels: px, allocation: [:], hidden: lanes.map(\.id))
  }
  for k in stride(from: lanes.count, through: 0, by: -1) {
    let (px, alloc) = layout(Array(lanes.prefix(k)), ledCount: ledCount, background: background)
    if runCount(px) <= maxRuns || k == 0 { return Composition(pixels: px, allocation: alloc, hidden: lanes.dropFirst(k).map(\.id)) }
  }
  return Composition(pixels: Pixels(repeating: background, count: ledCount), allocation: [:], hidden: [])
}

/// One solid layer per run of identical color. More than `maxBarLayers` runs cannot be shown: the lowest
/// (last) runs are dropped and `truncated` is set.
public func runsToLayers(_ px: Pixels, max: Int = maxBarLayers) -> (layers: [[UInt8]], runs: [(RGB, Int, Int)], truncated: Bool) {
  var runs: [(RGB, Int, Int)] = []
  var i = 0
  while i < px.count {
    guard let c = px[i] else { i += 1; continue }
    var j = i
    while j + 1 < px.count, px[j + 1] == c { j += 1 }
    runs.append((c, i, j)); i = j + 1
  }
  let truncated = runs.count > max
  if truncated { runs = Array(runs.prefix(max)) }
  return (runs.map { solidLayer($0.0, $0.1, $0.2) }, runs, truncated)
}

public extension RGB {
  /// `self` moved a fraction `t` (0...1) of the way to `o`.
  func mixed(with o: RGB, _ t: Double) -> RGB {
    func m(_ a: UInt8, _ b: UInt8) -> UInt8 { UInt8((Double(a) + (Double(b) - Double(a)) * t).rounded()) }
    return RGB(m(r, o.r), m(g, o.g), m(b, o.b))
  }
}

/// While a status has the bar, a new notification (a lane gains an item, or an item changes color) slides
/// the notifications in from the right, pushing the status out to the left, shows them for `seconds`, then
/// the status slides back in from the left. Items going away don't count.
public struct NotificationPeek {
  public var seconds: TimeInterval
  /// How long each slide takes.
  public var slide: TimeInterval
  private var start: Date?, end: Date?
  private var last: [String: [RGB]]?

  public init(seconds: TimeInterval = 5, slide: TimeInterval = 0.25) { self.seconds = seconds; self.slide = slide }

  /// Note the lanes as they are `now`; returns true when an arrival started (or extended) a peek.
  @discardableResult
  public mutating func update(lanes: [Lane], statusOn: Bool, now: Date) -> Bool {
    let current = Dictionary(lanes.map { ($0.id, $0.colors) }, uniquingKeysWith: +)
    defer { last = current }
    if !statusOn || seconds <= 0 { start = nil; end = nil; return false }
    guard let last, current.contains(where: { id, colors in Self.arrived(from: last[id] ?? [], to: colors) }) else { return false }
    let shown = amount(now)
    if shown == 0 { start = now }
    else if let e = end, now >= e { start = now.addingTimeInterval(-shown * slide) }   // sliding out: turn back from here
    end = now.addingTimeInterval(seconds)
    return true
  }

  /// How much of the bar the notifications have: 0 (status), sliding, 1 (notifications).
  public func amount(_ now: Date) -> Double {
    guard let s = start, let e = end else { return 0 }
    let f = now < e ? (slide > 0 ? now.timeIntervalSince(s) / slide : 1) : (slide > 0 ? 1 - now.timeIntervalSince(e) / slide : 0)
    return max(0, min(1, f))
  }

  public func showing(_ now: Date) -> Bool { amount(now) > 0 }
  /// In the middle of a slide, or just past one (the bar needs repainting often, through the last frame).
  public func sliding(_ now: Date) -> Bool {
    guard let s = start, let e = end else { return false }
    let d = slide + 0.1
    return (now >= s && now.timeIntervalSince(s) < d) || (now >= e && now.timeIntervalSince(e) < d)
  }

  /// Whether `new` has an item `old` didn't (more of a color, or a color that wasn't there).
  static func arrived(from old: [RGB], to new: [RGB]) -> Bool {
    var counts: [RGB: Int] = [:]
    for c in old { counts[c, default: 0] += 1 }
    for c in new { counts[c, default: 0] -= 1; if counts[c]! < 0 { return true } }
    return false
  }
}

/// One frame of a push: `to` enters from the right and `from` leaves to the left as `amount` goes 0 -> 1
/// (and back the other way as it goes 1 -> 0), eased, one LED at a time.
public func pushFrame(from: Pixels, to: Pixels, amount: Double) -> Pixels {
  let n = from.count, t = max(0, min(1, amount))
  let k = Int((Double(n) * t * t * (3 - 2 * t)).rounded())
  return (0..<n).map { i in i + k < n ? from[i + k] : to[i + k - n] }
}

/// Keep `px` within `max` runs of one color: the shortest run takes its neighbor's color until it fits.
/// (A frame mid-slide can hold both bars' colors; a brief simplification beats the keyboard dropping it.)
public func fitRuns(_ px: Pixels, max: Int = maxBarLayers) -> Pixels {
  var px = px
  while runCount(px) > max {
    var runs: [(start: Int, end: Int)] = []
    var i = 0
    while i < px.count {
      guard let c = px[i] else { i += 1; continue }
      var j = i
      while j + 1 < px.count, px[j + 1] == c { j += 1 }
      runs.append((i, j)); i = j + 1
    }
    guard let r = runs.min(by: { $0.end - $0.start < $1.end - $1.start }) else { break }
    let neighbor = (r.start > 0 ? px[r.start - 1] : nil) ?? (r.end + 1 < px.count ? px[r.end + 1] : nil)
    for i in r.start...r.end { px[i] = neighbor }
  }
  return px
}

/// The test pattern: one step per thing Woo can show, in your colors, so each can be checked on the
/// keyboard. Claude, then each turned-on app in priority order (three numbered items and the no-number
/// color, on its side), then every notification together, then each status and the meeting color across
/// the whole bar.
public func testPatternSteps(_ config: Config, ledCount: Int = Lightbar.ledCount) -> [(name: String, bar: Composition)] {
  var steps: [(name: String, bar: Composition)] = []
  var lanes: [Lane] = []
  if config.claude.enabled {
    let c = config.claude
    let colors = (c.showNeedsInput ? [c.needsInputColor.rgb()] : []) + (c.showUnread ? [c.unreadColor.rgb(), c.unreadColor.rgb()] : [])
    lanes.append(Lane(id: "claude", side: c.side, colors: colors))
    steps.append(("Claude", composeBar(lanes: [lanes[0]], statuses: [], ledCount: ledCount)))
  }
  for app in config.apps.filter(\.enabled).sorted(by: { config.rank($0.id) < config.rank($1.id) }) {
    let lane = Lane(id: app.id, side: app.side, colors: Array(repeating: app.color.rgb(), count: app.mirrorCount ? 3 : 1) + (app.showDot ? [app.dot] : []))
    lanes.append(lane)
    steps.append((app.name, composeBar(lanes: [lane], statuses: [], ledCount: ledCount)))
  }
  if lanes.count > 1 { steps.append(("Notifications together", composeBar(lanes: lanes, statuses: [], ledCount: ledCount))) }
  let statuses: [(String, Bool, String)] = [
    ("Claude quick entry", config.quickEntry.enabled, config.quickEntry.color), ("Microphone", config.mic.enabled, config.mic.color),
    ("Camera", config.camera.enabled, config.camera.color), ("Screen sharing", config.screen.enabled, config.screen.color),
    ("Meeting", config.meeting.enabled, config.meeting.color),
  ]
  for (name, on, color) in statuses where on && (name == "Meeting" || config.statusEnabled) {
    steps.append((name, composeBar(lanes: [], statuses: [color.rgb()], ledCount: ledCount)))
  }
  return steps
}
