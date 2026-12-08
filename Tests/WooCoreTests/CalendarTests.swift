import Foundation
import Testing
@testable import WooCore

// Expected values were checked against ics.js on the same file (identical output, 917 instances).
func tricky() throws -> String {
  let url = try #require(Bundle.module.url(forResource: "Fixtures/tricky", withExtension: "ics"))
  return try String(contentsOf: url, encoding: .utf8)
}
func ms(_ iso: String) -> Int64 { Int64(ISO8601DateFormatter().date(from: iso)!.timeIntervalSince1970 * 1000) }

@Test func recurrenceExceptionsAndOverrides() throws {
  let all = ICS.instances(try tricky(), from: ms("2026-12-06T00:00:00Z"), to: ms("2026-12-10T00:00:00Z"))
  let standups = all.filter { $0.uid == "weekly-dst" }
  // Monday Dec 7 is an EXDATE; Wednesday Dec 9 was moved to 11:30 Pacific
  #expect(standups.map(\.start) == [ms("2026-12-09T19:30:00Z")])
  #expect(standups.first?.title == "Standup (moved)")
  #expect(!all.contains { $0.uid == "allday" })
}

@Test func countAndDST() throws {
  let all = ICS.instances(try tricky(), from: ms("2026-10-01T00:00:00Z"), to: ms("2026-12-31T00:00:00Z"))
  #expect(all.filter { $0.uid == "daily-count" }.count == 8)
  // 10:00 Pacific is 17:00Z before the DST change on Nov 1 and 18:00Z after it
  let standup = all.filter { $0.uid == "weekly-dst" }
  #expect(standup.first?.start == ms("2026-10-05T17:00:00Z"))
  #expect(standup.contains { $0.start == ms("2026-11-02T18:00:00Z") })
  #expect(all.first { $0.uid == "monthly-2nd-tue" && $0.start >= ms("2026-11-01T00:00:00Z") }?.start == ms("2026-11-10T17:00:00Z"))
}

@Test func meetingFilters() throws {
  var cfg = Config.Meeting()
  cfg.myEmail = "someone@example.com"
  let now = Date(timeIntervalSince1970: Double(ms("2026-12-07T12:00:00Z")) / 1000)
  let m = try MeetingSource.meetings(in: try tricky(), now: now, config: cfg)
  // zoom-only: the monthly review (zoom.us in the description). The only standup in the week is the moved
  // one, and that override event carries no Zoom link of its own.
  #expect(Set(m.map(\.uid)) == ["monthly-2nd-tue"])
  #expect(m.contains { $0.uid == "monthly-2nd-tue" })
  cfg.zoomOnly = false
  let all = try MeetingSource.meetings(in: try tricky(), now: now, config: cfg)
  #expect(!all.contains { $0.uid == "single" })     // cancelled
  #expect(!all.contains { $0.uid == "biweekly" })   // declined by myEmail (CN contains a colon)
  #expect(throws: MeetingSource.FeedError.self) { try MeetingSource.meetings(in: "<html>sign in</html>", now: now, config: cfg) }
}

@Test func meetingDueWindow() throws {
  let src = MeetingSource()
  src.feedURL = "x"
  let t0 = Date(timeIntervalSince1970: Double(ms("2026-12-08T17:00:00Z")) / 1000)   // monthly review starts
  src.setEventsForTesting(try MeetingSource.meetings(in: try tricky(), now: t0, config: src.config))
  #expect(src.due(now: t0.addingTimeInterval(-120)) == nil)                 // 2 min before: not yet (lead 1 min)
  #expect(src.due(now: t0.addingTimeInterval(-30))?.uid == "monthly-2nd-tue")
  #expect(src.due(now: t0.addingTimeInterval(9 * 60))?.uid == "monthly-2nd-tue")
  #expect(src.due(now: t0.addingTimeInterval(11 * 60)) == nil)              // gave up after 10 min
  src.snooze(now: t0)
  #expect(src.due(now: t0.addingTimeInterval(60)) == nil)                   // snoozed until it ends
  var px = Pixels(repeating: nil, count: 10)
  src.unsnooze()
  src.overlay(&px, allocation: [:], now: t0)
  #expect(px.allSatisfy { $0 == RGB(255, 255, 255) || $0 == RGB(48, 48, 48) })
}
