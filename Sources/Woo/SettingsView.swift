import AppKit
import SwiftUI
import WooCore

/// A page of the settings window.
enum SettingsPane: Hashable {
  case general, apps, claude, app(String), calendar
}

struct SettingsView: View {
  @ObservedObject var store: Store
  let engine: Engine
  @State var pane: SettingsPane? = .general

  /// Claude and every app, in priority order. Ones turned off stay listed, grayed, so they're easy to find again.
  private var shownApps: [String] {
    let ids = (store.config.claude.removed ? [] : [engine.claude.id]) + store.config.apps.map(\.id)
    return ids.enumerated().sorted { (store.config.rank($0.element), $0.offset) < (store.config.rank($1.element), $1.offset) }.map(\.element)
  }

  /// The sidebar column's width: the logo and the panel below it.
  static let sidebarWidth: CGFloat = 200

  // A column of its own rather than NavigationSplitView, whose sidebar panel starts right under the window
  // controls and leaves no room above it for the logo.
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 14) {   // the logo lines up with the panel's left edge
        WooLogo().frame(width: Self.sidebarWidth * 0.64)   // 80% of 80%
          .padding(.vertical, -8)   // trims the SVG's own top and bottom margins a little
          .contentShape(Rectangle())
          .onTapGesture { engine.playMorse() }   // shh
        sidebar
          .listStyle(.sidebar)
          .scrollContentBackground(.hidden)
          .background(SidebarMaterial())
          .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
          .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator))
      }
      .frame(width: Self.sidebarWidth)
      .padding(.leading, 10).padding(.top, 6).padding(.bottom, 10)
      detail(pane ?? .general)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .frame(minWidth: 740, minHeight: 560)
  }

  var sidebar: some View {
    List(selection: $pane) {
      Label("General", systemImage: "gearshape").tag(SettingsPane.general)
      Label("Apps", systemImage: "square.grid.2x2").tag(SettingsPane.apps)
      Section("App settings") {
        ForEach(shownApps, id: \.self) { id in
          if id == engine.claude.id {
            SidebarItem(name: "Claude", on: store.config.claude.enabled) { AppIcon(bundleID: ClaudePane.bundleID, fallback: "sparkle") }
              .tag(SettingsPane.claude)
          } else if let a = store.config.apps.first(where: { $0.id == id }) {
            SidebarItem(name: a.name, on: a.enabled) { AppIcon(bundleID: a.id) }.tag(SettingsPane.app(a.id))
          }
        }
        SidebarItem(name: "Calendar", on: store.config.meeting.enabled) { Image(systemName: "calendar") }.tag(SettingsPane.calendar)
      }
    }
  }

  @ViewBuilder func detail(_ p: SettingsPane) -> some View {
    switch p {
    case .general: GeneralPane(store: store, engine: engine)
    case .apps: AppsPane(store: store, engine: engine, pane: $pane)
    case .claude:
      if store.config.claude.removed { AppsPane(store: store, engine: engine, pane: $pane) }
      else { ClaudePane(store: store, engine: engine, pane: $pane) }
    case .app(let id):
      if let i = store.config.apps.firstIndex(where: { $0.id == id }) {
        BadgeAppPane(store: store, engine: engine, index: i, pane: $pane)
      } else {
        AppsPane(store: store, engine: engine, pane: $pane)
      }
    case .calendar: MeetingsTab(store: store, engine: engine)
    }
  }
}

// ---------- pieces ----------

/// The translucent sidebar background macOS uses.
struct SidebarMaterial: NSViewRepresentable {
  func makeNSView(context: Context) -> NSVisualEffectView {
    let v = NSVisualEffectView()
    v.material = .sidebar; v.blendingMode = .behindWindow; v.state = .followsWindowActiveState
    return v
  }
  func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// A color well bound to a hex string like "ff6a00".
// Rows are plain HStacks (label, Spacer, control) so their contents center vertically: Form's own label
// layout lines a label up with the control's text baseline, and a color well or stepper has none, which
// left labels sitting high.
struct HexColor: View {
  let title: String
  @Binding var hex: String
  var body: some View {
    HStack {
      Text(title)
      Spacer()
      ColorWell(hex: $hex)
    }
    .row()
  }
}

/// Just the color well, bound to a hex string.
struct ColorWell: View {
  @Binding var hex: String
  var body: some View {
    ColorPicker("Color", selection: Binding(
      get: { let c = hex.rgb(); return Color(.sRGB, red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255) },
      set: { color in
        guard let ns = NSColor(color).usingColorSpace(.sRGB) else { return }
        func b(_ v: CGFloat) -> UInt8 { UInt8(max(0, min(255, (v * 255).rounded()))) }
        hex = RGB(b(ns.redComponent), b(ns.greenComponent), b(ns.blueComponent)).hex
      }), supportsOpacity: false)
      .labelsHidden()
  }
}

struct NumberField: View {
  let title: String
  @Binding var value: Int
  let range: ClosedRange<Int>
  var unit = ""
  var help: String? = nil
  var body: some View {
    HStack {
      Tipped(title, help)
      Spacer()
      TextField(title, value: $value, format: .number).labelsHidden().frame(width: 56).multilineTextAlignment(.trailing)
      if !unit.isEmpty { Text(unit).foregroundStyle(.secondary) }
      Stepper(title, value: $value, in: range).labelsHidden()
    }
    .row()
  }
}

/// A (?) that explains the setting next to it, in a popover on hover or click.
struct HelpTip: View {
  let text: String
  @State private var shown = false
  @State private var hovering = false
  init(_ text: String) { self.text = text }
  var body: some View {
    Button { shown.toggle() } label: { Image(systemName: "questionmark.circle") }
      .buttonStyle(.borderless).foregroundStyle(.secondary)
      .onHover { inside in
        hovering = inside
        if inside { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { if hovering { shown = true } } } else { shown = false }
      }
      .popover(isPresented: $shown, arrowEdge: .bottom) {
        Text(text).padding(12).frame(maxWidth: 260, alignment: .leading).fixedSize(horizontal: false, vertical: true)
      }
  }
}

/// A switch with its color beside it, on one line; the color shows only while the switch is on. Hidden, it
/// still takes its space, so the row keeps its height.
struct ColorToggle: View {
  let title: String
  var tip: String? = nil
  @Binding var isOn: Bool
  @Binding var hex: String
  var body: some View {
    HStack {
      Tipped(title, tip)
      Spacer()
      ColorWell(hex: $hex)
        .opacity(isOn ? 1 : 0).allowsHitTesting(isOn).accessibilityHidden(!isOn)
      Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch)
    }
    .row()
  }
}

/// A switch on one line, laid out like `ColorToggle` so the rows line up.
struct SwitchRow: View {
  let title: String
  var tip: String? = nil
  @Binding var isOn: Bool
  var body: some View {
    HStack {
      Tipped(title, tip)
      Spacer()
      Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch)
    }
    .row()
  }
}

/// A label with a (?) after it when there's something to explain.
struct Tipped: View {
  let title: String, tip: String?
  init(_ title: String, _ tip: String?) { self.title = title; self.tip = tip }
  var body: some View {
    HStack(spacing: 4) {
      Text(title)
      if let tip { HelpTip(tip) }
    }
  }
}

/// A sidebar row for something that can be turned off: grayed while it is.
struct SidebarItem<Icon: View>: View {
  let name: String, on: Bool
  @ViewBuilder let icon: () -> Icon
  var body: some View {
    Label {
      if on { Text(name) } else { Text(name).foregroundStyle(.tertiary) }
    } icon: { icon().opacity(on ? 1 : 0.4) }
      .help(on ? "" : "\(name) is off")
  }
}

/// An app's icon at sidebar size, or an SF Symbol when the app isn't installed.
struct AppIcon: View {
  let bundleID: String
  var fallback = "app.dashed"
  var body: some View {
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
      Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 18, height: 18)
    } else {
      Image(systemName: fallback)
    }
  }
}

extension View {
  /// A row that belongs to the switch above it: indented one step per `level`. (Kept in the normal text
  /// color: gray read as disabled.)
  func nested(_ level: Int = 1) -> some View { padding(.leading, CGFloat(20 * level)) }
  /// The minimum row height in Settings: as tall as a row with a color well (taller than a switch), so
  /// every row on every pane lines up. Give it to each control row; captions and list labels keep their size.
  func row() -> some View { frame(minHeight: 23) }
}

// ---------- panes ----------

struct GeneralPane: View {
  @ObservedObject var store: Store
  let engine: Engine
  @ObservedObject var updates = Updates.shared
  @State private var launchAtLogin = LoginItem.enabled
  @State private var loginError: String?
  @State private var keyboard = ""

  var body: some View {
    Form {
      Section {
        LabeledContent("Keyboard", value: keyboard).row()
        HStack {
          Text("Brightness")
          Slider(value: Binding(get: { Double(store.config.brightness) }, set: { store.config.brightness = Int($0) }), in: 16...255)
          Text("\(Int(Double(store.config.brightness) / 2.55))%").monospacedDigit().frame(width: 44, alignment: .trailing)
        }.row()
        Toggle(isOn: $store.config.globalEffect) {
          Tipped("Show background effect", "Fills empty space with keyboard's current effect.")
        }.row()
        SwitchRow(title: "Dim keys when idle",
                  tip: "Dims the keys when you stop typing. The light bar stays bright. Wootility's dim and sleep times must be longer than this, or the keyboard's own sleep takes over first.",
                  isOn: $store.config.dimKeys.enabled)
        if store.config.dimKeys.enabled {
          StepSlider(title: "Dim after", value: $store.config.dimKeys.seconds, stops: StepSlider.dimAfter).nested()
          NumberField(title: "Dimmed brightness", value: $store.config.dimKeys.percent, range: 0...90, unit: "%").nested()
        }
      } header: {
        Text("Global")
      }
      Section {
        SwitchRow(title: "Device status", isOn: $store.config.statusEnabled)
        if store.config.statusEnabled {
          ColorToggle(title: "Microphone", isOn: $store.config.mic.enabled, hex: $store.config.mic.color).nested()
          ColorToggle(title: "Camera", isOn: $store.config.camera.enabled, hex: $store.config.camera.color).nested()
          ColorToggle(title: "Screen sharing", isOn: $store.config.screen.enabled, hex: $store.config.screen.color).nested()
          NumberField(title: "Notification duration during status", value: $store.config.peekSeconds, range: 0...60, unit: "s",
                      help: "Notifications will display for a set duration during an active status. Zero will hide notifications till the status is over.").nested()
        }
      } header: {
        Tipped("Status", "Fills the whole bar while in use. Woo never sees or hears anything.")
      }
      Section {
        Toggle("Open Woo at login", isOn: Binding(get: { launchAtLogin }, set: { on in
          do { try LoginItem.set(on); loginError = nil } catch { loginError = error.localizedDescription }
          launchAtLogin = LoginItem.enabled
          if LoginItem.needsApproval { loginError = "Approve Woo in System Settings → General → Login Items." }
        })).row()
        if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
      }
      Section {
        if updates.enabled {
          Toggle("Check for updates automatically", isOn: Binding(get: { updates.automaticallyChecks }, set: { updates.setAutomaticallyChecks($0) })).row()
        }
        HStack {
          Text(Self.version).foregroundStyle(.secondary)
          Spacer()
          Link("woo.kidhack.com", destination: URL(string: "https://woo.kidhack.com")!)
          if updates.enabled {
            Button("Check for Updates…") { updates.check() }.disabled(!updates.canCheck)
          }
        }.row()
      }
      Section {
        HStack {
          Button("Show Test Pattern") { engine.showTestPattern() }
          HelpTip("Previews every app and status in your colors.")
          Spacer()
          Button("Open Log") { NSWorkspace.shared.open(Log.url) }
        }.row()
      }
    }
    .formStyle(.grouped)
    .onAppear(perform: refresh)
    .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in refresh() }
  }

  static var version: String {
    let info = Bundle.main.infoDictionary
    guard let v = info?["CFBundleShortVersionString"] as? String else { return "Woo (development build)" }
    return "Woo \(v) (\(info?["CFBundleVersion"] as? String ?? "?"))"
  }

  private func refresh() {
    keyboard = engine.keyboard.map { k in k + (engine.slot.map { ", profile \($0 + 1)" } ?? "") } ?? "Not connected" + (engine.keyboardError.map { " (\($0))" } ?? "")
    launchAtLogin = LoginItem.enabled
  }
}

struct AppsPane: View {
  @ObservedObject var store: Store
  let engine: Engine
  @Binding var pane: SettingsPane?

  var body: some View {
    Form {
      Section {
        ForEach(Side.allCases, id: \.self) { side in
          let ids = store.config.column(side)
          // the list's label, which also takes a drop (to the top of the list)
          Text(title(side)).font(.subheadline).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .dropDestination(for: String.self) { items, _ in
              guard let id = items.first else { return false }
              store.config.place(id, side: side, at: 0); return true
            }
          ForEach(ids, id: \.self) { id in
            AppRow(name: name(id), on: enabled(id),
                   canUp: store.config.canStep(id, by: -1), canDown: store.config.canStep(id, by: 1),
                   up: { store.config.step(id, by: -1) }, down: { store.config.step(id, by: 1) },
                   open: { pane = id == engine.claude.id ? .claude : .app(id) },
                   drop: { dragged, after in
                     let i = (ids.firstIndex(of: id) ?? 0) + (after ? 1 : 0)
                     // dropping lower in the same list: taking it out first moves the rest up by one
                     let from = ids.firstIndex(of: dragged)
                     store.config.place(dragged, side: side, at: from.map { $0 < i ? i - 1 : i } ?? i)
                   }) {
              if id == engine.claude.id { AppIcon(bundleID: ClaudePane.bundleID, fallback: "sparkle") } else { AppIcon(bundleID: id) }
            }
            .draggable(id)
          }
          if ids.isEmpty {
            Text("Drag apps here").foregroundStyle(.tertiary)
              .padding(.leading, 26)   // in line with the app icons, past the drag handle's space
              .frame(maxWidth: .infinity, alignment: .leading).row()
              .contentShape(Rectangle())
              .dropDestination(for: String.self) { items, _ in
                guard let id = items.first else { return false }
                store.config.place(id, side: side, at: 0); return true
              }
          }
        }
      } header: {
        Tipped("Notification order", "Drag apps to where they light on the bar. Higher apps win when colors run out.")
      }
      Section {
        HStack {
          addMenu
          Spacer()
        }.row()
      }
      if !lookalikes.isEmpty {
        Section {
          ForEach(lookalikes, id: \.self) { Text($0).font(.caption).foregroundStyle(.orange) }
        }
      }
      Section {
        Toggle(isOn: $store.config.meeting.enabled) {
          Label { Tipped("Calendar", "Pulses the bar when a meeting starts.") } icon: { Image(systemName: "calendar") }
        }.row()
        if store.config.meeting.enabled { Button("Calendar Settings…") { pane = .calendar }.row() }
      }
    }
    .formStyle(.grouped)
  }

  private func title(_ side: Side) -> String {
    switch side { case .left: "Left"; case .middle: "Middle"; case .right: "Right" }
  }

  private func name(_ id: String) -> String {
    id == engine.claude.id ? "Claude" : store.config.apps.first { $0.id == id }?.name ?? id
  }

  private func enabled(_ id: String) -> Binding<Bool> {
    if id == engine.claude.id { return $store.config.claude.sessionsOn }
    return Binding(
      get: { store.config.apps.first { $0.id == id }?.enabled ?? false },
      set: { on in if let i = store.config.apps.firstIndex(where: { $0.id == id }) { store.config.apps[i].enabled = on } })
  }

  private var addMenu: some View {
    let added = Set(store.config.apps.map(\.id))
    let known = Catalog.apps.filter { !added.contains($0.id) && NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.id) != nil }
    let skip = added.union([ClaudePane.bundleID, Bundle.main.bundleIdentifier ?? ""]).union(known.map(\.id))
    let running = NSWorkspace.shared.runningApplications
      .filter { $0.activationPolicy == .regular && $0.bundleIdentifier.map { !skip.contains($0) } == true }
      .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    return Menu("Add App…") {
      if !known.isEmpty || store.config.claude.removed {
        Section("Installed apps Woo knows") {
          if store.config.claude.removed {
            Button("Claude") { store.config.addClaude(); pane = .claude }
          }
          ForEach(known) { a in Button(a.name) { add(a) } }
        }
      }
      Section("Other running apps") {
        ForEach(running, id: \.processIdentifier) { r in
          Button(r.localizedName ?? r.bundleIdentifier!) {
            add(Config.App(id: r.bundleIdentifier!, name: r.localizedName ?? r.bundleIdentifier!, color: freeColor()))
          }
        }
      }
    }
    .fixedSize()
  }

  private func add(_ a: Config.App) {
    store.config.apps.append(a)
    if !store.config.order.contains(a.id) { store.config.order = store.config.ordered.filter { $0 != a.id } + [a.id] }
    pane = .app(a.id)
  }

  /// A color for an app Woo doesn't know, as far as possible from the colors already in use.
  private func freeColor() -> String {
    let used = notificationColors.map(\.1)
    let palette = ["ff3b30", "ff9500", "ffcc00", "34c759", "00c7be", "30b0ff", "007aff", "5856d6", "af52de", "ff2d55", "a2845e"]
    return palette.max { a, b in
      (used.map { a.rgb().distance(to: $0) }.min() ?? 999) < (used.map { b.rgb().distance(to: $0) }.min() ?? 999)
    } ?? "ffffff"
  }

  /// (label, color) for every notification color that can be on the bar.
  private var notificationColors: [(String, RGB)] {
    var out: [(String, RGB)] = []
    if store.config.claude.enabled {
      if store.config.claude.showNeedsInput { out.append(("Claude (needs input)", store.config.claude.needsInputColor.rgb())) }
      if store.config.claude.showUnread { out.append(("Claude (complete)", store.config.claude.unreadColor.rgb())) }
    }
    for a in store.config.apps where a.enabled { out.append((a.name, a.color.rgb())) }
    return out
  }

  /// Pairs of colors that are hard to tell apart on the bar.
  private var lookalikes: [String] {
    let c = notificationColors
    var out: [String] = []
    for i in c.indices { for j in c.indices where j > i && c[i].1.distance(to: c[j].1) < 120 {
      out.append("\(c[i].0) and \(c[j].0) look alike on the bar.")
    } }
    return out
  }
}

struct ClaudePane: View {
  static let bundleID = "com.anthropic.claudefordesktop"
  @ObservedObject var store: Store
  let engine: Engine
  @Binding var pane: SettingsPane?
  var body: some View {
    Form {
      Section {
        SwitchRow(title: "Claude Sessions", isOn: $store.config.claude.sessionsOn)
        if store.config.claude.enabled {
          ColorToggle(title: "Needs input", isOn: $store.config.claude.needsInputOn, hex: $store.config.claude.needsInputColor).nested()
          ColorToggle(title: "Complete", isOn: $store.config.claude.completeOn, hex: $store.config.claude.unreadColor).nested()
          HookToggle().nested()
          StepSlider(title: "Ignore after", tip: "Sessions quiet for longer than this get no LED.",
                     value: $store.config.claude.staleMinutes, stops: StepSlider.ignoreAfter).nested()
        }
      } header: {
        Tipped("Notifications", "One LED per session, like the dots in Claude's sidebar.")
      }
      Section {
        CurrentNotifications { engine.claude.current }
      }
      if store.config.statusEnabled {   // General → Device status turns every status off
        Section {
          ColorToggle(title: "Quick entry", isOn: $store.config.quickEntry.enabled, hex: $store.config.quickEntry.color)
        } header: {
          Tipped("Status", "Shows when Claude's voice or text quick entry is active.")
        }
      }
      RemoveAppSection {
        pane = .apps   // leave this page before Claude goes away
        store.config.removeClaude()
        // its "Include mid-response" switch goes with the page, so take Woo's Claude Code hook out too
        if case .off = ClaudeHooks.state() {} else {
          do { try ClaudeHooks.remove(); Log.write("Claude removed; Claude Code hook removed") }
          catch { Log.write("Claude removed; could not remove the Claude Code hook: \(error)") }
        }
      }
    }.formStyle(.grouped)
  }
}

struct BadgeAppPane: View {
  @ObservedObject var store: Store
  let engine: Engine
  let index: Int
  @Binding var pane: SettingsPane?

  var body: some View {
    let app = store.config.apps[index]
    let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id) != nil
    Form {
      Section {
        ColorToggle(title: "\(app.name) unread", isOn: $store.config.apps[index].enabled, hex: $store.config.apps[index].color)
        if app.enabled {
          SwitchRow(title: "Mirror badge count", tip: "Represents total unread count. Off forces one light",
                    isOn: $store.config.apps[index].mirrorCount).nested()
          ColorToggle(title: "All notifications", tip: "Include \"dot\" badges as single light",
                      isOn: $store.config.apps[index].showDot, hex: Binding(
                        get: { store.config.apps[index].dot.hex }, set: { store.config.apps[index].dotColor = $0 })).nested()
        }
      } header: {
        Text("Notifications")
      } footer: {
        if !installed { Text("\(app.name) isn't installed on this Mac.").font(.caption).foregroundStyle(.orange) }
      }
      if let browser = GmailExtension.browser(forApp: app.id) {
        GmailBadgeSection(browser: browser) { engine.apps.first(where: { $0.id == app.id })?.badge }
      }
      Section {
        CurrentNotifications {
          guard let src = engine.apps.first(where: { $0.id == app.id }) else { return "–" }
          if src.app.enabled, NSRunningApplication.runningApplications(withBundleIdentifier: app.id).isEmpty { return "\(app.name) isn't running" }
          return src.current
        }
      }
      RemoveAppSection {
        let id = app.id
        pane = .apps   // leave this page before its app goes away
        store.config.apps.removeAll { $0.id == id }
        store.config.order.removeAll { $0 == id }
      }
    }.formStyle(.grouped)
  }
}

/// A row in the Apps lists: icon and name (click to open its page), a drag handle and ↑ ↓ while the
/// pointer is over it, and its switch. Drop another app on it to put that app above or below it.
struct AppRow<Icon: View>: View {
  let name: String
  @Binding var on: Bool
  let canUp: Bool, canDown: Bool
  let up: () -> Void, down: () -> Void, open: () -> Void
  /// (dragged id, below this row?)
  let drop: (String, Bool) -> Void
  @ViewBuilder let icon: () -> Icon
  @State private var hovering = false
  @State private var height: CGFloat = 30

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
        .opacity(hovering ? 1 : 0).accessibilityHidden(true)
      icon()
      Button(name, action: open).buttonStyle(.plain)
      Spacer()
      Group {
        Button(action: up) { Image(systemName: "arrow.up") }.disabled(!canUp)
        Button(action: down) { Image(systemName: "arrow.down") }.disabled(!canDown)
      }
      .buttonStyle(.borderless)
      .opacity(hovering ? 1 : 0).allowsHitTesting(hovering)
      Toggle(name, isOn: $on).labelsHidden().toggleStyle(.switch).controlSize(.small)
    }
    .row()
    .contentShape(Rectangle())
    .onHover { hovering = $0 }
    .background(GeometryReader { g in Color.clear.onAppear { height = g.size.height } })
    .dropDestination(for: String.self) { items, at in
      guard let id = items.first else { return false }
      drop(id, at.y > height / 2)
      return true
    }
  }
}

/// On a Gmail browser app's page: Gmail has no Dock badge of its own, so offer Woo's extension that adds it.
struct GmailBadgeSection: View {
  let browser: GmailExtension.Browser
  /// the app's badge right now
  let badge: () -> String?
  @State private var copied: Bool
  @State private var seen = false
  @State private var error: String?

  init(browser: GmailExtension.Browser, copied: Bool = GmailExtension.isCopied, badge: @escaping () -> String?) {
    self.browser = browser; self.badge = badge; _copied = State(initialValue: copied)
  }

  var body: some View {
    Section {
      Text("Gmail doesn't put its unread count on its Dock icon, so Woo has nothing to read. Woo's small \(browser.name) extension adds it. It reads the Inbox count and nothing else, and sends nothing anywhere.")
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack {
        Button(copied ? "Show Extension Again…" : "Install Extension…") {
          do { try GmailExtension.install(for: browser); copied = true; error = nil } catch { self.error = error.localizedDescription }
        }
        Spacer()
        if seen { Label("Woo sees Gmail's badge", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.callout) }
      }.row()
      if copied && !seen {
        Text("In \(browser.name)'s extensions page, turn on Developer mode (top right), click Load unpacked and choose the \"\(GmailExtension.folderName)\" folder Woo showed in Finder. Then reload Gmail. With nothing unread there's no badge, so this turns green once a message comes in.")
          .font(.callout).fixedSize(horizontal: false, vertical: true)
      }
      if let error { Text(error).font(.caption).foregroundStyle(.red) }
    } header: {
      Text("Dock badge")
    }
    .onAppear(perform: refresh)
    .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in refresh() }
  }

  private func refresh() {
    if let b = badge(), !b.isEmpty { seen = true }
  }
}

/// "Remove app", at the bottom of an app's page. It comes back with Add App.
struct RemoveAppSection: View {
  let remove: () -> Void
  init(_ remove: @escaping () -> Void) { self.remove = remove }
  var body: some View {
    Section {
      HStack {
        Button("Remove app", role: .destructive, action: remove)
        Spacer()
      }.row()
    }
  }
}

/// "Current notifications": what a source shows right now, refreshed every second.
struct CurrentNotifications: View {
  let value: () -> String
  @State private var text = ""
  init(_ value: @escaping () -> String) { self.value = value }
  var body: some View {
    HStack {
      Text("Current notifications")
      Spacer()
      Text(text).foregroundStyle(.secondary)
    }
    .row()
    .onAppear { text = value() }
    .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in text = value() }
  }
}

/// "Include mid-response": installs or removes Woo's Claude Code hook, which lights the bar when a session
/// stops for an approval or a question before its turn ends.
struct HookToggle: View {
  @State private var state = ClaudeHooks.state()
  @State private var error: String?
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      SwitchRow(title: "Include mid-response", tip: "Also lights for approvals and questions before Claude finishes. Adds a small hook to Claude Code.",
                isOn: Binding(get: { state != .off }, set: { on in
        do { try on ? ClaudeHooks.install() : ClaudeHooks.remove(); error = nil } catch { self.error = "\(error)" }
        state = ClaudeHooks.state()
      }))
      if case .elsewhere(let cmd) = state { Text("The hook points at another copy of Woo: \(cmd)").font(.caption).foregroundStyle(.orange) }
      if let error { Text(error).font(.caption).foregroundStyle(.red) }
    }
  }
}

/// A slider over fixed stops (a rough log scale), showing the stop's label.
struct StepSlider: View {
  let title: String
  var tip: String? = nil
  @Binding var value: Int
  let stops: [(value: Int, label: String)]
  /// The stop nearest `v`, on a log scale (so 3 hours lands fairly between 2h and 4h).
  static func index(_ v: Int, in stops: [(value: Int, label: String)]) -> Int {
    let m = log(Double(max(1, v)))
    return stops.indices.min { abs(log(Double(stops[$0].value)) - m) < abs(log(Double(stops[$1].value)) - m) } ?? 0
  }
  var body: some View {
    let i = Self.index(value, in: stops)
    HStack {
      Tipped(title, tip)
      Spacer()
      Slider(value: Binding(get: { Double(i) }, set: { value = stops[Int($0.rounded())].value }),
             in: 0...Double(stops.count - 1), step: 1)
        .frame(maxWidth: 260)
      Text(stops[i].label).monospacedDigit().frame(width: 40, alignment: .trailing)
    }
    .row()
  }

  /// "Ignore after": how long a quiet Claude session keeps its LED, in minutes.
  static let ignoreAfter: [(value: Int, label: String)] = [
    (5, "5m"), (10, "10m"), (30, "30m"), (60, "1h"), (120, "2h"), (240, "4h"), (480, "8h"), (720, "12h"),
    (1_440, "1d"), (2_880, "2d"), (10_080, "7d"), (20_160, "14d"), (43_200, "30d"), (129_600, "3mo"), (259_200, "6mo"),
  ]
  /// "Dim after": how long without typing before the keys dim, in seconds.
  static let dimAfter: [(value: Int, label: String)] = [
    (10, "10s"), (30, "30s"), (60, "1m"), (120, "2m"), (180, "3m"), (300, "5m"), (600, "10m"), (900, "15m"), (1_800, "30m"), (3_600, "1h"),
  ]
}

struct MeetingsTab: View {
  @ObservedObject var store: Store
  let engine: Engine
  @State private var draft = ""
  @State private var reveal = false
  @State private var result = ""
  @State private var testing = false

  var body: some View {
    Form {
      Section {
        Toggle("Pulse the bar when a meeting starts", isOn: $store.config.meeting.enabled).row()
        if store.config.meeting.enabled {
          HStack {
            Group {
              if reveal { TextField("Calendar feed URL", text: $draft) } else { SecureField("Calendar feed URL", text: $draft) }
            }
            Button(reveal ? "Hide" : "Show") { reveal.toggle() }
          }.row().nested()
          HStack {
            Button("Save and Test") { saveAndTest() }.disabled(testing || draft == store.feedURL && store.feedURL.isEmpty)
            if !store.feedURL.isEmpty { Button("Remove") { draft = ""; store.saveFeedURL(""); result = "Feed removed." } }
            Spacer()
          }.row().nested()
          if !result.isEmpty { Text(result).font(.caption).foregroundStyle(result.contains("failed") ? .red : .secondary) }
        }
      } header: {
        Tipped("Calendar", "Paste your calendar's private iCal address. In Google Calendar, it's under Settings → your calendar → Integrate calendar. Stored securely in your private keychain.")
      }
      if store.config.meeting.enabled {
        Section {
          HStack {
            Tipped("Your email", "Used to skip meetings you declined.")
            Spacer()
            TextField("Your email", text: $store.config.meeting.myEmail, prompt: Text("you@example.com"))
              .labelsHidden().multilineTextAlignment(.trailing).frame(maxWidth: 280)
          }.row()
          Toggle("Only meetings with a Zoom link", isOn: $store.config.meeting.zoomOnly).row()
          Toggle("Skip events marked free", isOn: $store.config.meeting.skipFree).row()
          NumberField(title: "Start pulsing before the meeting", value: $store.config.meeting.leadMinutes, range: 0...30, unit: "min")
          NumberField(title: "Stop pulsing after the start", value: $store.config.meeting.giveUpMinutes, range: 1...120, unit: "min",
                      help: "Joining or snoozing stops it sooner.")
          NumberField(title: "Check the calendar every", value: $store.config.meeting.refreshMinutes, range: 1...60, unit: "min")
        }
        Section("Look") {
          HexColor(title: "Pulse bright", hex: $store.config.meeting.color)
          HexColor(title: "Pulse dim", hex: $store.config.meeting.lowColor)
          NumberField(title: "Pulse every", value: $store.config.meeting.pulseMs, range: 200...3000, unit: "ms")
        }
      }
    }
    .formStyle(.grouped)
    .onAppear { draft = store.feedURL }
  }

  private func saveAndTest() {
    store.saveFeedURL(draft)
    draft = store.feedURL
    guard !draft.isEmpty else { result = "Feed removed."; return }
    testing = true; result = "Checking the feed…"
    engine.meeting.refresh { msg in
      testing = false; result = msg
      engine.repaint()
    }
  }
}

/// `Woo --snapshot-settings <dir>`: render each settings tab to a PNG (for checking the layout without clicking).
enum SettingsSnapshot {
  static func run(_ dir: String) -> Int32 {
    _ = NSApplication.shared
    let engine = Engine()
    let store = Store(engine: engine, feedURL: "https://calendar.google.com/calendar/ical/example/private-xxxx/basic.ics", persist: false)
    let panes: [(String, SettingsPane)] = [("general", .general), ("apps", .apps), ("claude", .claude), ("app", .app(Catalog.slack.id)), ("calendar", .calendar)]
    var tabs: [(String, AnyView)] = panes.map { name, p in
      (name, AnyView(SettingsView(store: store, engine: engine).detail(p).frame(width: 560, height: 600)))   // pane content only: offscreen rendering misses the split view
    }
    // General as a release build shows it, with the update controls (scrolled to the bottom, where they are)
    tabs.append(("general-release", AnyView(GeneralPane(store: store, engine: engine)
      .onAppear { Updates.shared.previewing = true }.frame(width: 560, height: 820))))
    // a Gmail browser app's Dock badge section, after Install Extension (it's only on such an app's page)
    tabs.append(("gmail-badge", AnyView(Form { GmailBadgeSection(browser: GmailExtension.chrome, copied: true) { nil } }
      .formStyle(.grouped).frame(width: 560, height: 600))))
    // the sidebar, with Slack turned off to show the grayed row
    var off = store.config.apps; if !off.isEmpty { off[0].enabled = false }
    let offStore = Store(engine: Engine(), feedURL: store.feedURL, persist: false)
    offStore.config.apps = off
    tabs.append(("sidebar", AnyView(SettingsView(store: offStore, engine: engine).sidebar.listStyle(.sidebar).frame(width: 560, height: 600))))
    // the whole window: the logo above the sidebar panel, and the General page
    tabs.append(("window", AnyView(SettingsView(store: store, engine: engine).frame(width: 760, height: 600))))
    for (name, view) in tabs {
      let height = name == "general-release" ? 820.0 : 600.0, width = name == "window" ? 760.0 : 560.0
      let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled, .closable], backing: .buffered, defer: false)
      window.title = "Woo Settings"
      window.contentViewController = NSHostingController(rootView: view)
      window.setContentSize(NSSize(width: width, height: height))
      window.orderFrontRegardless()
      RunLoop.main.run(until: Date().addingTimeInterval(1.5))
      guard let v = window.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
      v.cacheDisplay(in: v.bounds, to: rep)
      try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("settings-\(name).png"))
      window.orderOut(nil)
    }
    // the menu bar icon in a few states, white on a dark 24 pt bar, at 4x
    let o = RGB(255, 106, 0), r = RGB(224, 30, 90)
    let states: [(String, Pixels, Bool, Bool)] = [
      ("idle", Array(repeating: nil, count: 10), true, false),
      ("busy", [o, o, o, nil, nil, nil, nil, nil, r, r], true, false),
      ("paused", [o, o, nil, nil, nil, nil, nil, nil, nil, nil], true, true),
    ]
    let px = 4.0, barH = 24.0
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(3 * 34 * px), pixelsHigh: Int(barH * px), bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.cgContext.scaleBy(x: px, y: px)
    NSColor(white: 0.15, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 3 * 34, height: barH).fill()
    for (i, st) in states.enumerated() {
      let img = StatusIcon.image(st.1, connected: st.2, paused: st.3)
      let tinted = NSImage(size: img.size, flipped: false) { rect in
        img.draw(in: rect); NSColor.white.set(); rect.fill(using: .sourceAtop); return true
      }
      tinted.draw(in: NSRect(x: Double(i) * 34 + 8, y: (barH - 18) / 2, width: 18, height: 18))
    }
    NSGraphicsContext.current = nil
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("icon.png"))
    menuPreview(dir)
    print("wrote \(tabs.count) images to \(dir)")
    return 0
  }

  /// The top of the menu with sample rows, drawn like a dark menu, at 3x (menu.png).
  static func menuPreview(_ dir: String) {
    let mic = MenuRow(id: nil, name: "Microphone", dots: [MenuDot(color: RGB(255, 200, 0))])
    // Claude needs input but nothing's complete; Linear has nothing waiting
    let apps = [
      MenuRow(id: "claude", name: "Claude", dots: [MenuDot(color: RGB(255, 106, 0)), MenuDot(color: RGB(0, 200, 255), lit: false)]),
      MenuRow(id: "a", name: "Linear", dots: [MenuDot(color: RGB(94, 106, 210), lit: false)]),
      MenuRow(id: "b", name: "Slack", dots: [MenuDot(color: RGB(224, 30, 90))]),
    ]
    let all = [mic] + apps
    let w = all.map { MenuDots.width($0.dots) }.max() ?? 0
    enum Line { case row(MenuRow), separator, plain(String) }
    let lines: [Line] = all.map { .row($0) } + [.separator, .plain("Settings…"), .plain("Pause"), .plain("Quit Woo")]
    let scale = 3.0, width = 260.0, rowH = 22.0, sepH = 11.0
    let height = lines.reduce(10.0) { h, l in if case .separator = l { return h + sepH }; return h + rowH }
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)
    NSColor(white: 0.17, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: width, height: height), xRadius: 8, yRadius: 8).fill()
    let text: [NSAttributedString.Key: Any] = [.font: NSFont.menuFont(ofSize: 13), .foregroundColor: NSColor(white: 0.93, alpha: 1)]
    var y = height - 5
    for l in lines {
      switch l {
      case .row(let r):
        y -= rowH
        MenuDots.image(r.dots, minWidth: w).draw(at: NSPoint(x: 14, y: y + (rowH - MenuDots.height) / 2), from: .zero, operation: .sourceOver, fraction: 1)
        (r.name as NSString).draw(at: NSPoint(x: 14 + w + 6, y: y + 3), withAttributes: text)
      case .plain(let t):
        y -= rowH; (t as NSString).draw(at: NSPoint(x: 14, y: y + 3), withAttributes: text)
      case .separator:
        y -= sepH; NSColor(white: 0.3, alpha: 1).setFill(); NSRect(x: 14, y: y + sepH / 2, width: width - 28, height: 1).fill()
      }
    }
    NSGraphicsContext.current = nil
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("menu.png"))
  }
}
