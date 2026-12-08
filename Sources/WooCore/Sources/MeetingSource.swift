// Calendar meetings: the whole bar pulses from `leadMinutes` before a (Zoom) meeting starts until you
// join (Zoom's in-meeting process is running), the meeting ends, `giveUpMinutes` pass, or you snooze it.
// Meetings come from an iCalendar feed URL, refreshed every `refreshMinutes`.
import Darwin
import Foundation

public final class MeetingSource: AttentionSource {
  public let id = "meeting", name = "Meetings"
  public let pollInterval: TimeInterval = 2
  public var config = Config.Meeting()
  /// The feed URL (secret; kept in the Keychain by the app). A local path or file:// URL works for testing.
  public var feedURL = "" { didSet { if feedURL != oldValue { events = []; lastAttempt = nil; fetchedAt = nil; error = nil } } }
  /// Called on the main queue when a fetch finished and changed something.
  public var onUpdate: (() -> Void)?
  public var log: (String) -> Void = { _ in }

  public private(set) var events: [CalendarEvent] = []
  public private(set) var fetchedAt: Date?
  public private(set) var error: String?
  public private(set) var inCall = false
  public private(set) var snoozedUntil: Date?
  private var lastAttempt: Date?
  private var fetching = false
  private var lastDue: String?

  public init() {}

  public var configured: Bool { config.enabled && !feedURL.isEmpty }

  // ---------- due ----------
  public func due(now: Date) -> CalendarEvent? {
    guard configured, !inCall else { return nil }
    if let s = snoozedUntil, now < s { return nil }
    let t = Int64(now.timeIntervalSince1970 * 1000)
    return events.first { e in
      e.start - Int64(config.leadMinutes) * 60_000 <= t && t < min(e.end, e.start + Int64(config.giveUpMinutes) * 60_000)
    }
  }
  public func next(now: Date) -> CalendarEvent? {
    let t = Int64(now.timeIntervalSince1970 * 1000)
    return events.first { $0.start > t }
  }
  /// Snooze until `until`, or by default until the current meeting ends (30 minutes when none is due).
  public func snooze(until: Date? = nil, now: Date = Date()) {
    snoozedUntil = until ?? due(now: now)?.endDate ?? now.addingTimeInterval(30 * 60)
  }
  public func unsnooze() { snoozedUntil = nil }

  // ---------- polling ----------
  public func poll(now: Date) -> Bool {
    var changed = false
    let call = configured && Self.processRunning(config.inCallProcess)
    if call != inCall { inCall = call; changed = true; log("zoom call \(call ? "started" : "ended")") }
    if configured && !fetching, lastAttempt.map({ now.timeIntervalSince($0) >= Double(max(1, config.refreshMinutes)) * 60 }) ?? true {
      refresh()
    }
    if let s = snoozedUntil, now >= s { snoozedUntil = nil }
    let d = due(now: now).map { "\($0.uid)@\($0.start)" }
    if d != lastDue { lastDue = d; changed = true }
    return changed
  }

  /// Fetch the feed now. `done` gets a one-line result for the menu.
  public func refresh(done: ((String) -> Void)? = nil) {
    guard configured else { done?("No calendar feed set (Settings → Meetings)"); return }
    guard !fetching else { done?("Already refreshing"); return }
    fetching = true; lastAttempt = Date()
    let url = feedURL, cfg = config
    Self.fetch(url) { result in
      let now = Date()
      let outcome: Result<[CalendarEvent], Error> = result.flatMap { text in
        Result { try Self.meetings(in: text, now: now, config: cfg) }
      }
      DispatchQueue.main.async {
        self.fetching = false
        switch outcome {
        case .success(let list):
          let changed = list.map { "\($0.uid)@\($0.start)-\($0.end)" } != self.events.map { "\($0.uid)@\($0.start)-\($0.end)" }
          self.events = list; self.error = nil; self.fetchedAt = now
          let nx = self.next(now: now)
          let count = "\(list.count) meeting\(list.count == 1 ? "" : "s") in the next week"
          let msg = count + (nx.map { ", next \"\($0.title)\" \(Self.when($0.startDate, now: now))" } ?? "")
          // the log never gets meeting titles
          if changed { self.log("calendar: " + count + (nx.map { ", next one \(Self.when($0.startDate, now: now))" } ?? "")) }
          if changed { self.onUpdate?() }
          done?("Calendar refreshed: \(msg)")
        case .failure(let e):
          let m = (e as? FeedError)?.description ?? e.localizedDescription
          if self.error != m { self.log("calendar fetch failed: \(m)") }
          self.error = m
          done?("Calendar fetch failed: \(m)")
        }
      }
    }
  }

  public enum FeedError: Error, CustomStringConvertible {
    case http(Int), notICS(html: Bool), unreadable
    public var description: String {
      switch self {
      case .http(let c): return "HTTP \(c)"
      case .notICS(let html): return "not an iCalendar feed (got \(html ? "an HTML page" : "something else")); use the \"Secret address in iCal format\" from Google Calendar settings, which ends in basic.ics"
      case .unreadable: return "could not read the feed"
      }
    }
  }

  /// The meetings in a feed between 12 hours ago and a week from now, after the filters: not cancelled, not
  /// marked free (skipFree), with a Zoom link (zoomOnly), not declined by myEmail.
  public static func meetings(in text: String, now: Date, config: Config.Meeting) throws -> [CalendarEvent] {
    guard text.contains("BEGIN:VCALENDAR") else {
      throw FeedError.notICS(html: text.drop(while: { $0.isWhitespace }).hasPrefix("<"))
    }
    let t = Int64(now.timeIntervalSince1970 * 1000)
    let me = config.myEmail.lowercased().trimmingCharacters(in: .whitespaces)
    return ICS.instances(text, from: t - 12 * 3_600_000, to: t + 7 * 86_400_000).filter { e in
      if e.status == "CANCELLED" { return false }
      if config.skipFree && e.transp == "TRANSPARENT" { return false }
      if config.zoomOnly && !e.mentionsZoom { return false }
      if !me.isEmpty && e.attendees.contains(where: { $0.email == me && $0.partstat == "DECLINED" }) { return false }
      return true
    }
  }

  static func fetch(_ src: String, _ done: @escaping (Result<String, Error>) -> Void) {
    let isRemote = src.hasPrefix("http://") || src.hasPrefix("https://") || src.hasPrefix("webcal://")
    if !isRemote {
      let path = src.hasPrefix("file://") ? (URL(string: src)?.path ?? src) : src.expandingTilde
      DispatchQueue.global().async {
        if let s = try? String(contentsOfFile: path, encoding: .utf8) { done(.success(s)) } else { done(.failure(FeedError.unreadable)) }
      }
      return
    }
    guard let url = URL(string: src.hasPrefix("webcal://") ? "https://" + src.dropFirst(9) : src) else { done(.failure(FeedError.unreadable)); return }
    var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
    req.setValue("Woo/1", forHTTPHeaderField: "User-Agent")
    URLSession.shared.dataTask(with: req) { data, resp, err in
      if let err { done(.failure(err)); return }
      if let h = resp as? HTTPURLResponse, h.statusCode != 200 { done(.failure(FeedError.http(h.statusCode))); return }
      guard let data, let s = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { done(.failure(FeedError.unreadable)); return }
      done(.success(s))
    }.resume()
  }

  /// Whether a process with this exact name is running (Zoom's CptHost exists only during a meeting).
  public static func processRunning(_ name: String) -> Bool {
    guard !name.isEmpty else { return false }
    let n = proc_listallpids(nil, 0)
    guard n > 0 else { return false }
    var pids = [pid_t](repeating: 0, count: Int(n) + 64)
    let got = pids.withUnsafeMutableBufferPointer { proc_listallpids($0.baseAddress, Int32($0.count * MemoryLayout<pid_t>.size)) }
    var buf = [CChar](repeating: 0, count: 1024)
    for pid in pids.prefix(Int(max(0, got))) where pid > 0 {
      if proc_name(pid, &buf, UInt32(buf.count)) > 0, String(cString: buf) == name { return true }
    }
    return false
  }

  // ---------- drawing ----------
  public func overlay(_ px: inout Pixels, allocation: [String: Int], now: Date) {
    guard due(now: now) != nil else { return }
    let ms = Int64(now.timeIntervalSince1970 * 1000), period = Int64(max(0, config.pulseMs))
    let low = period > 0 && (ms / period) % 2 == 1
    let c = (low ? config.lowColor : config.color).rgb()
    for i in px.indices { px[i] = c }
  }
  public func animating(now: Date) -> Bool { config.pulseMs > 0 && due(now: now) != nil }

  public var summary: String { summary(now: Date()) }
  public func summary(now: Date) -> String {
    if !config.enabled { return "Meetings: off" }
    if feedURL.isEmpty { return "Meetings: no calendar feed set" }
    if let d = due(now: now) { return "Meeting now: \(d.title)" }
    if let s = snoozedUntil, now < s { return "Meetings: snoozed until \(Self.time(s))" }
    if inCall { return "Meetings: in a Zoom call" }
    if let error, events.isEmpty { return "Meetings: \(error.prefix(60))" }
    if fetchedAt == nil { return "Meetings: loading calendar…" }
    if let n = next(now: now) { return "Next: \(n.title) \(Self.when(n.startDate, now: now))" }
    return "Meetings: none in the next week"
  }

  /// `summary` without meeting titles.
  public var logLine: String {
    let now = Date(), line = summary(now: now)
    if due(now: now) != nil { return "Meeting now" }
    if line.hasPrefix("Next: "), let n = next(now: now) { return "Next meeting \(Self.when(n.startDate, now: now))" }
    return line
  }

  static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
  static func when(_ d: Date, now: Date) -> String {
    let cal = Calendar.current
    if cal.isDate(d, inSameDayAs: now) { return "at \(time(d))" }
    if let t = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(d, inSameDayAs: t) { return "tomorrow at \(time(d))" }
    return d.formatted(.dateTime.weekday(.wide).hour().minute())
  }
}

extension MeetingSource {
  /// Tests only: install events without fetching.
  func setEventsForTesting(_ list: [CalendarEvent]) { events = list; fetchedAt = Date() }
}
