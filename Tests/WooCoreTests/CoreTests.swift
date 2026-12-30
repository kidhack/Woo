import Foundation
import IOKit.hid
import Testing
@testable import WooCore

// Reference bytes come from the Node version (wootbar.js), which drove the keyboard correctly.
@Test func solidLayerMatchesNode() {
  #expect(solidLayer(RGB(255, 106, 0), 0, 2) == [50, 12, 8, 128, 212, 253, 255, 15, 18, 4, 8, 0, 16, 2])
}

@Test func profileMatchesNode() {
  let p = ledBarProfile(layers: [solidLayer(RGB(255, 106, 0), 0, 2), solidLayer(RGB(0, 200, 255), 3, 3)], inheritGlobal: false, brightness: 255)
  #expect(p == [8, 1, 18, 14, 50, 12, 8, 128, 212, 253, 255, 15, 18, 4, 8, 0, 16, 2, 18, 14, 50, 12, 8, 255, 145, 131, 248, 15, 18, 4, 8, 3, 16, 3, 24, 0, 32, 255, 1])
}

@Test func protobufRoundTrip() {
  let f = PB.fields(PB.varint(1, 300) + PB.len(2, [1, 2, 3]))
  #expect(f.count == 2)
  #expect(f[0].value == 300)
  #expect(f[1].bytes == [1, 2, 3])
}

@Test func outputReportFraming() throws {
  let small = try Lightbar.frame(cmd: .setLedBar, slot: 2, save: false, body: [1, 2, 3])
  #expect(small.id == 1 && small.bytes.count == 33)
  #expect(Array(small.bytes.prefix(10)) == [1, 0xd1, 0xda, 32, 4, 3, 0, 1, 2, 3])
  #expect(try Lightbar.frame(cmd: .setLedBar, slot: 0, save: false, body: Array(repeating: 0, count: 26)).id == 1)   // 32 bytes
  #expect(try Lightbar.frame(cmd: .setLedBar, slot: 0, save: false, body: Array(repeating: 0, count: 27)).id == 2)   // 33 bytes
  #expect(try Lightbar.frame(cmd: .setLedBar, slot: 0, save: false, body: Array(repeating: 0, count: 100)).bytes.count == 255)
  #expect(throws: LightbarError.self) { try Lightbar.frame(cmd: .setLedBar, slot: 0, save: false, body: Array(repeating: 0, count: 2100)) }
}

@Test func rgbHex() {
  #expect(RGB(hex: "#FF6a00") == RGB(255, 106, 0))
  #expect(RGB(hex: "nope") == nil)
  #expect(RGB(255, 106, 0).hex == "ff6a00")
  #expect(RGB(rgb565: 0xffff) == RGB(255, 255, 255))
  #expect(RGB(rgb565: 0) == RGB(0, 0, 0))
}

// The split the Node version used: round(10 * nc / (nc + ns)), at least one LED each.
@Test(arguments: [
  ([2, 7], [2, 7]), ([5, 5], [5, 5]), ([3, 17], [2, 8]), ([1, 30], [1, 9]), ([30, 1], [9, 1]), ([15, 5], [8, 2]),
  ([0, 12], [0, 10]), ([12, 0], [10, 0]), ([0, 0], [0, 0]), ([4, 4, 4], [4, 3, 3]), ([1, 1, 40], [1, 1, 8]),
] as [([Int], [Int])])
func allocation(counts: [Int], expected: [Int]) {
  #expect(allocate(counts, total: 10) == expected)
}

@Test func layoutStacksLanesFromTheirSides() {
  let o = RGB(255, 106, 0), c = RGB(0, 200, 255), s = RGB(224, 30, 90)
  let lanes = [Lane(id: "claude", side: .left, colors: [o, o, c]), Lane(id: "slack", side: .right, colors: [s, s])]
  let (px, alloc) = layout(lanes)
  #expect(px == [o, o, c, nil, nil, nil, nil, nil, s, s])
  #expect(alloc == ["claude": 3, "slack": 2])
}

@Test func runsCompressAndCapAtFourLayers() {
  let a = RGB(1, 0, 0), b = RGB(0, 1, 0)
  let r = runsToLayers([a, a, b, nil, a, nil, b, b, nil, a])
  #expect(r.truncated)
  #expect(r.layers.count == 4)
  #expect(r.runs.map { [$0.1, $0.2] } == [[0, 1], [2, 2], [4, 4], [6, 7]])
  #expect(!runsToLayers([a, a, a, a, a, b, b, b, b, b]).truncated)
}

@Test func configLoadsOverDefaults() {
  let stored = #"{"brightness": 128, "claude": {"unreadColor": "123456"}, "unknown": 1}"#.data(using: .utf8)
  let c = Config.load(stored)
  #expect(c.brightness == 128)
  #expect(c.claude.unreadColor == "123456")
  #expect(c.claude.needsInputColor == "ff6a00")
  #expect(c.meeting.giveUpMinutes == 10)
  #expect(Config.load(nil) == Config())
}

@Test func dockBadge() {
  #expect(BadgeSource.parseBadge(#""StatusLabel"=[ "label"="12" ]"#) == "12")
  // macOS 27 with -long: a badge, then no badge
  let badge = "\"LSASN\"=ASN:0x0-0x3c03c:\n\"StatusLabel\"={ \"label\"=\"13\" }\n"
  #expect(BadgeSource.answersStatusLabel(badge) && BadgeSource.parseBadge(badge) == "13")
  let noBadge = "\"LSASN\"=ASN:0x0-0x4b04b:\n"
  #expect(BadgeSource.answersStatusLabel(noBadge) && BadgeSource.parseBadge(noBadge) == nil)
  // macOS 27 without -long: a summary of the app, which is not an answer
  let summary = "[ NULL ]  ASN:0x0-0x3c03c: \n    bundleID=[ NULL ] \n    bundle path=[ NULL ] \n"
  #expect(!BadgeSource.answersStatusLabel(summary) && BadgeSource.parseBadge(summary) == nil)
  #expect(!BadgeSource.answersStatusLabel(""))
  #expect(BadgeSource.count("12") == .number(12))
  #expect(BadgeSource.count("•") == .dot)
  #expect(BadgeSource.count("") == BadgeSource.Count.none)
  #expect(BadgeSource.count(nil) == BadgeSource.Count.none)
}

@Test func badgeSourceLanes() {
  var badge: String? = "3"
  let mail = BadgeSource(app: Config.App(id: "com.apple.mail", name: "Mail", color: "1e90ff", side: .left))
  mail.readBadge = { _ in badge }
  #expect(mail.poll(now: Date()))
  #expect(mail.lane == Lane(id: "com.apple.mail", side: .left, colors: Array(repeating: RGB(30, 144, 255), count: 3)))
  #expect(mail.summary == "Mail: 3 unread")
  badge = "!"
  _ = mail.poll(now: Date())
  #expect(mail.lane?.colors == [RGB(30, 144, 255).scaled(0.35)])   // no dot color set: a dim version
  #expect(!mail.poll(now: Date()))
  mail.app.enabled = false
  #expect(mail.poll(now: Date()))
  #expect(mail.lane == nil)
}

@Test func statusTakesTheWholeBar() {
  let y = RGB(255, 200, 0), g = RGB(0, 210, 90), o = RGB(255, 106, 0)
  let lanes = [Lane(id: "claude", side: .left, colors: [o])]
  let one = composeBar(lanes: lanes, statuses: [y])
  #expect(one.pixels == Pixels(repeating: y, count: 10))
  #expect(one.hidden == ["claude"])
  // two: 4 + 2 blended + 4, four colors in all
  let two = composeBar(lanes: lanes, statuses: [y, g])
  #expect(two.pixels == [y, y, y, y, y.mixed(with: g, 1.0 / 3), y.mixed(with: g, 2.0 / 3), g, g, g, g])
  #expect(runCount(two.pixels) == 4)
  // three: one blended LED, at the first edge
  let three = composeBar(lanes: [], statuses: [o, y, g])
  #expect(three.pixels == [o, o, o, o.mixed(with: y, 0.5), y, y, y, g, g, g])
  #expect(runCount(three.pixels) == 4)
  // four: no colors left to blend with
  let four = composeBar(lanes: [], statuses: [o, y, g, RGB(0, 0, 255)])
  #expect(runCount(four.pixels) == 4)
  #expect(four.pixels.allSatisfy { $0 != nil })
}

@Test func mixing() {
  let y = RGB(255, 200, 0), g = RGB(0, 210, 90)
  #expect(y.mixed(with: g, 0) == y)
  #expect(y.mixed(with: g, 1) == g)
  #expect(y.mixed(with: g, 0.5) == RGB(128, 205, 45))
}

@Test func newNotificationPeeksThroughStatus() {
  let o = RGB(255, 106, 0), c = RGB(0, 200, 255), s = RGB(224, 30, 90)
  let t0 = Date()
  var peek = NotificationPeek(seconds: 5, slide: 0)
  func update(_ lanes: [Lane], _ statusOn: Bool, _ t: Date) -> Bool { peek.update(lanes: lanes, statusOn: statusOn, now: t) }
  let one = [Lane(id: "claude", side: .left, colors: [c])]
  // what's already there when a status starts doesn't count
  #expect(!update(one, false, t0))
  #expect(!update(one, true, t0 + 1))
  #expect(!peek.showing(t0 + 1))
  // a new app item: notifications for 5 s
  let two = one + [Lane(id: "slack", side: .right, colors: [s])]
  #expect(update(two, true, t0 + 2))
  #expect(peek.showing(t0 + 6.9))
  #expect(!peek.showing(t0 + 7))
  // an item going away doesn't count; a color change (unread -> needs input) does
  #expect(!update([Lane(id: "slack", side: .right, colors: [s])], true, t0 + 8))
  #expect(update([Lane(id: "claude", side: .left, colors: [o]), Lane(id: "slack", side: .right, colors: [s])], true, t0 + 9))
  // the status ending stops the peek; 0 s turns it off
  #expect(!update(two, false, t0 + 10))
  #expect(!peek.showing(t0 + 10))
  peek.seconds = 0
  #expect(!update(two + [Lane(id: "mail", side: .right, colors: [c])], true, t0 + 11))
}

@Test func peekSlidesInAndOut() {
  let c = RGB(0, 200, 255), s = RGB(224, 30, 90)
  let t0 = Date()
  var peek = NotificationPeek(seconds: 5, slide: 1)
  func update(_ lanes: [Lane], _ t: Date) -> Bool { peek.update(lanes: lanes, statusOn: true, now: t) }
  _ = update([], t0)
  #expect(update([Lane(id: "slack", side: .right, colors: [s])], t0))
  #expect(peek.amount(t0) == 0 && peek.sliding(t0))
  #expect(abs(peek.amount(t0 + 0.5) - 0.5) < 1e-9)
  #expect(peek.amount(t0 + 3) == 1 && !peek.sliding(t0 + 3))
  #expect(abs(peek.amount(t0 + 5.5) - 0.5) < 1e-9 && peek.sliding(t0 + 5.5))
  #expect(peek.amount(t0 + 6.2) == 0 && !peek.showing(t0 + 6.2))
  // another notification while sliding out: turns back from where it is
  #expect(update([Lane(id: "slack", side: .right, colors: [s, s])], t0 + 5.25))
  #expect(abs(peek.amount(t0 + 5.25) - 0.75) < 1e-9)
  #expect(peek.amount(t0 + 5.5) == 1)
  #expect(peek.amount(t0 + 10.25) == 1 && peek.amount(t0 + 11.25) == 0)

  let y = RGB(255, 200, 0), g = RGB(0, 210, 90)
  let status = Pixels(repeating: y, count: 10), notes: Pixels = [c, nil, nil, nil, nil, nil, nil, nil, s, s]
  #expect(pushFrame(from: status, to: notes, amount: 0) == status)
  #expect(pushFrame(from: status, to: notes, amount: 1) == notes)
  #expect(pushFrame(from: status, to: notes, amount: 0.5) == Pixels(repeating: y, count: 5) + Array(notes.prefix(5)))
  // too many colors mid-slide: the shortest runs give way
  let busy: Pixels = [y, y, y, g.mixed(with: y, 0.5), g, g, c, nil, s, s]
  let fit = fitRuns(busy)
  #expect(runCount(fit) <= 4)
  #expect(fit[0] == y && fit[9] == s)
}

@Test func testPatternPreviewsEverything() {
  var c = Config()
  c.apps = [Catalog.slack, Catalog.app("com.apple.mail")!, Config.App(id: "x.off", name: "Off", color: "123456", enabled: false)]
  c.order = ["claude", "com.apple.mail", Catalog.slack.id]
  c.screen.enabled = false
  let steps = testPatternSteps(c)
  #expect(steps.map(\.name) == ["Claude", "Mail", "Slack", "Notifications together", "Claude quick entry", "Microphone", "Camera", "Meeting"])
  let slack = steps[2].bar.pixels, red = RGB(hex: "e01e5a")!
  #expect(Array(slack.suffix(4)) == [Catalog.slack.dot, red, red, red])   // from the right: three numbered, then the dot
  #expect(steps[0].bar.pixels.prefix(3) == [RGB(hex: "ff6a00"), RGB(hex: "00c8ff"), RGB(hex: "00c8ff")])
  #expect(steps[5].bar.pixels == Pixels(repeating: RGB(hex: "ffc800")!, count: 10))
  #expect(steps.allSatisfy { runCount($0.bar.pixels) <= maxBarLayers })
}

@Test func lowestPriorityLanesWaitWhenColorsRunOut() {
  let o = RGB(255, 106, 0), c = RGB(0, 200, 255), s = RGB(224, 30, 90), m = RGB(30, 144, 255), t = RGB(98, 100, 255)
  let lanes = [Lane(id: "claude", side: .left, colors: [o, c]), Lane(id: "slack", side: .right, colors: [s]),
               Lane(id: "mail", side: .right, colors: [m, m]), Lane(id: "teams", side: .right, colors: [t])]
  let bar = composeBar(lanes: lanes, statuses: [])
  #expect(bar.pixels == [o, c, nil, nil, nil, nil, nil, m, m, s])
  #expect(bar.hidden == ["teams"])
  #expect(runCount(bar.pixels) == 4)
  #expect(composeBar(lanes: Array(lanes.prefix(2)), statuses: []).hidden.isEmpty)
}

@Test func oldSettingsMigrate() {
  let stored = #"{"claude": {"needsInputColor": "d1a500"}, "slack": {"enabled": false, "color": "123456", "dotColor": "010101", "app": "Slack"}, "quickEntry": {"leds": 10}, "mic": {"leds": 2}}"#
  let c = Config.load(stored.data(using: .utf8))
  #expect(c.claude.needsInputColor == "d1a500")
  #expect(c.apps.count == 1)
  #expect(c.apps[0].id == Catalog.slack.id)
  #expect(c.apps[0].enabled == false && c.apps[0].color == "123456" && c.apps[0].dotColor == "010101")
  #expect(c.order == ["claude", Catalog.slack.id])
  #expect(c.claude.side == .left && c.apps[0].side == .right)
  // an app saved without newer keys still loads
  let partial = Config.load(#"{"apps": [{"id": "com.apple.mail", "name": "Mail"}]}"#.data(using: .utf8))
  #expect(partial.apps.map(\.id) == ["com.apple.mail"])
  #expect(partial.apps[0].enabled)
}

@Test func cameraSource() {
  let cam = CameraSource()
  var on = ["MacBook Pro Camera"]
  cam.lookup = { on }
  #expect(cam.poll(now: Date()))
  #expect(cam.status == RGB(0, 210, 90))
  #expect(cam.summary == "Camera: on (MacBook Pro Camera)")
  on = []
  #expect(cam.poll(now: Date()))
  #expect(cam.status == nil)
  _ = CameraSource.runningCameras()   // runs without permission
}

@Test func screenShareSource() {
  let src = ScreenShareSource()
  var on = false
  src.lookup = { on }
  var logged: [String] = []
  src.log = { logged.append($0) }
  #expect(!src.poll(now: Date()))
  #expect(src.summary == "Screen sharing: off")
  on = true
  #expect(src.poll(now: Date()))
  #expect(src.status == RGB(140, 80, 255))
  #expect(src.summary == "Screen sharing: on")
  #expect(logged == ["screen sharing: on"])
  src.config.enabled = false
  #expect(src.poll(now: Date()))
  #expect(src.status == nil)
  src.lookup = nil
  src.config.enabled = true
  #expect(src.summary == "Screen sharing: can't be detected on this macOS")
  #expect(ScreenShareSource.watcherPresent != nil)   // present on macOS 26
  _ = ScreenShareSource.watcherPresent?()            // runs without permission
}

// ---------- Claude session state ----------
@Test func claudeDerive() {
  #expect(ClaudeSource.derive(["lastTurnEdgeAt": 10_000, "lastFocusedAt": 5]) == .unread)
  #expect(ClaudeSource.derive(["lastTurnEdgeAt": 1_796_471_591_960, "lastFocusedAt": 1_796_471_591_783]) == nil)   // ended while watched
  #expect(ClaudeSource.derive(["lastTurnEdgeAt": 10, "lastFocusedAt": 20]) == nil)
  #expect(ClaudeSource.derive(["lastTurnEdgeAt": 10, "lastFocusedAt": 20, "standingAsk": ["at": 9]]) == .needsInput)
  #expect(ClaudeSource.derive(["lastTurnEdgeAt": 10_000, "lastFocusedAt": 5, "standingAsk": NSNull()]) == .unread)
  #expect(ClaudeSource.derive(["lastTurnEdgeAt": 10, "turnOpenAt": 11, "standingAsk": ["at": 9]]) == nil)   // working
  #expect(ClaudeSource.derive(["lastTurnEdgeAt": 10_000, "lastFocusedAt": 5, "isArchived": true]) == nil)
}

@Test func claudeFixtureFiles() throws {
  let dir = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
  let now = Date(timeIntervalSince1970: 1_800_000_000)
  let source = ClaudeSource()
  source.config.sessionsDir = dir.appendingPathComponent("sessions").path
  _ = source.poll(now: now)
  // a: needs input, b: unread, c: open in the app (latest focus), d: stale, e: working
  #expect(source.sessions.map(\.id) == ["a", "b"])
  #expect(source.lane?.colors == [RGB(255, 106, 0), RGB(0, 200, 255)])
  #expect(source.current == "1 needs input, 1 complete")
  // the log gets counts, never session titles
  #expect(source.logLine == "Claude: 1 needs input, 1 complete")
  source.config.showUnread = false
  _ = source.poll(now: now)
  #expect(source.sessions.map(\.id) == ["a"])
  source.config.showUnread = true
  source.config.showNeedsInput = false
  _ = source.poll(now: now)
  #expect(source.sessions.map(\.id) == ["b"])
}

@Test func claudeSwitchesNeverMeanOnButEmpty() {
  var c = Config.Claude()
  c.needsInputOn = false
  #expect(c.enabled)
  c.completeOn = false   // both kinds off: Claude is off
  #expect(!c.enabled)
  c.sessionsOn = true    // back on: both kinds on
  #expect(c.enabled && c.showNeedsInput && c.showUnread)
  c.completeOn = false
  c.sessionsOn = false
  c.sessionsOn = true    // one kind still on: left as it was
  #expect(c.showNeedsInput && !c.showUnread)
}

@Test func badgeCountAndDotSwitches() {
  var badge: String? = "5"
  let mail = BadgeSource(app: Config.App(id: "com.apple.mail", name: "Mail", color: "1e90ff"))
  mail.readBadge = { _ in badge }
  mail.app.mirrorCount = false
  _ = mail.poll(now: Date())
  #expect(mail.lane?.colors == [RGB(30, 144, 255)])   // any number: one LED
  #expect(mail.current == "5 unread")
  badge = "•"
  _ = mail.poll(now: Date())
  mail.app.showDot = false
  #expect(mail.lane == nil)
  // stored settings from before these switches load with both on
  let old = try! JSONDecoder().decode(Config.App.self, from: Data(#"{"id": "a.b", "color": "ffffff"}"#.utf8))
  #expect(old.mirrorCount && old.showDot)
}

@Test func hookMarkersMarkWorkingSessionsAsNeedingInput() {
  func s(_ id: String, open: Double, edge: Double, state: ClaudeSession.State? = nil) -> ClaudeSession {
    var x = ClaudeSession(id: id, title: id, state: state, since: edge, activity: edge, focused: 0)
    x.cliIDs = ["cli-" + id]; x.turnOpen = open; x.edge = edge
    return x
  }
  let sessions = [
    s("waiting", open: 10_000, edge: 9_000),          // marker during the open turn -> needs input
    s("old-marker", open: 50_000, edge: 40_000),      // marker from an earlier turn -> still working
    s("finished", open: 10_000, edge: 20_000),        // turn ended after the marker -> nothing new
    s("plain", open: 10_000, edge: 9_000),            // no marker -> working
  ]
  let marked = ClaudeSource.withMarkers(sessions, markers: ["cli-waiting": 12_000, "cli-old-marker": 30_000, "cli-finished": 12_000])
  #expect(marked.map(\.state) == [.needsInput, nil, nil, nil])
}

@Test func hookMarkersFromDisk() throws {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("woo-markers-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: dir) }
  let now = Date(timeIntervalSince1970: 1_800_000_000)
  try Data(#"{"at":1799999990000,"why":"approval: Bash"}"#.utf8).write(to: dir.appendingPathComponent("abc.json"))
  try Data(#"{"at":1700000000000,"why":"question"}"#.utf8).write(to: dir.appendingPathComponent("ancient.json"))
  let src = ClaudeSource()
  src.markersDir = dir.path
  #expect(src.readMarkers(now: now) == ["abc": 1_799_999_990_000])
  #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("ancient.json").path))   // cleaned up
}

@Test func pollPicksUpHookMarker() throws {
  let fm = FileManager.default
  let root = fm.temporaryDirectory.appendingPathComponent("woo-poll-\(UUID().uuidString)")
  let sessions = root.appendingPathComponent("sessions/org/user"), markers = root.appendingPathComponent("markers")
  try fm.createDirectory(at: sessions, withIntermediateDirectories: true)
  try fm.createDirectory(at: markers, withIntermediateDirectories: true)
  defer { try? fm.removeItem(at: root) }
  let now = Date(timeIntervalSince1970: 1_800_000_000), t = 1_800_000_000_000
  // "busy": mid-turn in the background; "open": the session on screen (latest focus)
  try Data(#"{"sessionId":"busy","cliSessionId":"cli-busy","title":"busy","turnOpenAt":\#(t - 60_000),"lastTurnEdgeAt":\#(t - 70_000),"lastFocusedAt":\#(t - 80_000),"lastActivityAt":\#(t - 60_000)}"#.utf8)
    .write(to: sessions.appendingPathComponent("local_busy.json"))
  try Data(#"{"sessionId":"open","cliSessionId":"cli-open","title":"open","turnOpenAt":\#(t - 5_000),"lastTurnEdgeAt":\#(t - 9_000),"lastFocusedAt":\#(t - 1_000),"lastActivityAt":\#(t - 1_000)}"#.utf8)
    .write(to: sessions.appendingPathComponent("local_open.json"))
  let src = ClaudeSource()
  src.config.sessionsDir = root.appendingPathComponent("sessions").path
  src.markersDir = markers.path
  _ = src.poll(now: now)
  #expect(src.sessions.isEmpty)                                  // both working, no markers
  // what woo-hook writes on PermissionRequest
  try Data(#"{"at":\#(t - 30_000),"why":"approval: Bash"}"#.utf8).write(to: markers.appendingPathComponent("cli-busy.json"))
  try Data(#"{"at":\#(t - 2_000),"why":"question"}"#.utf8).write(to: markers.appendingPathComponent("cli-open.json"))
  #expect(src.poll(now: now))
  #expect(src.sessions.map(\.id) == ["busy"])                    // the open session still gets no LED
  #expect(src.lane?.colors == [RGB(255, 106, 0)])
  // what woo-hook does on PostToolUse
  try fm.removeItem(at: markers.appendingPathComponent("cli-busy.json"))
  #expect(src.poll(now: now))
  #expect(src.sessions.isEmpty)
}

// ---------- microphone ----------
@Test func micIsAStatus() {
  let mic = MicSource()
  mic.watch = false
  var using = ["zoom.us"]
  mic.lookup = { using }
  let now = Date()
  #expect(mic.poll(now: now))
  #expect(mic.summary == "Microphone: in use by zoom.us")
  #expect(mic.status == RGB(255, 200, 0))
  // a change shows up on the next check even without a CoreAudio notice (every 5 s)
  using = []
  #expect(!mic.poll(now: now.addingTimeInterval(1)))
  #expect(mic.poll(now: now.addingTimeInterval(6)))
  #expect(mic.status == nil)
  // turning it off clears it
  using = ["Slack"]
  _ = mic.poll(now: now.addingTimeInterval(12))
  mic.config.enabled = false
  #expect(mic.poll(now: now.addingTimeInterval(13)))
  #expect(!mic.inUse)
}

@Test func micAppNames() {
  #expect(MicSource.appName(path: "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/1/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper", bundleID: "com.google.Chrome.helper", pid: 1) == "Google Chrome")
  #expect(MicSource.appName(path: "/Applications/zoom.us.app/Contents/MacOS/zoom.us", bundleID: "us.zoom.xos", pid: 1) == "zoom.us")
  #expect(MicSource.appName(path: "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.GPU.xpc/Contents/MacOS/com.apple.WebKit.GPU", bundleID: "com.apple.WebKit.GPU", pid: 1) == "a web page")
  #expect(MicSource.appName(path: "/usr/libexec/corespeechd", bundleID: nil, pid: 1) == "corespeechd")
  #expect(MicSource.appName(path: nil, bundleID: nil, pid: 42) == "process 42")
}

@Test func micLookupRunsWithoutPermission() {
  _ = MicSource.appsUsingInput()   // must not crash or prompt; the result depends on the machine
}

@Test func claudeCanBeRemovedAndAddedBack() {
  var c = Config()
  c.removeClaude()
  #expect(c.claude.removed && !c.claude.enabled && !c.quickEntry.enabled && !c.order.contains("claude"))
  #expect(testPatternSteps(c).allSatisfy { $0.name != "Claude" && $0.name != "Claude quick entry" })
  c.addClaude()
  #expect(!c.claude.removed && c.claude.enabled && c.quickEntry.enabled && c.order.last == "claude")
}

@Test func middleLanesGrowFromTheCenter() {
  let a = RGB(1, 0, 0), b = RGB(0, 1, 0), l = RGB(0, 0, 1), r = RGB(9, 9, 9)
  func bar(_ lanes: [Lane]) -> Pixels { layout(lanes).pixels }
  #expect(bar([Lane(id: "a", side: .middle, colors: [a, a])]) == [nil, nil, nil, nil, a, a, nil, nil, nil, nil])
  #expect(bar([Lane(id: "a", side: .middle, colors: [a])]) == [nil, nil, nil, nil, nil, a, nil, nil, nil, nil])
  #expect(bar([Lane(id: "a", side: .middle, colors: [a, a]), Lane(id: "b", side: .middle, colors: [b, b])])
          == [nil, nil, nil, a, a, b, b, nil, nil, nil])
  // the sides push the block over rather than being painted over
  #expect(bar([Lane(id: "l", side: .left, colors: Array(repeating: l, count: 5)), Lane(id: "a", side: .middle, colors: [a, a]),
               Lane(id: "r", side: .right, colors: [r])])
          == [l, l, l, l, l, a, a, nil, nil, r])
  #expect(bar([Lane(id: "a", side: .middle, colors: [a, a]), Lane(id: "r", side: .right, colors: Array(repeating: r, count: 6))])
          == [nil, nil, a, a, r, r, r, r, r, r])
}

@Test func placingAppsInTheLists() {
  var c = Config()
  c.apps = [Catalog.slack, Catalog.app("com.apple.mail")!]
  c.order = ["claude", Catalog.slack.id, "com.apple.mail"]
  #expect(c.column(.left) == ["claude"] && c.column(.right) == [Catalog.slack.id, "com.apple.mail"])
  c.place("com.apple.mail", side: .middle, at: 0)
  #expect(c.column(.middle) == ["com.apple.mail"])
  #expect(c.order == ["claude", "com.apple.mail", Catalog.slack.id])   // lists top to bottom
  c.step("com.apple.mail", by: -1)        // top of Middle: up goes to the bottom of Left
  #expect(c.column(.left) == ["claude", "com.apple.mail"] && c.column(.middle).isEmpty)
  c.step("com.apple.mail", by: 1)         // and back down into the next list
  #expect(c.column(.middle) == ["com.apple.mail"])
  #expect(!c.canStep("claude", by: -1) && c.canStep("claude", by: 1))
  #expect(!c.canStep(Catalog.slack.id, by: 1))
  c.step(Catalog.slack.id, by: 1)          // last in Right: stays
  #expect(c.column(.right) == [Catalog.slack.id])
}

@Test func dimmedKeysReportMapsTheGrid() {
  // keys 6 x 17, then the bar's 10
  var words = [UInt16](repeating: 0, count: 6 * 17 + 10)
  words[17] = 0xffff          // row 1, column 0
  words[6 * 17 - 1] = 0xffff  // row 5, column 16
  words[6 * 17] = 0xffff      // the bar: ignored
  let r = Lightbar.dimmedKeysReport(words, factor: 0.5)!
  #expect(r.count == 2047 && Array(r.prefix(4)) == [5, 0xd1, 0xda, 11])
  func word(_ row: Int, _ col: Int) -> UInt16 { let i = 4 + 2 * (row * 21 + col); return UInt16(r[i]) | UInt16(r[i + 1]) << 8 }
  #expect(RGB(rgb565: word(1, 0)) == RGB(rgb565: 0x7bef))   // white at half
  #expect(word(5, 16) != 0 && word(0, 0) == 0 && word(5, 17) == 0)
  #expect(Lightbar.dimmedKeysReport([0, 0, 0], factor: 0.5) == nil)
}

@Test func dimSettingMovesToSeconds() {
  let c = Config.load(Data(#"{"dimKeys": {"enabled": true, "minutes": 2, "percent": 40}}"#.utf8))
  #expect(c.dimKeys.seconds == 120 && c.dimKeys.percent == 40)
  var off = Config(); off.statusEnabled = false
  #expect(testPatternSteps(off).allSatisfy { !["Microphone", "Camera", "Claude quick entry"].contains($0.name) })
}

@Test func rainbowFlowsFromTheMiddle() {
  #expect(Rainbow.launch(0).pixels.allSatisfy { $0 == nil })               // launch starts dark
  #expect(Rainbow.launch(1).pixels.allSatisfy { $0 != nil })               // and ends with the whole bar
  #expect(Rainbow.quit(0).pixels.allSatisfy { $0 != nil })                 // quit starts with the whole bar
  #expect(Rainbow.quit(1).pixels.allSatisfy { $0 == nil })                 // and ends dark
  for t in stride(from: 0.0, through: 1.0, by: 0.02) {
    for f in [Rainbow.launch(t), Rainbow.quit(t)] {
      #expect(f.pixels == f.pixels.reversed())                             // mirrored around the middle
      #expect(f.layers.count <= maxBarLayers)                              // the keyboard takes four layers
    }
  }
  // the full bar shows four colors, one per ring: middle four LEDs, then one each side
  let full = Rainbow.launch(1).pixels
  #expect(Set(full.compactMap { $0 }).count == 4)
  #expect(full[3] == full[6] && full[4] == full[3] && full[2] != full[3] && full[1] != full[2] && full[0] != full[1])
  // launch: lit LEDs only grow, from the middle two
  let early = Rainbow.launch(0.05).pixels, later = Rainbow.launch(0.4).pixels
  #expect(early.indices.filter { early[$0] != nil } == [4, 5])
  #expect(early.indices.filter { early[$0] != nil }.allSatisfy { later[$0] != nil })
  // launch flows outward: a ring's color shows up one ring farther out a little later
  let a = Rainbow.frame(reach: 5, phase: 100, outward: true).pixels, b = Rainbow.frame(reach: 5, phase: 100 + Rainbow.ringStep, outward: true).pixels
  #expect(b[2] == a[3])
  // quit flows inward: a ring's color shows up one ring closer in a little later
  let c = Rainbow.frame(reach: 5, phase: 100, outward: false).pixels, d = Rainbow.frame(reach: 5, phase: 100 + Rainbow.ringStep, outward: false).pixels
  #expect(d[3] == c[2])
}

@Test func morseSpellsTheMessageInWhite() {
  // "MADE BY KIDHACK"
  let letters: [String: String] = ["--": "M", ".-": "A", "-..": "D", ".": "E", "-...": "B", "-.--": "Y", "-.-": "K", "..": "I", "....": "H", "-.-.": "C"]
  #expect(Morse.tokens.map { $0 == "/" ? " " : letters[$0]! }.joined() == "MADE BY KIDHACK")
  let w = RGB(255, 255, 255)
  // M: two dashes with a dark LED between, from the left end
  #expect(Morse.pixels(for: "--") == [w, w, nil, w, w, nil, nil, nil, nil, nil])
  // Y: dash, dot, dash, dash fills all ten
  #expect(Morse.pixels(for: "-.--") == [w, w, nil, w, nil, w, w, nil, w, w])
  // E: one dot, at the left end
  #expect(Morse.pixels(for: ".") == [w, nil, nil, nil, nil, nil, nil, nil, nil, nil])
  // a word break: the middle four
  #expect(Morse.pixels(for: "/") == [nil, nil, nil, w, w, w, w, nil, nil, nil])
  for t in Morse.tokens {
    let px = Morse.pixels(for: t)
    #expect(px.allSatisfy { $0 == nil || $0 == w })                      // white on black only
    #expect(!runsToLayers(px).truncated)                                  // within the keyboard's four runs
    if t != "/" { #expect(runCount(px) == t.count) }                      // one run per symbol: they never touch
  }
  // timing: dark, then the first letter, and over after `duration`
  #expect(Morse.frame(0)!.allSatisfy { $0 == nil })
  #expect(Morse.frame(Morse.gapSeconds + 0.1) == Morse.pixels(for: "--"))
  #expect(Morse.frame(Morse.duration) == nil)
}

// A keyboard that is listed but can't be opened yet (it is still coming back after a wake) used to crash
// Woo: the failed init freed its report buffer, and then deinit freed it again.
@Test func aKeyboardThatWontOpenThrowsInsteadOfCrashing() {
  let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
  IOHIDManagerSetDeviceMatching(manager, nil)   // any HID device will do: the open itself is replaced
  guard let device = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>)?.first else { return }   // a machine with no HID devices
  #expect(throws: LightbarError.self) { try Lightbar(device: device, openDevice: { _ in kIOReturnNotReady }) }
}
