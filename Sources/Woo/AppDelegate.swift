import AppKit
import ServiceManagement
import SwiftUI
import WooCore

/// Settings the UI edits. Changes save to the app's defaults (the feed URL to the Keychain) and go straight
/// to the engine.
final class Store: ObservableObject {
  static let defaultsKey = "config"
  @Published var config: Config { didSet { if config != oldValue { save() } } }
  @Published var feedURL: String
  let engine: Engine
  /// false for snapshots: they share the app's defaults and must not change them
  private let persist: Bool

  /// `feedURL` is for snapshots and tests; normally it comes from the Keychain.
  init(engine: Engine, feedURL fixed: String? = nil, persist: Bool = true) {
    self.engine = engine
    self.persist = persist
    config = Config.load(UserDefaults.standard.data(forKey: Self.defaultsKey))
    // WOO_FEED (a URL or a local .ics path) overrides the Keychain for testing, without touching it
    let override = fixed ?? ProcessInfo.processInfo.environment["WOO_FEED"]
    feedURL = override ?? ""
    engine.apply(config, feedURL: feedURL)
    guard override == nil else { return }
    // After a rebuild macOS asks whether Woo may read its Keychain item, and the read waits for the answer:
    // read it off the main thread so the bar keeps working meanwhile.
    DispatchQueue.global(qos: .userInitiated).async {
      let url = Keychain.feedURL()
      DispatchQueue.main.async {
        guard self.feedURL.isEmpty, !url.isEmpty else { return }
        self.feedURL = url
        self.engine.apply(self.config, feedURL: url)
      }
    }
  }
  private func save() {
    if persist { UserDefaults.standard.set(config.data(), forKey: Self.defaultsKey) }
    engine.apply(config, feedURL: feedURL)
  }
  func saveFeedURL(_ url: String) {
    let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
    Keychain.setFeedURL(trimmed)
    feedURL = trimmed
    engine.apply(config, feedURL: trimmed)
  }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
  let engine = Engine()
  lazy var store = Store(engine: engine)
  private var statusItem: NSStatusItem!
  private var settingsWindow: NSWindow?
  private var lastIcon: String?

  func applicationDidFinishLaunching(_ note: Notification) {
    if let id = Bundle.main.bundleIdentifier,
       NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0 != .current }) {
      Log.write("another Woo is already running; quitting")
      NSApp.terminate(nil); return
    }
    let info = Bundle.main.infoDictionary
    Log.write("Woo \(info?["CFBundleShortVersionString"] as? String ?? "dev") (build \(info?["CFBundleVersion"] as? String ?? "?")) starting")
    statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    statusItem.button?.toolTip = "Woo"
    let menu = NSMenu()
    menu.delegate = self
    statusItem.menu = menu
    _ = store
    ClaudeHooks.repairIfMoved()
    engine.onChange = { [weak self] in self?.updateIcon() }
    engine.start()
    updateIcon()
    if store.feedURL.isEmpty && UserDefaults.standard.data(forKey: Store.defaultsKey) == nil { showSettings() }   // first run
  }

  func applicationWillTerminate(_ note: Notification) {
    Log.write("quitting; giving the bar back to the keyboard")
    engine.stop()
  }

  // ---------- status icon: the notifications in miniature (no status), LED 0 on the left ----------
  private func updateIcon() {
    let px = engine.notificationPixels(), connected = engine.keyboard != nil, paused = engine.paused
    let key = "\(StatusIcon.litSegments(px))|\(connected)|\(paused)"
    guard key != lastIcon || statusItem.button?.image == nil else { return }
    lastIcon = key
    statusItem.button?.image = StatusIcon.image(px, connected: connected, paused: paused)
  }

  // ---------- menu ----------
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    let now = Date()
    func info(_ s: String) { let i = NSMenuItem(title: s, action: nil, keyEquivalent: ""); i.isEnabled = false; menu.addItem(i) }
    func action(_ title: String, _ sel: Selector, key: String = "", enabled: Bool = true) {
      let i = NSMenuItem(title: title, action: enabled ? sel : nil, keyEquivalent: key); i.target = self; i.isEnabled = enabled; menu.addItem(i)
    }
    if engine.paused, let until = engine.pausedUntil {
      info(until == .distantFuture ? "Paused" : "Paused until \(until.formatted(date: .omitted, time: .shortened))")
    }
    if let step = engine.testStep(now) { info("Test pattern \(step.index + 1) of \(step.count): \(step.name)") }
    addNotificationRows(to: menu, now: now)
    if engine.keyboard == nil { info("Keyboard not connected") }
    if let e = engine.claude.error, !store.config.claude.removed { info("Claude: \(e)") }
    if let e = engine.meeting.error { info("Calendar: \(e.prefix(60))") }
    menu.addItem(.separator())
    if engine.meeting.due(now: now) != nil { action("Snooze This Meeting", #selector(snoozeMeeting)) }
    else if engine.meeting.snoozedUntil.map({ now < $0 }) ?? false { action("Unsnooze Meetings", #selector(unsnoozeMeeting)) }
    action("Refresh Calendar", #selector(refreshCalendar), enabled: engine.meeting.configured)
    if engine.paused { action("Resume", #selector(resume)) }
    else {
      let pause = NSMenuItem(title: "Pause", action: nil, keyEquivalent: "")
      let sub = NSMenu()
      for (title, minutes) in [("For 15 Minutes", 15), ("For 1 Hour", 60), ("Until I Resume", 0)] {
        let i = NSMenuItem(title: title, action: #selector(pauseFor(_:)), keyEquivalent: ""); i.target = self; i.tag = minutes; sub.addItem(i)
      }
      pause.submenu = sub
      menu.addItem(pause)
    }
    action("Show Test Pattern", #selector(testPattern))
    menu.addItem(.separator())
    action("Settings…", #selector(openSettings), key: ",")
    action("Quit Woo", #selector(quit), key: "q")
  }

  /// What's on the bar right now, as colored count dots: statuses, then notifications left to right,
  /// then the ones waiting for room.
  private func addNotificationRows(to menu: NSMenu, now: Date) {
    let rows = engine.menuRows(now: now)
    if rows.isEmpty { let i = NSMenuItem(title: "Nothing waiting", action: nil, keyEquivalent: ""); i.isEnabled = false; menu.addItem(i); return }
    let all = rows.statuses + rows.onBar + rows.waiting
    let w = all.map { MenuBadgeImage.width($0.badges) }.max() ?? 0
    func add(_ r: MenuRow, dim: Bool = false) {
      let i = NSMenuItem(title: r.name, action: #selector(openRow(_:)), keyEquivalent: "")
      i.target = self
      i.representedObject = r.id
      i.image = MenuBadgeImage.image(r.badges, minWidth: w, dim: dim)
      i.toolTip = r.id == nil ? nil : "Open \(r.name)"
      menu.addItem(i)
    }
    rows.statuses.forEach { add($0) }
    rows.onBar.forEach { add($0) }
    if !rows.waiting.isEmpty {
      menu.addItem(.sectionHeader(title: "Not on the bar right now"))
      rows.waiting.forEach { add($0, dim: true) }
    }
  }

  /// An app row opens the app; a status row opens Settings.
  @objc func openRow(_ sender: NSMenuItem) {
    guard let id = sender.representedObject as? String else { showSettings(); return }
    let bundleID = id == engine.claude.id ? ClaudePane.bundleID : id
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
  }

  @objc func snoozeMeeting() { engine.meeting.snooze(); Log.write("meeting snoozed until \(engine.meeting.snoozedUntil!)"); engine.repaint() }
  @objc func unsnoozeMeeting() { engine.meeting.unsnooze(); engine.repaint() }
  @objc func refreshCalendar() {
    engine.meeting.refresh { [weak self] msg in
      self?.engine.repaint()
      self?.notify(msg)
    }
  }
  @objc func pauseFor(_ sender: NSMenuItem) {
    engine.pause(until: sender.tag == 0 ? .distantFuture : Date().addingTimeInterval(Double(sender.tag) * 60))
    updateIcon()
  }
  @objc func resume() { engine.resume(); updateIcon() }
  @objc func testPattern() { engine.showTestPattern() }
  @objc func openSettings() { showSettings() }
  @objc func quit() { NSApp.terminate(nil) }

  private func notify(_ message: String) {
    let a = NSAlert()
    a.messageText = "Woo"
    a.informativeText = message
    NSApp.activate(ignoringOtherApps: true)
    a.runModal()
  }

  func showSettings() {
    if settingsWindow == nil {
      let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 600), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
      w.title = "Woo Settings"
      w.titleVisibility = .hidden   // the sidebar already says which page is open
      w.toolbarStyle = .unified
      w.isReleasedWhenClosed = false
      w.contentViewController = NSHostingController(rootView: SettingsView(store: store, engine: engine))
      w.center()
      settingsWindow = w
    }
    NSApp.activate(ignoringOtherApps: true)
    settingsWindow?.makeKeyAndOrderFront(nil)
  }
}

enum StatusIcon {
  static let segments = 5

  /// Which of the five segments have something lit; each segment stands for two LEDs, top LED on the left.
  static func litSegments(_ px: Pixels) -> [Bool] {
    let per = max(1, px.count / segments)
    return (0..<segments).map { i in px[(i * per)..<min(px.count, (i + 1) * per)].contains { $0 != nil && $0 != .black } }
  }

  /// A white (template) pill of five segments, no wider than the menu bar is tall. Segments with something
  /// lit are solid, the rest faint; the whole pill is faint while paused or with no keyboard.
  static func image(_ px: Pixels, connected: Bool, paused: Bool) -> NSImage {
    let size = 18.0, h = 8.0, gap = 1.2
    let lit = litSegments(px)
    let active = connected && !paused
    let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
      let pill = NSRect(x: 0.5, y: (size - h) / 2, width: size - 1, height: h)
      let segW = (pill.width - gap * Double(segments - 1)) / Double(segments)
      NSBezierPath(roundedRect: pill, xRadius: h / 2, yRadius: h / 2).addClip()
      for i in 0..<segments {
        let r = NSRect(x: pill.minX + Double(i) * (segW + gap), y: pill.minY, width: segW, height: h)
        NSColor.black.withAlphaComponent(!active ? 0.3 : (lit[i] ? 1 : 0.35)).setFill()
        r.fill()
      }
      return true
    }
    img.isTemplate = true
    img.accessibilityDescription = "Woo"
    return img
  }
}

enum LoginItem {
  static var enabled: Bool { SMAppService.mainApp.status == .enabled }
  static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }
  static func set(_ on: Bool) throws { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
}
