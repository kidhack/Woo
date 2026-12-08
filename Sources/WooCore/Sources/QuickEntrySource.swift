// The Claude quick-entry panel (the global shortcut): while it is on screen the whole bar turns orange
// (a status). The panel is a screen-sized Claude window at a floating layer (1000), which the window list
// shows without any permission.
import CoreGraphics
import Foundation

public final class QuickEntrySource: AttentionSource {
  public let id = "quickEntry", name = "Quick entry"
  public let pollInterval: TimeInterval = 0.5
  public var config = Config.QuickEntry()
  public private(set) var open = false

  public init() {}

  public static func panelOpen(app: String, layers: ClosedRange<Int>) -> Bool {
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return false }
    return list.contains { w in
      (w[kCGWindowOwnerName as String] as? String) == app && layers.contains(w[kCGWindowLayer as String] as? Int ?? -1)
    }
  }

  public func poll(now: Date) -> Bool {
    let lo = min(config.minLayer, config.maxLayer), hi = max(config.minLayer, config.maxLayer)
    let next = config.enabled && Self.panelOpen(app: config.app, layers: lo...hi)
    defer { open = next }
    return next != open
  }

  public var status: RGB? { open ? config.color.rgb() : nil }

  public var summary: String { open ? "Quick entry: open" : "Quick entry: closed" }
}
