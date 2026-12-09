// The rainbow on launch and quit. On launch it grows out from the middle of the bar on a black
// background with its colors flowing outward; on quit it flows inward and shrinks into the middle.
//
// The keyboard takes at most four solid layers per upload, but they stack (later ones on top; checked
// with `Woo --probe nested`), so four nested layers make four rings mirrored around the middle: the
// middle four LEDs, then one LED each side, three times. Each ring is a small step around the color wheel
// from the next, so the bar reads as a gradient, and the hues turn over time, so the colors flow through
// the rings.
import Foundation

public enum Rainbow {
  /// How long the launch and quit animations take.
  public static let duration: TimeInterval = 1.2
  /// The keyboard shows an upload about 15 ms later (`Woo --probe nested`); faster frames are never seen.
  public static let frameInterval: TimeInterval = 1.0 / 60
  /// Degrees around the color wheel from one ring to the next (small, so neighboring rings blend into a
  /// gradient rather than stripes), and how far the colors turn in one animation.
  static let ringStep = 25.0, turn = 540.0

  public struct Frame: Equatable {
    /// what the bar shows
    public var pixels: Pixels
    /// nested solid layers, outermost (bottom) first: at most four
    public var layers: [[UInt8]]
  }

  /// The rings, as (nearest, farthest) distance from the middle in LEDs: 0 is the middle two LEDs.
  static let rings = [(0, 1), (2, 2), (3, 3), (4, 4)]

  /// The launch animation at `t` (0 → 1): the lit part grows out from the middle (easing out) over the
  /// first 70%, then the whole bar flows; colors move outward.
  public static func launch(_ t: Double) -> Frame {
    let t = clamp(t), grow = clamp(t / 0.7)
    return frame(reach: (1 - (1 - grow) * (1 - grow)) * 5, phase: t * turn, outward: true)
  }

  /// The quit animation at `t` (0 → 1): the colors move inward while the lit part shrinks into the
  /// middle, slowly at first and then faster, as if sucked in.
  public static func quit(_ t: Double) -> Frame {
    let t = clamp(t)
    return frame(reach: (1 - t * t) * 5, phase: t * turn, outward: false)
  }

  /// LEDs closer to the middle than `reach` are lit. Ring k's hue is `phase` minus (outward) or plus
  /// (inward) k steps, so as `phase` grows each hue moves out (or in) a ring at a time.
  static func frame(reach: Double, phase: Double, outward: Bool, ledCount: Int = 10) -> Frame {
    let mid = ledCount / 2   // the middle two LEDs are mid - 1 and mid
    var pixels = Pixels(repeating: nil, count: ledCount), layers: [[UInt8]] = []
    // outermost first, so the inner rings paint over it
    for (k, ring) in rings.enumerated().reversed() {
      let far = min(ring.1, Int(reach.rounded(.up)) - 1)   // the farthest lit distance in this ring
      guard reach > 0, far >= ring.0 else { continue }
      let color = hue(outward ? phase - Double(k) * ringStep : phase + Double(k) * ringStep)
      layers.append(solidLayer(color, mid - 1 - far, mid + far))
      for i in (mid - 1 - far)...(mid + far) { pixels[i] = color }
    }
    return Frame(pixels: pixels, layers: layers)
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

  private static func clamp(_ v: Double) -> Double { max(0, min(1, v)) }
}
