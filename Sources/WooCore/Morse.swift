// An easter egg: click the logo in Settings and the bar spells "MADE BY KIDHACK" in Morse code, one
// letter at a time across the middle eight LEDs. Every letter has at most four symbols, so the eight
// LEDs are four two-LED slots: a dash lights both LEDs of its slot, a dot the left one. Each slot has its
// own color, so two dashes side by side still read as two. A word break ("/") lights the middle four in
// white. The bar goes dark for a moment before each letter.
import Foundation

public enum Morse {
  public static let message = "-- .- -.. . / -... -.-- / -.- .. -.. .... .- -.-. -.-"
  /// How long each letter (or word break) shows, and the dark moment before it.
  public static let letterSeconds = 0.7, gapSeconds = 0.25
  /// One color per symbol slot, left to right: red, amber, green, blue.
  static let slotColors = [RGB(255, 40, 40), RGB(255, 170, 0), RGB(40, 210, 90), RGB(40, 120, 255)]
  static let white = RGB(255, 255, 255)

  /// Letters ("--", ".-") and word breaks ("/").
  public static let tokens = message.split(separator: " ").map(String.init)
  /// The whole message, ending with one more dark moment.
  public static var duration: TimeInterval { Double(tokens.count) * (gapSeconds + letterSeconds) + gapSeconds }

  /// The bar `elapsed` seconds after the click; nil once the message is over.
  public static func frame(_ elapsed: TimeInterval) -> Pixels? {
    guard elapsed >= 0, elapsed < duration else { return nil }
    let step = gapSeconds + letterSeconds, i = Int(elapsed / step)
    guard i < tokens.count, elapsed - Double(i) * step >= gapSeconds else { return Pixels(repeating: nil, count: Lightbar.ledCount) }
    return pixels(for: tokens[i])
  }

  /// One letter or word break on the bar.
  public static func pixels(for token: String) -> Pixels {
    var px = Pixels(repeating: nil, count: Lightbar.ledCount)
    if token == "/" { for i in 3...6 { px[i] = white }; return px }
    let symbols = Array(token.prefix(slotColors.count))
    var at = 5 - symbols.count   // centered on the middle eight (LEDs 1 to 8), two LEDs per symbol
    for (k, s) in symbols.enumerated() {
      px[at] = slotColors[k]
      if s == "-" { px[at + 1] = slotColors[k] }
      at += 2
    }
    return px
  }
}
