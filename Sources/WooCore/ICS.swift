// Minimal iCalendar reader: the event instances of a feed (Google Calendar's "Secret address in iCal
// format" works) that overlap a time window. Handles TZID/UTC/floating times, RRULE (DAILY, WEEKLY,
// MONTHLY, YEARLY with INTERVAL, COUNT, UNTIL, BYDAY, BYMONTHDAY), EXDATE and RECURRENCE-ID overrides.
// All-day events are ignored. Port of ics.js.
//
// Times are Int64 milliseconds. A "wall" value is the epoch milliseconds of the event's local wall-clock
// fields read as if they were UTC (what Date.UTC(y, m, d, h, mi, s) gives in JavaScript).
import Foundation

public struct CalendarEvent: Equatable {
  public struct Attendee: Equatable { public let email, partstat, cn: String }
  public var uid = "", title = "", location = "", description = "", url = "", status = "", transp = "OPAQUE", organizer = ""
  public var attendees: [Attendee] = []
  public var recurring = false
  public var start: Int64 = 0, end: Int64 = 0
  public var instance: Int64 = 0
  public var startDate: Date { Date(timeIntervalSince1970: Double(start) / 1000) }
  public var endDate: Date { Date(timeIntervalSince1970: Double(end) / 1000) }
  public var mentionsZoom: Bool { (location + " " + description + " " + url).range(of: "zoom.us", options: .caseInsensitive) != nil }
}

public enum ICS {
  static let day: Int64 = 86_400_000

  // ---------- civil time (proleptic Gregorian, UTC) ----------
  static func floorDiv(_ a: Int64, _ b: Int64) -> Int64 { a >= 0 ? a / b : -((-a + b - 1) / b) }
  static func daysFromCivil(_ y0: Int64, _ m: Int64, _ d: Int64) -> Int64 {
    let y = m <= 2 ? y0 - 1 : y0
    let era = floorDiv(y, 400), yoe = y - era * 400
    let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
    return era * 146_097 + doe - 719_468
  }
  static func civilFromDays(_ z0: Int64) -> (y: Int64, m: Int64, d: Int64) {
    let z = z0 + 719_468, era = floorDiv(z, 146_097), doe = z - era * 146_097
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100), mp = (5 * doy + 2) / 153
    let d = doy - (153 * mp + 2) / 5 + 1, m = mp < 10 ? mp + 3 : mp - 9
    return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
  }
  /// Date.UTC(y, month0, d, h, mi, s): month0 and d may overflow (d = 0 is the last day of the previous month).
  public static func utc(_ y: Int64, _ month0: Int64, _ d: Int64, _ h: Int64 = 0, _ mi: Int64 = 0, _ s: Int64 = 0) -> Int64 {
    let yy = y + floorDiv(month0, 12), mm = month0 - floorDiv(month0, 12) * 12
    let days = daysFromCivil(yy, mm + 1, 1) + d - 1
    return days * day + ((h * 60 + mi) * 60 + s) * 1000
  }
  static func fields(_ ms: Int64) -> (y: Int64, m0: Int64, d: Int64) { let c = civilFromDays(floorDiv(ms, day)); return (c.y, c.m - 1, c.d) }
  /// 0 = Sunday
  static func weekday(_ ms: Int64) -> Int { Int(((floorDiv(ms, day) + 4) % 7 + 7) % 7) }

  // ---------- zones ----------
  static func zone(_ id: String) -> TimeZone? { TimeZone(identifier: id) }
  static func tzOffset(_ tz: String, _ utcMs: Int64) -> Int64 {
    guard let z = zone(tz) else { return 0 }
    return Int64(z.secondsFromGMT(for: Date(timeIntervalSince1970: Double(utcMs) / 1000))) * 1000
  }
  static func wallToUTC(_ wall: Int64, _ tz: String?) -> Int64 {
    guard let tz else { return wall }
    var u = wall - tzOffset(tz, wall)
    let o2 = tzOffset(tz, u)
    if u + o2 != wall { u = wall - o2 }
    return u
  }

  struct DT { let wall: Int64; let tz: String?; let allDay: Bool }
  static func parseDT(_ value: String, _ params: [String: String], _ defaultTz: String?) -> DT? {
    let v = Array(value.utf8)
    func num(_ a: Int, _ n: Int) -> Int64? {
      guard a + n <= v.count else { return nil }
      var r: Int64 = 0
      for c in v[a..<a + n] { guard c >= 48 && c <= 57 else { return nil }; r = r * 10 + Int64(c - 48) }
      return r
    }
    if params["VALUE"] == "DATE" || (v.count == 8 && num(0, 8) != nil) {
      guard let y = num(0, 4), let m = num(4, 2), let d = num(6, 2) else { return nil }
      return DT(wall: utc(y, m - 1, d), tz: nil, allDay: true)
    }
    // YYYYMMDDTHHMM[SS][Z]
    guard v.count >= 13, v[8] == UInt8(ascii: "T"), let y = num(0, 4), let mo = num(4, 2), let d = num(6, 2),
          let h = num(9, 2), let mi = num(11, 2) else { return nil }
    var i = 13, s: Int64 = 0
    if let ss = num(13, 2) { s = ss; i = 15 }
    let z = i < v.count && v[i] == UInt8(ascii: "Z")
    guard i + (z ? 1 : 0) == v.count else { return nil }
    var tz: String? = z ? nil : (params["TZID"] ?? defaultTz)
    if let t = tz, zone(t) == nil { tz = defaultTz.flatMap { zone($0) != nil ? $0 : nil } }
    return DT(wall: utc(y, mo - 1, d, h, mi, s), tz: tz, allDay: false)
  }

  static func unescape(_ s: String) -> String {
    var out = "", it = Array(s), i = 0
    while i < it.count {
      let c = it[i]
      if c == "\\", i + 1 < it.count {
        let n = it[i + 1]
        if n == "n" || n == "N" { out.append("\n"); i += 2; continue }
        if n == "," || n == ";" || n == "\\" { out.append(n); i += 2; continue }
      }
      out.append(c); i += 1
    }
    return out
  }

  // ---------- parsing ----------
  struct Prop { let value: String; let params: [String: String] }
  struct RawEvent { var props: [String: Prop] = [:]; var exdates: [DT] = []; var attendees: [Prop] = [] }

  /// Split "NAME;P=V;P2=\"a:b\":value" at the first colon outside quotes.
  static func splitLine(_ line: Substring) -> (String, [String: String], String)? {
    var inQuote = false, colon: Substring.Index?
    for i in line.indices {
      let c = line[i]
      if c == "\"" { inQuote.toggle() } else if c == ":" && !inQuote { colon = i; break }
    }
    guard let colon else { return nil }
    let head = line[..<colon], value = String(line[line.index(after: colon)...])
    var parts: [Substring] = []; var cur = head.startIndex; inQuote = false
    for i in head.indices {
      if head[i] == "\"" { inQuote.toggle() } else if head[i] == ";" && !inQuote { parts.append(head[cur..<i]); cur = head.index(after: i) }
    }
    parts.append(head[cur...])
    var params: [String: String] = [:]
    for p in parts.dropFirst() {
      guard let eq = p.firstIndex(of: "="), eq != p.startIndex else { continue }
      var v = String(p[p.index(after: eq)...])
      if v.hasPrefix("\"") { v.removeFirst() }
      if v.hasSuffix("\"") { v.removeLast() }
      params[p[..<eq].uppercased()] = v
    }
    return (String(parts[0]), params, value)
  }

  static func parse(_ text: String) -> (events: [RawEvent], calTz: String?) {
    let unfolded = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
      .replacingOccurrences(of: "\n ", with: "").replacingOccurrences(of: "\n\t", with: "")
    var events: [RawEvent] = [], cur: RawEvent?, calTz: String?, inTz = 0
    for line in unfolded.split(separator: "\n", omittingEmptySubsequences: true) {
      if line == "BEGIN:VEVENT" { cur = RawEvent(); continue }
      if line == "END:VEVENT" { if let c = cur { events.append(c) }; cur = nil; continue }
      if line == "BEGIN:VTIMEZONE" { inTz += 1 }
      if line == "END:VTIMEZONE" { inTz -= 1 }
      guard let (name, params, value) = splitLine(line) else { continue }
      guard cur != nil else { if inTz == 0 && name == "X-WR-TIMEZONE" { calTz = value }; continue }
      switch name {
      case "EXDATE": for v in value.split(separator: ",") { if let d = parseDT(String(v), params, calTz) { cur!.exdates.append(d) } }
      case "ATTENDEE": cur!.attendees.append(Prop(value: value, params: params))
      default: cur!.props[name] = Prop(value: value, params: params)
      }
    }
    return (events, calTz)
  }

  struct Rule {
    var freq: String, interval: Int64, count: Int?, until: String?
    var byday: [(ord: Int, day: Int)]?, bymonthday: [Int]?, wkst: String
  }
  static let dayNames = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"]
  static func parseRule(_ s: String) -> Rule {
    var r: [String: String] = [:]
    for part in s.split(separator: ";") {
      let kv = part.split(separator: "=", maxSplits: 1)
      if kv.count == 2 { r[String(kv[0])] = String(kv[1]) }
    }
    let byday: [(Int, Int)]? = r["BYDAY"].map { list in
      list.split(separator: ",").compactMap { x -> (Int, Int)? in
        let code = String(x.suffix(2)), ord = Int(x.dropLast(2)) ?? 0
        guard let d = dayNames.firstIndex(of: code) else { return nil }
        return (ord, d)
      }
    }
    return Rule(freq: r["FREQ"] ?? "", interval: Int64(r["INTERVAL"] ?? "1") ?? 1, count: r["COUNT"].flatMap { Int($0) }, until: r["UNTIL"],
                byday: byday, bymonthday: r["BYMONTHDAY"].map { $0.split(separator: ",").compactMap { Int($0) } }, wkst: r["WKST"] ?? "MO")
  }

  /// Candidate wall-clock starts of a recurring event between winStart and winEnd (wall ms).
  static func expand(_ startWall: Int64, _ rule: Rule, _ winStart: Int64, _ winEnd: Int64, _ untilWall: Int64?) -> [Int64] {
    var out: [Int64] = []
    let tod = startWall % day, d0 = startWall - tod
    let lo = winStart - 31 * day
    func push(_ w: Int64) { if w >= startWall && w >= lo && w <= winEnd { out.append(w) } }
    let maxIter = 5000
    var n = 0
    switch rule.freq {
    case "DAILY":
      let step = rule.interval * day
      var w = startWall
      if lo > w { w += ((lo - w) / step) * step }
      while w <= winEnd && n < maxIter {
        if rule.byday == nil || rule.byday!.contains(where: { $0.day == weekday(w) }) { push(w) }
        w += step; n += 1
      }
    case "WEEKLY":
      let days = rule.byday?.map(\.day) ?? [weekday(startWall)]
      let wkstart = d0 - Int64((weekday(d0) - (rule.wkst == "SU" ? 0 : 1) + 7) % 7) * day
      let step = rule.interval * 7 * day
      var w = wkstart
      if lo > w { w += ((lo - w) / step) * step }
      while w <= winEnd && n < maxIter {
        for dd in days { push(w + Int64((dd - weekday(w) + 7) % 7) * day + tod) }
        w += step; n += 1
      }
    case "MONTHLY", "YEARLY":
      let s = fields(startWall)
      let months = rule.freq == "YEARLY" ? 12 * rule.interval : rule.interval
      var k: Int64 = 0
      while n < maxIter {
        let y = s.y, mo = s.m0 + k * months
        if utc(y, mo, 1) > winEnd { break }
        let dim = fields(utc(y, mo + 1, 0)).d
        var dayNums: [Int64] = []
        if let bd = rule.byday, !bd.isEmpty {
          for b in bd {
            if b.ord == 0 { for d in 1...dim where weekday(utc(y, mo, d)) == b.day { dayNums.append(d) } }
            else if b.ord > 0 { var c = 0; for d in 1...dim where weekday(utc(y, mo, d)) == b.day { c += 1; if c == b.ord { dayNums.append(d) } } }
            else { var c = 0; for d in stride(from: dim, through: 1, by: -1) where weekday(utc(y, mo, d)) == b.day { c += 1; if c == -b.ord { dayNums.append(d) } } }
          }
        } else if let bm = rule.bymonthday {
          dayNums = bm.map { Int64($0 < 0 ? Int(dim) + 1 + $0 : $0) }.filter { $0 >= 1 && $0 <= dim }
        } else if s.d <= dim { dayNums = [s.d] }
        if rule.freq == "YEARLY" && rule.byday == nil && rule.bymonthday == nil {
          dayNums = ((mo % 12) + 12) % 12 == s.m0 ? [s.d] : []
        }
        for d in dayNums { push(utc(y, mo, d) + tod) }
        k += 1; n += 1
      }
    default:
      return [startWall]
    }
    out.sort()
    var res = out
    if let u = untilWall { res = res.filter { $0 <= u } }
    if let count = rule.count {
      // COUNT is from the series start: keep only the first `count` occurrences overall
      var all = rule; all.count = nil; all.until = nil
      let allowed = Set(expand(startWall, all, startWall, max(winEnd, startWall), nil).prefix(count))
      res = res.filter { allowed.contains($0) }
    }
    return res
  }

  static func durationMs(_ s: String) -> Int64 {
    var total: Int64 = 0, num: Int64 = 0, inTime = false
    for c in s {
      if let d = c.wholeNumberValue { num = num * 10 + Int64(d); continue }
      switch c {
      case "T": inTime = true
      case "W": total += num * 7 * day
      case "D": total += num * day
      case "H": total += num * 3_600_000
      case "M": if inTime { total += num * 60_000 }
      case "S": total += num * 1000
      default: break
      }
      num = 0
    }
    return total
  }

  /// Instances overlapping [fromMs, toMs] (UTC ms), sorted by start.
  public static func instances(_ text: String, from fromMs: Int64, to toMs: Int64) -> [CalendarEvent] {
    let (events, calTz) = parse(text)
    var overrides: [String: Set<Int64>] = [:]
    for e in events {
      if let rid = e.props["RECURRENCE-ID"], let d = parseDT(rid.value, rid.params, calTz) {
        overrides[e.props["UID"]?.value ?? "", default: []].insert(d.wall)
      }
    }
    var out: [CalendarEvent] = []
    for e in events {
      let P = e.props
      guard let dtstart = P["DTSTART"], let ds = parseDT(dtstart.value, dtstart.params, calTz), !ds.allDay else { continue }
      var dur: Int64 = 3_600_000
      if let dtend = P["DTEND"] {
        if let de = parseDT(dtend.value, dtend.params, calTz) { dur = wallToUTC(de.wall, de.tz) - wallToUTC(ds.wall, ds.tz) }
      } else if let d = P["DURATION"] { dur = durationMs(d.value) }

      var base = CalendarEvent()
      base.uid = P["UID"]?.value ?? ""
      base.title = unescape(P["SUMMARY"]?.value ?? "")
      base.location = unescape(P["LOCATION"]?.value ?? "")
      base.description = unescape(P["DESCRIPTION"]?.value ?? "")
      base.url = P["URL"]?.value ?? ""
      base.status = P["STATUS"]?.value ?? ""
      base.transp = P["TRANSP"]?.value ?? "OPAQUE"
      base.organizer = stripMailto(P["ORGANIZER"]?.value ?? "")
      base.attendees = e.attendees.map { .init(email: stripMailto($0.value), partstat: $0.params["PARTSTAT"] ?? "", cn: $0.params["CN"] ?? "") }
      base.recurring = P["RRULE"] != nil

      func add(_ startUtc: Int64, _ wall: Int64) {
        let end = startUtc + dur
        if end > fromMs && startUtc <= toMs { var i = base; i.start = startUtc; i.end = end; i.instance = wall; out.append(i) }
      }
      guard let rr = P["RRULE"] else { add(wallToUTC(ds.wall, ds.tz), ds.wall); continue }
      let rule = parseRule(rr.value)
      var untilWall: Int64?
      if let until = rule.until, let u = parseDT(until, [:], nil) {
        untilWall = u.allDay ? u.wall + day : (u.tz == nil && until.hasSuffix("Z") ? u.wall + tzOffset(ds.tz ?? "UTC", u.wall) : u.wall)
      }
      let skip = Set(e.exdates.map(\.wall)).union(overrides[base.uid] ?? [])
      func toWall(_ ms: Int64) -> Int64 { ms + (ds.tz.map { tzOffset($0, ms) } ?? 0) }
      for w in expand(ds.wall, rule, toWall(fromMs) - dur, toWall(toMs), untilWall) where !skip.contains(w) {
        add(wallToUTC(w, ds.tz), w)
      }
    }
    return out.sorted { $0.start < $1.start }
  }

  static func stripMailto(_ s: String) -> String {
    (s.lowercased().hasPrefix("mailto:") ? String(s.dropFirst(7)) : s).lowercased()
  }
}
