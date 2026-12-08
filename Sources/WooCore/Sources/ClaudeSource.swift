// Claude desktop app sessions, read from the app's own per-session files: the same facts behind the
// sidebar dots. Needs input = orange, finished and unread = cyan, working or read = nothing.
import Foundation

public struct ClaudeSession: Equatable {
  public enum State: String { case needsInput, unread }
  public let id: String, title: String
  public var state: State?
  public let since: Double, activity: Double, focused: Double
  /// Claude Code's own session ids for this session (what hooks report as session_id)
  public var cliIDs: [String] = []
  /// when the current turn opened and the last turn ended (ms)
  public var turnOpen: Double = 0, edge: Double = 0
  public var working: Bool { turnOpen > 0 && turnOpen > edge }
}

public final class ClaudeSource: AttentionSource {
  public let id = "claude", name = "Claude"
  public let pollInterval: TimeInterval = 2
  public var config = Config.Claude()
  public private(set) var sessions: [ClaudeSession] = []   // the ones that light an LED, needs input first
  public private(set) var error: String?
  private var cache: [String: (mtime: Date, session: ClaudeSession)] = [:]
  /// Where woo-hook leaves a marker per Claude Code session while it waits on you mid-turn.
  public var markersDir = "~/Library/Application Support/Woo/claude-waiting"

  public init() {}

  /// Derived like the sidebar. A turn open after the last turn edge = working (no dot). `standingAsk` is the
  /// app's own needs-input marker: set when a turn ends with a question for the user, removed once they
  /// answer. A turn that ended after the session was last focused = unread.
  /// Not visible in the files: an approval prompt or a question in the middle of a turn (the sidebar shows
  /// needs input; the file only says a turn is open). Woo's Claude Code hook covers that; see `withMarkers`.
  /// (turnWrapUp.asksUser and postTurnSummary.needs_action are not reliable for this.)
  public static func derive(_ d: [String: Any]) -> ClaudeSession.State? {
    if d["isArchived"] as? Bool == true { return nil }
    let edge = num(d["lastTurnEdgeAt"]), focus = num(d["lastFocusedAt"]), open = num(d["turnOpenAt"])
    if open > 0 && open > edge { return nil }
    if let ask = d["standingAsk"] as? [String: Any], ask["at"] != nil, !(ask["at"] is NSNull) { return .needsInput }
    // A turn that ends within a moment of the session being focused ended while you were looking at it;
    // the app counts that as read.
    if edge > focus + focusGraceMs { return .unread }
    return nil
  }
  public static let focusGraceMs = 2000.0
  static func num(_ v: Any?) -> Double { (v as? NSNumber)?.doubleValue ?? 0 }

  public static func session(from data: Data, fallbackID: String) -> ClaudeSession? {
    guard let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
    var s = ClaudeSession(id: d["sessionId"] as? String ?? fallbackID, title: d["title"] as? String ?? "", state: derive(d),
                          since: num(d["lastTurnEdgeAt"]), activity: num(d["lastActivityAt"]), focused: num(d["lastFocusedAt"]))
    s.cliIDs = Array(Set([d["cliSessionId"], d["lastAssistantCliSessionId"]].compactMap { $0 as? String }))
    s.turnOpen = num(d["turnOpenAt"]); s.edge = num(d["lastTurnEdgeAt"])
    return s
  }

  /// A working session whose Claude Code session left a marker during the current turn needs input.
  /// Markers from an earlier turn are ignored, so a missed cleanup cannot keep an LED lit.
  public static func withMarkers(_ all: [ClaudeSession], markers: [String: Double]) -> [ClaudeSession] {
    all.map { s in
      guard s.state == nil, s.working, s.cliIDs.contains(where: { (markers[$0] ?? 0) >= s.turnOpen - 5000 }) else { return s }
      var t = s; t.state = .needsInput; return t
    }
  }

  /// Markers by Claude Code session id -> time written (ms). Markers older than a day are deleted.
  func readMarkers(now: Date) -> [String: Double] {
    let fm = FileManager.default, dir = markersDir.expandingTilde
    var out: [String: Double] = [:]
    for name in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where name.hasSuffix(".json") {
      let path = dir + "/" + name
      guard let data = fm.contents(atPath: path),
            let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let at = (d["at"] as? NSNumber)?.doubleValue else { continue }
      if now.timeIntervalSince1970 * 1000 - at > 86_400_000 { try? fm.removeItem(atPath: path); continue }
      out[String(name.dropLast(5))] = at
    }
    return out
  }

  /// The sessions that get an LED: not the one open in the app (latest focus, which shows no dot in the
  /// sidebar), not stale, needs input first, then oldest first.
  public static func lit(_ all: [ClaudeSession], now: Date, staleMinutes: Int, showNeedsInput: Bool = true, showUnread: Bool) -> [ClaudeSession] {
    let open = all.max { $0.focused < $1.focused }
    let cutoff = now.timeIntervalSince1970 * 1000 - Double(staleMinutes) * 60_000
    return all.filter { s in
      guard let st = s.state, s.id != open?.id, s.activity >= cutoff else { return false }
      return st == .needsInput ? showNeedsInput : showUnread
    }.sorted { a, b in a.state == b.state ? a.since < b.since : a.state == .needsInput }
  }

  public func poll(now: Date) -> Bool {
    guard config.enabled else { let changed = !sessions.isEmpty; sessions = []; return changed }
    let fm = FileManager.default, root = config.sessionsDir.expandingTilde
    var files: [String] = []
    do {
      for org in try fm.contentsOfDirectory(atPath: root) {
        let p1 = root + "/" + org
        guard let users = try? fm.contentsOfDirectory(atPath: p1) else { continue }
        for u in users {
          let p2 = p1 + "/" + u
          guard let names = try? fm.contentsOfDirectory(atPath: p2) else { continue }
          files += names.filter { $0.hasPrefix("local_") && $0.hasSuffix(".json") }.map { p2 + "/" + $0 }
        }
      }
      error = nil
    } catch {
      self.error = "cannot read the Claude app's session folder"
      let changed = !sessions.isEmpty; sessions = []; return changed
    }
    var seen = Set<String>()
    for f in files {
      seen.insert(f)
      guard let mtime = (try? fm.attributesOfItem(atPath: f))?[.modificationDate] as? Date else { continue }
      if let c = cache[f], c.mtime == mtime { continue }
      // a file caught mid-write does not parse; the next poll gets it
      guard let data = fm.contents(atPath: f), let s = Self.session(from: data, fallbackID: f) else { continue }
      cache[f] = (mtime, s)
    }
    for k in cache.keys where !seen.contains(k) { cache[k] = nil }
    let all = Self.withMarkers(cache.values.map(\.session), markers: readMarkers(now: now))
    let next = Self.lit(all, now: now, staleMinutes: config.staleMinutes, showNeedsInput: config.showNeedsInput, showUnread: config.showUnread)
    let changed = next.map { [$0.id, $0.state?.rawValue ?? ""] } != sessions.map { [$0.id, $0.state?.rawValue ?? ""] }
    sessions = next
    return changed
  }

  public var lane: Lane? {
    let ask = config.needsInputColor.rgb(), unread = config.unreadColor.rgb()
    return Lane(id: id, side: config.side, colors: sessions.map { $0.state == .needsInput ? ask : unread })
  }

  public var needsInput: Int { sessions.filter { $0.state == .needsInput }.count }
  public var unread: Int { sessions.count - needsInput }

  public var summary: String { "Claude: " + (error ?? current.lowercased()) }

  /// The sessions lit now, for Settings ("2 need input, 1 complete").
  public var current: String {
    if !config.enabled { return "Off" }
    if let error { return error.prefix(1).uppercased() + error.dropFirst() }
    if sessions.isEmpty { return "Nothing waiting" }
    var parts: [String] = []
    if needsInput > 0 { parts.append("\(needsInput) need\(needsInput == 1 ? "s" : "") input") }
    if unread > 0 { parts.append("\(unread) complete") }
    return parts.joined(separator: ", ")
  }
}
