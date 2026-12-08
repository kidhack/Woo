import Foundation

/// Something that can ask for LEDs. Lane sources return a `lane`; overlay sources paint over the
/// composed bar in `overlay`. A source can be both.
public protocol AttentionSource: AnyObject {
  /// Stable identifier, also the lane id.
  var id: String { get }
  var name: String { get }
  /// Seconds between polls.
  var pollInterval: TimeInterval { get }
  /// Look again at the world. Return true when what the source shows changed.
  func poll(now: Date) -> Bool
  /// LEDs wanted, most important first (nil or empty: none).
  var lane: Lane? { get }
  /// Something happening right now (microphone on, quick entry open): takes over the whole bar.
  var status: RGB? { get }
  /// Paint over the bar after the lanes are laid out. `allocation` is LEDs per lane id.
  func overlay(_ px: inout Pixels, allocation: [String: Int], now: Date)
  /// True while the source needs frequent re-renders (a pulse).
  func animating(now: Date) -> Bool
  /// One line for the menu.
  var summary: String { get }
  /// One line for the log: like `summary`, but never a session or meeting title.
  var logLine: String { get }
}

public extension AttentionSource {
  var lane: Lane? { nil }
  var status: RGB? { nil }
  func overlay(_ px: inout Pixels, allocation: [String: Int], now: Date) {}
  func animating(now: Date) -> Bool { false }
  var logLine: String { summary }
}

/// Run a command and return its standard output (nil on failure or timeout).
public func runCommand(_ path: String, _ args: [String], timeout: TimeInterval = 1.5) -> String? {
  let p = Process()
  p.executableURL = URL(fileURLWithPath: path)
  p.arguments = args
  let out = Pipe()
  p.standardOutput = out
  p.standardError = FileHandle.nullDevice
  do { try p.run() } catch { return nil }
  let deadline = Date().addingTimeInterval(timeout)
  let data = out.fileHandleForReading.readDataToEndOfFile()
  while p.isRunning && Date() < deadline { usleep(2000) }
  if p.isRunning { p.terminate(); return nil }
  return String(data: data, encoding: .utf8)
}
