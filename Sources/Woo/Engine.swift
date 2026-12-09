// Polls the sources, composes the bar and uploads it when it changes. Everything runs on the main thread;
// keyboard round trips take a few milliseconds.
import AppKit
import WooCore

final class Engine {
  let claude = ClaudeSource(), quickEntry = QuickEntrySource(), mic = MicSource(), camera = CameraSource(), screen = ScreenShareSource(), meeting = MeetingSource()
  /// One per app in the settings (turned off ones too, so their state survives a toggle).
  private(set) var apps: [BadgeSource] = []
  /// Lanes are ordered by `config.order`, not by this list. Status splits the bar in this order (left first);
  /// overlays paint in this order, so the meeting pulse covers everything.
  var sources: [AttentionSource] { [claude] + apps + [quickEntry, mic, camera, screen, meeting] }

  private(set) var config = Config()
  private(set) var pixels = Pixels(repeating: nil, count: Lightbar.ledCount)   // what the bar shows now
  private(set) var keyboard: String?          // product name while connected
  private(set) var slot: Int?
  private(set) var keyboardError: String?
  private(set) var pausedUntil: Date?
  var onChange: (() -> Void)?

  private var bar: Lightbar?
  private var lastSignature: [UInt8]?
  private var lastPoll: [String: Date] = [:]
  private var lastKeyboardCheck = Date.distantPast
  private var timer: Timer?, animation: Timer?
  private var testSteps: [(name: String, bar: Composition)] = []
  private var testStart: Date?
  /// When the logo was clicked: the bar spells `Morse.message` until it's over.
  private var morseStart: Date?
  static let testStepSeconds = 1.5
  private var warnedLayers = false
  private var showingReset = false
  private var lastConnectAttempt = Date.distantPast
  private var running = false
  private var peek = NotificationPeek()
  /// The keys are held dimmed (at this factor) while you're away from the keyboard.
  private(set) var keysDimmed: Double?
  private var keysUnsupported = false

  init() {
    meeting.log = { Log.write($0) }
    screen.log = { Log.write($0) }
    meeting.onUpdate = { [weak self] in self?.render() }
  }

  func apply(_ c: Config, feedURL: String) {
    let changed = c != config || feedURL != meeting.feedURL
    config = c
    claude.config = c.claude; quickEntry.config = c.quickEntry; mic.config = c.mic; camera.config = c.camera; screen.config = c.screen; meeting.config = c.meeting
    apps = c.apps.map { a in
      if let s = apps.first(where: { $0.id == a.id }) { s.app = a; return s }
      return BadgeSource(app: a)
    }
    meeting.feedURL = feedURL
    if changed && running { lastPoll = [:]; tick() }
  }

  func start() {
    running = true
    let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
    RunLoop.main.add(t, forMode: .common)
    timer = t
    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
      Log.write("woke from sleep; repainting")
      self?.dropKeyboard(); self?.tick()
    }
    playRainbow(Rainbow.launch)
    tick()
  }

  /// Give the bar back to the keyboard's own effect (on quit).
  func stop() {
    timer?.invalidate(); animation?.invalidate()
    if running && !paused { playRainbow(Rainbow.quit) }
    if let bar, keysDimmed != nil { try? bar.restoreKeys(); keysDimmed = nil }
    if let bar, let slot { handBack(bar, slot) }
    bar?.close(); bar = nil
  }

  // ---------- control ----------
  func pause(until: Date) { pausedUntil = until; Log.write("paused until \(until)"); render() }
  func resume() { pausedUntil = nil; Log.write("resumed"); render(force: true) }
  var paused: Bool { pausedUntil.map { Date() < $0 } ?? false }
  /// Preview every app and status in turn, `testStepSeconds` each.
  func showTestPattern() {
    testSteps = testPatternSteps(config); testStart = Date()
    Log.write("test pattern: " + testSteps.map(\.name).joined(separator: ", "))
    render()
  }
  /// The test pattern step showing at `now`, if one is.
  func testStep(_ now: Date = Date()) -> (index: Int, count: Int, name: String)? {
    guard let s = testStart else { return nil }
    let i = Int(now.timeIntervalSince(s) / Self.testStepSeconds)
    return i < testSteps.count ? (i, testSteps.count, testSteps[i].name) : nil
  }
  func repaint() { render(force: true) }
  /// The easter egg: spell `Morse.message` on the bar (even while paused), then go back to normal.
  func playMorse() {
    morseStart = Date(); Log.write("easter egg: Morse code on the bar")
    render(force: true)
  }

  // ---------- loop ----------
  private func tick() {
    let now = Date()
    var changed = false
    for s in sources where now.timeIntervalSince(lastPoll[s.id] ?? .distantPast) >= s.pollInterval - 0.05 {
      lastPoll[s.id] = now
      if s.poll(now: now) {
        changed = true
        Log.write(s.logLine)
      }
    }
    if now.timeIntervalSince(lastKeyboardCheck) >= 2 { lastKeyboardCheck = now; checkKeyboard() }
    if testStart != nil && testStep(now) == nil { testStart = nil; testSteps = []; changed = true }
    if let p = pausedUntil, now >= p { pausedUntil = nil; Log.write("pause over"); changed = true }
    let wasPeeking = peek.showing(now)
    peek.seconds = TimeInterval(config.peekSeconds)
    if peek.update(lanes: lanes(), statusOn: !statuses().isEmpty, now: now) {
      Log.write("new notification during a status: showing notifications for \(config.peekSeconds) s")
    }
    if wasPeeking != peek.showing(now) { changed = true }
    updateKeyDimming()
    render()
    if changed { onChange?() }
  }

  /// Compose the bar from every source: status takes the whole bar, otherwise notifications by priority.
  func compose(now: Date = Date()) -> Composition {
    if let s = morseStart, let px = Morse.frame(now.timeIntervalSince(s)) { return Composition(pixels: px) }
    if let step = testStep(now) { return testSteps[step.index].bar }
    // a new notification during a status pushes the status out for a moment, then it pushes back in
    let ls = lanes(), statuses = statuses(), shown = statuses.isEmpty ? 0 : peek.amount(now)
    var c = composeBar(lanes: ls, statuses: shown >= 1 ? [] : statuses)
    if shown > 0 && shown < 1 {
      let notifications = composeBar(lanes: ls, statuses: [])
      let px = fitRuns(pushFrame(from: c.pixels, to: notifications.pixels, amount: shown))
      c = notifications; c.pixels = px
    }
    for s in sources { s.overlay(&c.pixels, allocation: c.allocation, now: now) }
    return c
  }

  /// The bar without status: just the notifications (and the meeting pulse), for the menu bar icon.
  /// The test pattern and a pause show as they are on the keyboard.
  func notificationPixels(now: Date = Date()) -> Pixels {
    if paused || testStep(now) != nil { return pixels }
    var c = composeBar(lanes: lanes(), statuses: [])
    for s in sources { s.overlay(&c.pixels, allocation: c.allocation, now: now) }
    return c.pixels
  }

  /// Status colors, left to right (none while statuses are turned off).
  private func statuses() -> [RGB] { config.statusEnabled ? sources.compactMap(\.status) : [] }

  /// Notification lanes in priority order.
  func lanes() -> [Lane] {
    sources.compactMap(\.lane).enumerated()
      .sorted { (config.rank($0.element.id), $0.offset) < (config.rank($1.element.id), $1.offset) }.map(\.element)
  }

  /// "Claude" or the app's name, for an id in `Composition.hidden`.
  func displayName(_ id: String) -> String { id == claude.id ? "Claude" : apps.first { $0.id == id }?.name ?? id }

  private func render(force: Bool = false) {
    let now = Date()
    if let s = morseStart, Morse.frame(now.timeIntervalSince(s)) == nil { morseStart = nil; Log.write("easter egg over") }
    if paused && morseStart == nil {
      if !showingReset || force { resetBar(); showingReset = true; pixels = Pixels(repeating: nil, count: Lightbar.ledCount); onChange?() }
      setAnimating(false)
      return
    }
    showingReset = false
    let px = compose(now: now).pixels
    let (layers, _, truncated) = runsToLayers(px)
    if truncated && !warnedLayers { warnedLayers = true; Log.write("more than \(maxBarLayers) color runs; the lowest ones are dropped") }
    let brightness = max(0, min(255, config.brightness))
    // the keyboard's own effect shows through unlit LEDs, if turned on; the easter egg is on black
    let inherit = config.globalEffect && morseStart == nil
    let body = ledBarProfile(layers: layers, inheritGlobal: inherit, brightness: brightness)
    let sig = [UInt8(truncatingIfNeeded: slot ?? 255)] + body
    if !force && sig == lastSignature && px == pixels { setAnimating(animating(now)); return }
    let pixelsChanged = px != pixels
    pixels = px
    if let bar = connect() {
      do {
        if slot == nil { slot = try bar.activeSlot() }
        try bar.upload(slot: slot!, layers: layers, inheritGlobal: inherit, brightness: brightness)
        lastSignature = [UInt8(truncatingIfNeeded: slot!)] + body
      } catch {
        Log.write("keyboard: \(error)")
        keyboardError = "\(error)"; dropKeyboard()
      }
    }
    setAnimating(animating(now))
    if pixelsChanged { onChange?() }
  }

  private func animating(_ now: Date) -> Bool { morseStart != nil || peek.sliding(now) || sources.contains { $0.animating(now: now) } }

  private func setAnimating(_ on: Bool) {
    if on && animation == nil {
      let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.render() }
      RunLoop.main.add(t, forMode: .common)
      animation = t
    } else if !on, let a = animation { a.invalidate(); animation = nil }
  }

  // ---------- the rainbow on launch and quit ----------
  /// Play a rainbow animation (`Rainbow.launch` or `.quit`, given 0 → 1) over `Rainbow.duration` on a
  /// black background, one upload per keyboard frame. Blocks the main thread for that long, which on
  /// quit keeps the app alive until it's done.
  private func playRainbow(_ frame: (Double) -> Rainbow.Frame) {
    guard let bar = connect() else { return }
    let brightness = max(0, min(255, config.brightness))
    do {
      if slot == nil { slot = try bar.activeSlot() }
      let start = Date()
      var frames = 0, t = 0.0
      while t < 1 {
        t = min(1, Date().timeIntervalSince(start) / Rainbow.duration)
        try bar.upload(slot: slot!, layers: frame(t).layers, inheritGlobal: false, brightness: brightness)
        frames += 1
        // wait for the next keyboard frame (or the end)
        let next = start.addingTimeInterval(Double(frames) * Rainbow.frameInterval)
        if t < 1 { Thread.sleep(until: min(next, start.addingTimeInterval(Rainbow.duration))) }
      }
      Log.write("rainbow: \(frames) frames in \(Int(Date().timeIntervalSince(start) * 1000)) ms")
      lastSignature = nil   // the next render uploads the bar as it should be
    } catch {
      Log.write("keyboard: \(error)"); dropKeyboard()
    }
  }

  // ---------- dimming the keys while you're away ----------
  /// Dim the keys after `config.dimKeys.seconds` without a key press (on any keyboard), and give them back
  /// on the next one. Runs every tick (0.5 s), so a key press brings them back within half a second.
  private func updateKeyDimming() {
    let d = config.dimKeys
    let idle = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown)
    let want: Double? = d.enabled && !paused && testStart == nil && !keysUnsupported && idle >= Double(d.seconds)
      ? Double(d.percent) / 100 : nil
    guard want != keysDimmed else { return }
    guard let bar = connect() else { keysDimmed = nil; return }
    do {
      // a new level while dimmed: give the keys back first; the next tick reads them undimmed and dims again
      if keysDimmed != nil {
        try bar.restoreKeys(); keysDimmed = nil
        Log.write(want == nil ? "keys back to normal" : "keys: new dim level")
      } else if let f = want {
        try bar.dimKeys(f); keysDimmed = f
        Log.write("no typing for \(d.seconds) s: keys dimmed to \(d.percent)%")
      }
      onChange?()
    } catch let e as Lightbar.KeysUnsupported {
      keysUnsupported = true; Log.write("\(e)")
    } catch {
      Log.write("keyboard: \(error)"); dropKeyboard()
    }
  }

  // ---------- keyboard ----------
  private func connect() -> Lightbar? {
    if let bar { return bar }
    // while the keyboard is away, look for it at most every two seconds
    guard Date().timeIntervalSince(lastConnectAttempt) >= 2 else { return nil }
    lastConnectAttempt = Date()
    do {
      let b = try Lightbar.open()
      b.log = { Log.write("hid: \($0)") }
      bar = b; keyboard = b.product; keyboardError = nil; slot = nil; lastSignature = nil
      Log.write("keyboard: \(b.product)")
      onChange?()
      return b
    } catch {
      let msg = "\(error)"
      if keyboardError != msg { Log.write("keyboard not available: \(msg)"); keyboardError = msg; onChange?() }
      return nil
    }
  }

  private func dropKeyboard() {
    bar?.close(); bar = nil; slot = nil; lastSignature = nil; lastConnectAttempt = .distantPast; keysDimmed = nil
    if keyboard != nil { keyboard = nil; onChange?() }
  }

  /// Notice profile switches (the upload targets the active slot) and a keyboard that went away.
  private func checkKeyboard() {
    guard let bar = connect() else { return }
    do {
      let s = try bar.activeSlot()
      if s != slot { if slot != nil { Log.write("profile slot \(slot!) -> \(s)") }; slot = s; lastSignature = nil; onChange?() }
    } catch {
      Log.write("keyboard: \(error); reconnecting")
      dropKeyboard()
    }
  }

  /// Give the bar back: re-activate the saved profile so the keyboard reloads its own bar layers and brightness.
  /// (An empty upload would drop the saved indicator layers and leave Woo's brightness in place.)
  private func handBack(_ bar: Lightbar, _ slot: Int) {
    do { try bar.activate(slot: slot) } catch {
      Log.write("re-activating profile failed (\(error)); resetting the bar instead")
      try? bar.reset(slot: slot)
    }
  }

  private func resetBar() {
    guard let bar = connect() else { return }
    do {
      if slot == nil { slot = try bar.activeSlot() }
      handBack(bar, slot!)
      lastSignature = nil
    } catch { Log.write("keyboard: \(error)"); dropKeyboard() }
  }
}
