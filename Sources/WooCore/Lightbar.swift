// Wooting 80HE+ light bar control over the 0xFF55 HID interface (macOS IOKit).
// Protocol ported from remy33/WootingLangBar (reverse engineered; unofficial). Uploads use Wootility's
// "set LED bar profile" output report (cmd 32) with save = 0: RAM only, flash untouched.
//
// Unlike node-hid, IOKit opens the interface shared (kIOHIDOptionsTypeNone), so Wootility and the
// Wooting Background Service keep working while Woo holds it open.
import Foundation
import IOKit.hid

public enum LightbarError: Error, CustomStringConvertible {
  case notFound, openFailed(IOReturn), writeFailed(IOReturn), noReply(UInt8), status(UInt8, UInt8), tooLarge(Int)
  public var description: String {
    switch self {
    case .notFound: return "no Wooting keyboard with a light bar control interface found"
    case .openFailed(let r): return "could not open the keyboard (IOReturn \(String(format: "0x%08x", r)))"
    case .writeFailed(let r): return "write to the keyboard failed (IOReturn \(String(format: "0x%08x", r)))"
    case .noReply(let c): return "no reply to command \(c)"
    case .status(let c, let s): return "command \(c) returned status \(String(format: "0x%02x", s))"
    case .tooLarge(let n): return "profile too large (\(n) bytes)"
    }
  }
}

public final class Lightbar {
  public static let vendorID = 0x31e3, controlPage = 0xff55, ledCount = 10
  public enum Cmd: UInt8 {
    case getProfile = 11, activateProfile = 23, setLedBar = 32, getLedBarProfile = 66, getGlobalLedBar = 67, getLedBarColors = 68, getRendered = 74
  }
  static let statusOK: UInt8 = 0x88
  private static let runLoopMode = "WooHID" as CFString
  /// A new manager for every look. A manager that isn't scheduled on a run loop never hears about keyboards
  /// arriving or leaving, so one kept from launch only ever lists what was plugged in at that moment: a
  /// keyboard attached later was never found, and one that had left was still listed (and failed to open).
  private static func makeManager() -> IOHIDManager {
    let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    IOHIDManagerSetDeviceMatching(m, [kIOHIDVendorIDKey: vendorID] as CFDictionary)
    return m
  }

  public let product: String
  public var log: (String) -> Void = { _ in }
  private let device: IOHIDDevice
  private let manager: IOHIDManager?   // the manager that listed `device`, kept for as long as the device is in use
  private let inputBuffer: UnsafeMutablePointer<UInt8>
  private let inputSize: Int
  private var pending: [[UInt8]] = []
  private var featureID: UInt8?   // 0 on macOS for the 80HE+, probed on the first command
  private var opened = false, closed = false

  /// Whether a device exposes the control collection (usage page 0xFF55, usage 1).
  private static func isControl(_ d: IOHIDDevice) -> Bool {
    func int(_ k: String) -> Int? { IOHIDDeviceGetProperty(d, k as CFString) as? Int }
    if int(kIOHIDPrimaryUsagePageKey) == controlPage && int(kIOHIDPrimaryUsageKey) == 1 { return true }
    let pairs = IOHIDDeviceGetProperty(d, kIOHIDDeviceUsagePairsKey as CFString) as? [[String: Any]] ?? []
    return pairs.contains { ($0[kIOHIDDeviceUsagePageKey] as? Int) == controlPage && ($0[kIOHIDDeviceUsageKey] as? Int) == 1 }
  }

  public static func open() throws -> Lightbar {
    let manager = makeManager()
    guard let set = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>,
          let dev = set.first(where: isControl) else { throw LightbarError.notFound }
    return try Lightbar(device: dev, manager: manager)
  }

  /// `openDevice` is IOKit's open; the tests pass one that fails.
  init(device: IOHIDDevice, manager: IOHIDManager? = nil,
       openDevice: (IOHIDDevice) -> IOReturn = { IOHIDDeviceOpen($0, IOOptionBits(kIOHIDOptionsTypeNone)) }) throws {
    self.device = device
    self.manager = manager
    product = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? "Wooting"
    inputSize = max(64, IOHIDDeviceGetProperty(device, kIOHIDMaxInputReportSizeKey as CFString) as? Int ?? 64)
    inputBuffer = .allocate(capacity: inputSize)
    let r = openDevice(device)
    // Every stored property is set by now, so Swift runs deinit when this throws, and close() frees the
    // buffer. Freeing it here as well was a double free, which crashed Woo whenever the keyboard was
    // listed but not ready to open (as it is for a moment after a wake).
    guard r == kIOReturnSuccess else { throw LightbarError.openFailed(r) }
    opened = true
    let ctx = Unmanaged.passUnretained(self).toOpaque()
    IOHIDDeviceRegisterInputReportCallback(device, inputBuffer, inputSize, { ctx, _, _, _, _, report, length in
      guard let ctx else { return }
      let me = Unmanaged<Lightbar>.fromOpaque(ctx).takeUnretainedValue()
      me.pending.append(Array(UnsafeBufferPointer(start: report, count: length)))
    }, ctx)
    // Input reports are only delivered while Woo spins the run loop in its own mode (inside command()),
    // so replies never interleave with the app's other work.
    IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), Self.runLoopMode)
  }

  public func close() {
    guard !closed else { return }
    closed = true
    if opened {   // a device that never opened has no callback, run loop source or open to undo
      IOHIDDeviceRegisterInputReportCallback(device, inputBuffer, inputSize, nil, nil)
      IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetCurrent(), Self.runLoopMode)
      IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
    }
    inputBuffer.deallocate()
  }
  deinit { close() }

  private func spin(_ seconds: Double) { _ = CFRunLoopRunInMode(CFRunLoopMode(Self.runLoopMode), seconds, true) }

  /// Feature command [D1 DA cmd b4..b7]; the reply arrives as an input report [D1 DA cmd status lenLo lenHi body],
  /// sometimes prefixed with the report id byte.
  public func command(_ cmd: Cmd, _ b4: UInt8 = 0, _ b5: UInt8 = 0, _ b6: UInt8 = 0, _ b7: UInt8 = 0) throws -> (status: UInt8, body: [UInt8]) {
    try command(raw: cmd.rawValue, b4, b5, b6, b7)
  }

  /// A feature command by number, for commands outside `Cmd` (the RGB SDK's, used by `Woo --probe`).
  public func command(raw cmd: UInt8, _ b4: UInt8 = 0, _ b5: UInt8 = 0, _ b6: UInt8 = 0, _ b7: UInt8 = 0) throws -> (status: UInt8, body: [UInt8]) {
    spin(0); pending.removeAll()
    let ids: [UInt8] = featureID.map { [$0] } ?? [0, 1]
    var lastError: IOReturn = kIOReturnSuccess
    for id in ids {
      // report id 0 = unnumbered: the id byte is not sent (hidapi does the same)
      var bytes: [UInt8] = [0xd1, 0xda, cmd, b4, b5, b6, b7]
      if id != 0 { bytes.insert(id, at: 0) }
      let r = IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, CFIndex(id), bytes, bytes.count)
      if r != kIOReturnSuccess { lastError = r; log("feature id \(id): IOReturn \(String(format: "0x%08x", r))"); continue }
      let deadline = Date().addingTimeInterval(0.8)
      while Date() < deadline {
        if pending.isEmpty { spin(0.05) }
        while !pending.isEmpty {
          let rep = pending.removeFirst()
          let off = rep.count > 2 && rep[0] == 0xd1 && rep[1] == 0xda ? 0 : (rep.count > 3 && rep[1] == 0xd1 && rep[2] == 0xda ? 1 : -1)
          guard off >= 0, rep.count >= off + 6, rep[off + 2] == cmd else { continue }
          featureID = id
          let status = rep[off + 3], n = Int(rep[off + 4]) | Int(rep[off + 5]) << 8
          let body = Array(rep[(off + 6)..<min(rep.count, off + 6 + n)])
          return (status, body)
        }
      }
    }
    if lastError != kIOReturnSuccess && featureID == nil { throw LightbarError.writeFailed(lastError) }
    throw LightbarError.noReply(cmd)
  }

  public func body(_ cmd: Cmd, _ b4: UInt8 = 0, _ b5: UInt8 = 0, _ b6: UInt8 = 0, _ b7: UInt8 = 0) throws -> [UInt8] {
    let r = try command(cmd, b4, b5, b6, b7)
    guard r.status == Self.statusOK else { throw LightbarError.status(cmd.rawValue, r.status) }
    return r.body
  }

  /// Output report [id, D1, DA, cmd, options(bit0 save | slot << 1), lenLo, lenHi, body], padded to the report size
  /// that fits: ids 1...6 for 32, 62, 254, 510, 1022, 2046 bytes.
  public static func frame(cmd: Cmd, slot: Int, save: Bool, body: [UInt8]) throws -> (id: UInt8, bytes: [UInt8]) {
    let options = UInt8(save ? 1 : 0) | UInt8((slot & 31) << 1)
    let payload: [UInt8] = [0xd1, 0xda, cmd.rawValue, options, UInt8(body.count & 255), UInt8(body.count >> 8)] + body
    let n = payload.count
    let sizes: [(UInt8, Int)] = [(1, 32), (2, 62), (3, 254), (4, 510), (5, 1022), (6, 2046)]
    guard let (id, size) = sizes.first(where: { n <= $0.1 }) else { throw LightbarError.tooLarge(n) }
    var buf = [UInt8](repeating: 0, count: size + 1)
    buf[0] = id
    for (i, b) in payload.enumerated() { buf[i + 1] = b }
    return (id, buf)
  }

  /// A raw output report (report id first), for `Woo --probe`.
  public func sendReport(_ bytes: [UInt8]) throws {
    let r = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(bytes[0]), bytes, bytes.count)
    guard r == kIOReturnSuccess else { throw LightbarError.writeFailed(r) }
  }

  public func sendProfile(slot: Int, body: [UInt8]) throws {
    let (id, buf) = try Self.frame(cmd: .setLedBar, slot: slot, save: false, body: body)
    let r = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(id), buf, buf.count)
    guard r == kIOReturnSuccess else { throw LightbarError.writeFailed(r) }
  }

  // ----- reads -----
  public func activeSlot() throws -> Int {
    let b = try body(.getProfile)
    guard let s = b.first else { throw LightbarError.noReply(Cmd.getProfile.rawValue) }
    return Int(s)
  }
  /// Rendered LED colors, RGB565; the last ten words are the light bar, top to bottom.
  public func rendered() throws -> [UInt16] {
    let b = try body(.getRendered)
    return stride(from: 0, to: b.count - 1, by: 2).map { UInt16(b[$0]) | UInt16(b[$0 + 1]) << 8 }
  }
  public func renderedBar() throws -> [RGB] { try rendered().suffix(Self.ledCount).map { RGB(rgb565: $0) } }

  // ----- writes (RAM only) -----
  /// Upload a LEDBarProfile. Always pass a brightness: the firmware keeps the last one it was given.
  public func upload(slot: Int, layers: [[UInt8]], inheritGlobal: Bool, brightness: Int) throws {
    try sendProfile(slot: slot, body: ledBarProfile(layers: layers, inheritGlobal: inheritGlobal, brightness: brightness))
  }
  // ----- the keys (Wooting's RGB SDK protocol, from WootingKb/wooting-rgb-sdk) -----
  // Feature 33 = color init, feature 32 = reset all (the keys go back to the keyboard's own effect; the light
  // bar profile is untouched), output report 5 = [D1 DA 11] + a 6 x 21 grid of RGB565 words, row by row.
  // The readback (`rendered`) lists the 80HE's keys as a 6 x 17 grid, row by row, then the bar.
  public static let keyRows = 6, keyColumns = 17

  /// The report that shows the keys of readback `words` at `factor` of their brightness; nil when the
  /// readback isn't laid out like an 80HE's.
  public static func dimmedKeysReport(_ words: [UInt16], factor: Double) -> [UInt8]? {
    guard words.count == keyRows * keyColumns + ledCount else { return nil }
    var grid = [UInt16](repeating: 0, count: keyRows * 21)
    for (i, w) in words.prefix(keyRows * keyColumns).enumerated() {
      let c = RGB(rgb565: w), f = max(0, min(1, factor))
      let r = UInt16(Double(c.r) * f), g = UInt16(Double(c.g) * f), b = UInt16(Double(c.b) * f)
      grid[(i / keyColumns) * 21 + i % keyColumns] = (r & 0xf8) << 8 | (g & 0xfc) << 3 | (b & 0xf8) >> 3
    }
    let report: [UInt8] = [5, 0xd1, 0xda, 11] + grid.flatMap { [UInt8($0 & 0xff), UInt8($0 >> 8)] }
    return report + [UInt8](repeating: 0, count: 2047 - report.count)
  }

  public struct KeysUnsupported: Error, CustomStringConvertible {
    public var description: String { "this keyboard's keys can't be dimmed (unexpected layout)" }
  }

  /// Hold the keys still at `factor` of what they show now. The keyboard's moving effect stops until `restoreKeys`.
  public func dimKeys(_ factor: Double) throws {
    guard let report = Self.dimmedKeysReport(try rendered(), factor: factor) else { throw KeysUnsupported() }
    _ = try command(raw: 33)
    try sendReport(report)
  }
  /// Give the keys back to the keyboard's own effect.
  public func restoreKeys() throws { _ = try command(raw: 32) }

  /// Back to the keyboard's own bar: no layers, inherit the global effect, full brightness.
  public func reset(slot: Int) throws { try upload(slot: slot, layers: [], inheritGlobal: true, brightness: 255) }
  /// Re-activate a saved profile: the keyboard reloads it from its own memory, light bar layers and brightness
  /// included (what switching profiles on the keyboard does).
  public func activate(slot: Int) throws { _ = try body(.activateProfile, UInt8(slot)) }
}
