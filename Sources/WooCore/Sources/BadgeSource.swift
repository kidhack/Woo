// An app's Dock badge, read with `lsappinfo` (no permission needed): a number lights that many LEDs from
// the app's side of the bar; anything else (Slack's dot for unread channels without mentions, a "!")
// lights one dim LED. Apps that aren't running are skipped without starting a process.
import AppKit
import Foundation

public final class BadgeSource: AttentionSource {
  public var id: String { app.id }
  public var name: String { app.name }
  public let pollInterval: TimeInterval = 2
  public var app: Config.App
  /// nil: no badge (or the app isn't running). "" also means none.
  public private(set) var badge: String?
  /// Replaceable for tests.
  public var readBadge: (String) -> String? = BadgeSource.dockBadge

  public init(app: Config.App) { self.app = app }

  public static func dockBadge(_ bundleID: String) -> String? {
    guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else { return nil }
    // macOS 27 answers `-only StatusLabel` with a summary of the app that has no badge in it, unless
    // `-long` is given: then it prints the app's LSASN line, and a StatusLabel line when there's a badge.
    // Earlier versions printed the StatusLabel line without `-long`. Ask with it, and ask the earlier way
    // if the answer has neither line.
    let long = runCommand("/usr/bin/lsappinfo", ["info", "-only", "StatusLabel", "-long", bundleID]) ?? ""
    if answersStatusLabel(long) { return parseBadge(long) }
    return runCommand("/usr/bin/lsappinfo", ["info", "-only", "StatusLabel", bundleID]).flatMap(parseBadge)
  }

  /// Whether `lsappinfo` printed the keys it was asked for, and not a summary of the app or nothing.
  public static func answersStatusLabel(_ lsappinfo: String) -> Bool {
    lsappinfo.contains("\"LSASN\"=") || lsappinfo.contains("\"StatusLabel\"=")
  }

  public static func parseBadge(_ lsappinfo: String) -> String? {
    guard let r = lsappinfo.range(of: "\"label\"=\"") else { return nil }
    let rest = lsappinfo[r.upperBound...]
    guard let end = rest.firstIndex(of: "\"") else { return nil }
    return String(rest[..<end])
  }

  public enum Count: Equatable { case none, dot, number(Int) }
  public static func count(_ badge: String?) -> Count {
    guard let b = badge, !b.isEmpty else { return .none }
    if let n = Int(b.trimmingCharacters(in: .whitespaces).filter(\.isNumber)), n > 0 { return .number(n) }
    return .dot
  }
  public var count: Count { Self.count(badge) }

  public func poll(now: Date) -> Bool {
    let next = app.enabled ? readBadge(app.id) : nil
    defer { badge = next }
    return next != badge
  }

  public var lane: Lane? {
    switch count {
    case .none: return nil
    case .dot: return app.showDot ? Lane(id: id, side: app.side, colors: [app.dot]) : nil
    case .number(let n): return Lane(id: id, side: app.side, colors: Array(repeating: app.color.rgb(), count: app.mirrorCount ? n : 1))
    }
  }

  public var summary: String { "\(name): " + current.lowercased() }

  /// What the badge says now, for Settings ("3 unread").
  public var current: String {
    if !app.enabled { return "Off" }
    switch count {
    case .none: return "Nothing unread"
    case .dot: return "Unread, no number"
    case .number(let n): return "\(n) unread"
    }
  }
}
