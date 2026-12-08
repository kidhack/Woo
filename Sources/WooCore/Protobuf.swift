// Minimal protobuf wire format: enough to build a LEDBarProfile and read the keyboard's replies.

public enum PB {
  public static func raw(_ value: UInt64) -> [UInt8] {
    var v = value, out: [UInt8] = []
    repeat {
      let b = UInt8(v & 0x7f); v >>= 7
      out.append(v != 0 ? b | 0x80 : b)
    } while v != 0
    return out
  }
  public static func varint(_ field: Int, _ value: UInt64) -> [UInt8] { [UInt8(field << 3)] + raw(value) }
  public static func len(_ field: Int, _ bytes: [UInt8]) -> [UInt8] { [UInt8((field << 3) | 2)] + raw(UInt64(bytes.count)) + bytes }

  public struct Field: Equatable {
    public let field: Int, wire: Int
    public let value: UInt64?
    public let bytes: [UInt8]?
  }

  public static func fields(_ m: [UInt8]) -> [Field] {
    var i = 0, out: [Field] = []
    func rv() -> UInt64 {
      var v: UInt64 = 0, s: UInt64 = 0
      while i < m.count {
        let b = m[i]; i += 1
        if s < 64 { v |= UInt64(b & 0x7f) << s }
        if b & 0x80 == 0 { break }
        s += 7
      }
      return v
    }
    while i < m.count {
      let tag = rv(), f = Int(tag >> 3), w = Int(tag & 7)
      switch w {
      case 0: out.append(Field(field: f, wire: 0, value: rv(), bytes: nil))
      case 2:
        let n = min(Int(rv()), m.count - i)
        out.append(Field(field: f, wire: 2, value: nil, bytes: Array(m[i..<i + n]))); i += n
      case 1: i += 8; out.append(Field(field: f, wire: 1, value: nil, bytes: nil))
      case 5:
        guard i + 4 <= m.count else { return out }
        let v = UInt64(m[i]) | UInt64(m[i + 1]) << 8 | UInt64(m[i + 2]) << 16 | UInt64(m[i + 3]) << 24
        out.append(Field(field: f, wire: 5, value: v, bytes: nil)); i += 4
      default: return out
      }
    }
    return out
  }
}

public struct RGB: Hashable, Codable, CustomStringConvertible {
  public var r: UInt8, g: UInt8, b: UInt8
  public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) { self.r = r; self.g = g; self.b = b }
  /// "ff6a00" or "#ff6a00"; nil when it does not parse.
  public init?(hex: String) {
    var s = hex.trimmingCharacters(in: .whitespaces)
    if s.hasPrefix("#") { s.removeFirst() }
    guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
    self.init(UInt8(v >> 16 & 255), UInt8(v >> 8 & 255), UInt8(v & 255))
  }
  public var hex: String { String(format: "%02x%02x%02x", r, g, b) }
  public var description: String { "#" + hex }
  public static let black = RGB(0, 0, 0)
  /// RGB565 word as the keyboard reports rendered LEDs.
  public init(rgb565 v: UInt16) {
    let r = UInt8((v & 0xf800) >> 8), g = UInt8((v & 0x7e0) >> 3), b = UInt8((v & 0x1f) << 3)
    self.init(r == 0 ? 0 : r + 7, g == 0 ? 0 : g + 3, b == 0 ? 0 : b + 7)
  }
}

import Foundation

/// LEDBarEffectLayer.solid { color = 0xFFRRGGBB, lightbar = LightbarCanvas { start, end } }.
/// LEDs run 0 (top) to 9 (bottom); start and end are inclusive. The firmware ignores alpha.
public func solidLayer(_ c: RGB, _ start: Int, _ end: Int) -> [UInt8] {
  let argb = UInt64(0xff00_0000) | UInt64(c.r) << 16 | UInt64(c.g) << 8 | UInt64(c.b)
  let canvas = PB.varint(1, UInt64(start)) + PB.varint(2, UInt64(end))
  return PB.len(6, PB.varint(1, argb) + PB.len(2, canvas))
}

/// LEDBarProfile { enabled = 1, layers (bottom first), inheritGlobal, brightness }.
public func ledBarProfile(layers: [[UInt8]], inheritGlobal: Bool, brightness: Int?) -> [UInt8] {
  var p = PB.varint(1, 1)
  for l in layers { p += PB.len(2, l) }
  p += PB.varint(3, inheritGlobal ? 1 : 0)
  if let b = brightness { p += PB.varint(4, UInt64(max(0, min(255, b)))) }
  return p
}
