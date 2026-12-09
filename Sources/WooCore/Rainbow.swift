// The short rainbow on launch and quit: it grows out from the middle of the bar on a black background
// on launch, and shrinks back into the middle on quit. The keyboard takes at most four solid color runs
// per upload (no gradients), so each frame is two bands mirrored around the middle: an inner band and an
// outer ring, three runs, with their hues turning as it grows.
import Foundation

public enum Rainbow {
  /// How long the launch and quit animations take.
  public static let duration: TimeInterval = 0.15

  /// The bar at `progress` (0: dark, 1: fully lit). Launch plays 0 → 1, quit plays 1 → 0.
  public static func frame(_ progress: Double, ledCount: Int = Lightbar.ledCount) -> Pixels {
    let p = max(0, min(1, progress))
    let half = Double(ledCount) / 2
    let radius = p * half                    // lit LEDs are closer than this to the middle
    let inner = hue(p * 360 + 120), outer = hue(p * 360)
    return (0..<ledCount).map { i in
      // distance from the middle, in LEDs: 0 for the two middle ones (the middle one on an odd bar)
      let d = abs(Double(i) + 0.5 - half) - 0.5
      guard p > 0, d < radius else { return nil }
      return d < radius / 2 ? inner : outer
    }
  }

  /// A fully saturated color at `degrees` around the color wheel (0 red, 120 green, 240 blue).
  static func hue(_ degrees: Double) -> RGB {
    let h = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 60
    let x = 1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)
    let (r, g, b): (Double, Double, Double)
    switch Int(h) {
    case 0: (r, g, b) = (1, x, 0)
    case 1: (r, g, b) = (x, 1, 0)
    case 2: (r, g, b) = (0, 1, x)
    case 3: (r, g, b) = (0, x, 1)
    case 4: (r, g, b) = (x, 0, 1)
    default: (r, g, b) = (1, 0, x)
    }
    func c(_ v: Double) -> UInt8 { UInt8((v * 255).rounded()) }
    return RGB(c(r), c(g), c(b))
  }
}
