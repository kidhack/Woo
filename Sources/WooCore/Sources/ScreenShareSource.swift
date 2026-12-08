// Screen sharing: while something is watching the screen (a share in a call, a recording, someone viewing
// this Mac with Screen Sharing), the whole bar turns purple (a status). macOS has no public call for this.
// The window server's own "screen watcher present" flag (SkyLight's SLSIsScreenWatcherPresent, looked up at
// run time so Woo still runs if it goes away) answers without any permission, and doesn't say which app.
// The window list can't stand in: window names are hidden from apps without screen-recording permission.
import Foundation

public final class ScreenShareSource: AttentionSource {
  public let id = "screen", name = "Screen sharing"
  public let pollInterval: TimeInterval = 1
  public var config = Config.Screen()
  public private(set) var sharing = false
  /// Replaceable for tests; nil when this macOS doesn't offer the flag.
  public var lookup: (() -> Bool)? = ScreenShareSource.watcherPresent
  public var log: (String) -> Void = { _ in }

  public init() {}

  public func poll(now: Date) -> Bool {
    let next = config.enabled && (lookup?() ?? false)
    defer { sharing = next }
    if next != sharing { log("screen sharing: \(next ? "on" : "off")") }
    return next != sharing
  }

  public var status: RGB? { sharing ? config.color.rgb() : nil }

  public var summary: String {
    guard config.enabled else { return "Screen sharing: not watched" }
    guard lookup != nil else { return "Screen sharing: can't be detected on this macOS" }
    return sharing ? "Screen sharing: on" : "Screen sharing: off"
  }

  public static let watcherPresent: (() -> Bool)? = {
    typealias F = @convention(c) () -> Bool
    let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    for name in ["SLSIsScreenWatcherPresent", "CGSIsScreenWatcherPresent"] {
      if let p = dlsym(skyLight, name) ?? dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) {
        let f = unsafeBitCast(p, to: F.self)
        return { f() }
      }
    }
    return nil
  }()
}
