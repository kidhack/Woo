// An easter egg: click the logo in Settings and the bar spells "MADE BY KIDHACK" in Morse code, white on
// black (the keyboard's own effect doesn't show through), one letter at a time, centered: a dash is two LEDs, a dot one, with a dark LED between symbols.
// A letter has at most four symbols, so the widest (J, Q, Y: three dashes and a dot) fills the bar's ten
// LEDs exactly. A word break ("/") lights the middle four, a run no letter has. The bar goes dark for a
// moment before each letter.
import Foundation

public enum Morse {
  public static let message = "-- .- -.. . / -... -.-- / -.- .. -.. .... .- -.-. -.-"
  /// How long each letter (or word break) shows, and the dark moment before it.
  public static let letterSeconds = 0.7, gapSeconds = 0.25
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
    // each symbol's LEDs, with one dark LED between symbols
    var lit: [Bool] = []
    for (k, sym) in token.enumerated() {
      if k > 0 { lit.append(false) }
      lit += sym == "-" ? [true, true] : [true]
    }
    let start = max(0, (Lightbar.ledCount - lit.count) / 2)
    for (k, on) in lit.enumerated() where on && start + k < Lightbar.ledCount { px[start + k] = white }
    return px
  }
}
