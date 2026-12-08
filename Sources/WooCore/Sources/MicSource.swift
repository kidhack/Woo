// The microphone: while any app has audio input running (what puts the orange dot in the menu bar), the
// whole bar turns yellow. CoreAudio reports this per process (macOS 14) without any permission;
// Woo only learns that an app has the microphone open, never what it hears.
import CoreAudio
import Darwin
import Foundation

public final class MicSource: AttentionSource {
  public let id = "mic", name = "Microphone"
  public let pollInterval: TimeInterval = 0.5
  public var config = Config.Mic()
  /// Apps with audio input running, by name.
  public private(set) var apps: [String] = []
  public var inUse: Bool { !apps.isEmpty }
  /// Replaceable for tests.
  public var lookup: () -> [String] = MicSource.appsUsingInput
  public var watch = true

  private var watcher: MicWatcher?
  private var dirty = true
  private var lastCheck = Date.distantPast

  public init() {}

  public func poll(now: Date) -> Bool {
    guard config.enabled else {
      watcher = nil; dirty = true
      defer { apps = [] }
      return inUse
    }
    if watch && watcher == nil { watcher = MicWatcher { [weak self] in self?.dirty = true } }
    // CoreAudio says when something changes; look anyway every few seconds in case a change went unannounced
    guard dirty || now.timeIntervalSince(lastCheck) >= 5 else { return false }
    dirty = false; lastCheck = now
    let next = lookup()
    defer { apps = next }
    return next != apps
  }

  /// Status: the whole bar while an app has the microphone open.
  public var status: RGB? { inUse ? config.color.rgb() : nil }

  public var summary: String {
    guard config.enabled else { return "Microphone: not watched" }
    return inUse ? "Microphone: in use by \(apps.joined(separator: ", "))" : "Microphone: not in use"
  }

  // ---------- CoreAudio ----------
  /// Names of the apps whose audio input is running, sorted, without duplicates.
  public static func appsUsingInput() -> [String] {
    var names = Set<String>()
    for p in processObjects() where (uint32(p, kAudioProcessPropertyIsRunningInput) ?? 0) != 0 {
      let pid = pid_t(bitPattern: uint32(p, kAudioProcessPropertyPID) ?? 0)
      names.insert(appName(path: executablePath(pid), bundleID: string(p, kAudioProcessPropertyBundleID), pid: pid))
    }
    return names.sorted()
  }

  /// The app a process belongs to: the outermost .app in its path, so a helper counts as its app
  /// ("/Applications/Google Chrome.app/…/Google Chrome Helper.app/…" is Google Chrome).
  public static func appName(path: String?, bundleID: String?, pid: pid_t) -> String {
    if let path, let r = path.range(of: ".app/") {
      return ((String(path[..<r.lowerBound]) as NSString).lastPathComponent)
    }
    if bundleID == "com.apple.WebKit.GPU" { return "a web page" }   // shared by Safari and every app's web views
    if let path, !path.isEmpty { return (path as NSString).lastPathComponent }
    if let bundleID, !bundleID.isEmpty { return bundleID }
    return "process \(pid)"
  }

  static func executablePath(_ pid: pid_t) -> String? {
    guard pid > 0 else { return nil }
    var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    return proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : nil
  }

  static func processObjects() -> [AudioObjectID] {
    var a = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
    let system = AudioObjectID(kAudioObjectSystemObject)
    guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr else { return [] }
    return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
  }

  static func uint32(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
    var a = address(selector), v: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
    return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr ? v : nil
  }

  static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var a = address(selector), v: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr else { return nil }
    return v?.takeRetainedValue() as String?
  }

  static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
  }
}

/// Calls `changed` on the main queue when an audio process comes or goes, or starts or stops input.
final class MicWatcher {
  private let changed: () -> Void
  private var block: AudioObjectPropertyListenerBlock!
  private var watched = Set<AudioObjectID>()
  private let system = AudioObjectID(kAudioObjectSystemObject)

  init(_ changed: @escaping () -> Void) {
    self.changed = changed
    block = { [weak self] _, _ in self?.refresh(); self?.changed() }
    var a = MicSource.address(kAudioHardwarePropertyProcessObjectList)
    AudioObjectAddPropertyListenerBlock(system, &a, .main, block)
    refresh()
  }

  private func refresh() {
    let now = Set(MicSource.processObjects())
    var a = MicSource.address(kAudioProcessPropertyIsRunningInput)
    for id in now.subtracting(watched) { AudioObjectAddPropertyListenerBlock(id, &a, .main, block) }
    for id in watched.subtracting(now) { AudioObjectRemovePropertyListenerBlock(id, &a, .main, block) }   // usually gone already
    watched = now
  }

  deinit {
    var a = MicSource.address(kAudioProcessPropertyIsRunningInput)
    for id in watched { AudioObjectRemovePropertyListenerBlock(id, &a, .main, block) }
    var l = MicSource.address(kAudioHardwarePropertyProcessObjectList)
    AudioObjectRemovePropertyListenerBlock(system, &l, .main, block)
  }
}
