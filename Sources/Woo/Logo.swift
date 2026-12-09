// The Woo logomark (the hand and "woo"), drawn from its SVG path data so it stays sharp at any size,
// takes the text color (black in light mode, white in dark) and needs no asset catalog, so a plain
// `swift build` has it too. The source is Resources/woo-logomark.svg.
import SwiftUI

struct WooLogo: View {
  var body: some View {
    WooLogoShape()
      .fill(.primary, style: FillStyle(eoFill: true))
      .aspectRatio(WooLogoShape.bounds.width / WooLogoShape.bounds.height, contentMode: .fit)
      .accessibilityElement()
      .accessibilityLabel("Woo")
  }
}

struct WooLogoShape: Shape {
  /// The SVG's paths (absolute M, L, H, V, C and Z only), without its white background.
  static let paths = [
    // the hand
    "M313.713 126.574C323.95 117.245 342.536 117.613 350.396 129.166C358.126 140.528 357.251 150.587 356.038 164.525L355.976 165.228C354.734 179.528 340.274 334.763 340.257 334.94C340.257 334.94 340.258 359.267 341.871 366.337C344.642 362.171 349.439 340.274 350.396 336.146C351.768 313.996 363.031 211.142 363.031 211.142L391.256 364.733C394.888 381.265 399.3 384.93 406.733 385.689C417.602 386.799 425.917 386.871 434.768 362.172C440.096 347.304 464.531 274.522 471.377 255.601C478.223 236.68 481.017 229.605 491.975 224.656C502.933 219.707 516.618 222.486 520.627 235.326C524.636 248.167 518.894 260.716 515.806 271.582C512.76 282.297 470.214 408.5 465.879 427.897C461.545 447.292 463.994 448.762 456.118 501.971C448.243 555.18 426.999 577.152 409.096 602.478C391.193 627.803 247.48 626.537 229.414 602.478C211.349 578.417 194.096 500.934 194.096 466.189V464.555C194.098 430.57 194.1 403.233 184.38 375.548C180.407 364.231 132.393 241.487 126.823 226.314C121.254 211.143 117.947 201.552 121.425 189.679C124.904 177.806 141.227 170.665 155.231 176.2C169.234 181.735 173.515 194.771 179.414 208.897C185.309 223.013 216.873 297.913 216.923 298.032C216.981 298.187 227.611 326.205 243.084 350.469C250.548 362.172 256.393 362.821 263.502 360.547C271.121 358.11 273.013 355.788 277.768 340.39C282.542 324.929 282.782 313.989 285.618 298.03C288.453 282.069 300.084 176.176 301.423 161.11C302.763 146.044 303.476 135.903 313.713 126.574Z",
    // the second o
    "M1398.48 518.5C1330.88 518.5 1282.88 468.5 1282.88 406.5C1282.88 344.5 1330.88 294.1 1398.48 294.1C1464.48 294.1 1514.48 344.5 1514.48 406.5C1514.48 468.5 1466.48 518.5 1398.48 518.5ZM1398.88 454.9C1426.07 454.9 1447.68 433.3 1447.68 406.1C1447.68 378.9 1426.07 357.3 1398.88 357.3C1371.67 357.3 1350.08 378.9 1350.08 406.1C1350.08 433.3 1371.67 454.9 1398.88 454.9Z",
    // the first o
    "M1141.44 518.5C1073.84 518.5 1025.84 468.5 1025.84 406.5C1025.84 344.5 1073.84 294.1 1141.44 294.1C1207.44 294.1 1257.44 344.5 1257.44 406.5C1257.44 468.5 1209.44 518.5 1141.44 518.5ZM1141.84 454.9C1169.04 454.9 1190.64 433.3 1190.64 406.1C1190.64 378.9 1169.04 357.3 1141.84 357.3C1114.64 357.3 1093.04 378.9 1093.04 406.1C1093.04 433.3 1114.64 454.9 1141.84 454.9Z",
    // the w
    "M722.4 514.5L642 222.5H712.8L758.8 402.5L809.2 222.5H876L926.4 402.9L972.4 222.5H1042.4L960.8 514.5H893.6L842.4 330.5L792 514.5H722.4Z",
  ]

  /// The whole mark in SVG coordinates, cropped to the drawing (the SVG has a wide white margin).
  static let path: Path = {
    var p = Path()
    for d in paths { p.addPath(parse(d)) }
    return p
  }()
  static let bounds = path.boundingRect

  func path(in rect: CGRect) -> Path {
    let b = Self.bounds, scale = min(rect.width / b.width, rect.height / b.height)
    return Self.path.applying(CGAffineTransform(translationX: -b.minX, y: -b.minY)
      .concatenating(CGAffineTransform(scaleX: scale, y: scale))
      .concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY)))
  }

  /// SVG path data with absolute M, L, H, V, C and Z commands, which is all the logo uses.
  static func parse(_ d: String) -> Path {
    var p = Path()
    var numbers: [CGFloat] = [], command: Character = "M", current = CGPoint.zero
    func flush() {
      switch command {
      case "M", "L":
        var i = 0
        while i + 1 < numbers.count {
          current = CGPoint(x: numbers[i], y: numbers[i + 1])
          if command == "M" && i == 0 { p.move(to: current) } else { p.addLine(to: current) }
          i += 2
        }
      case "H": for x in numbers { current.x = x; p.addLine(to: current) }
      case "V": for y in numbers { current.y = y; p.addLine(to: current) }
      case "C":
        var i = 0
        while i + 5 < numbers.count {
          current = CGPoint(x: numbers[i + 4], y: numbers[i + 5])
          p.addCurve(to: current, control1: CGPoint(x: numbers[i], y: numbers[i + 1]), control2: CGPoint(x: numbers[i + 2], y: numbers[i + 3]))
          i += 6
        }
      case "Z": p.closeSubpath()
      default: break
      }
      numbers = []
    }
    var token = ""
    func endNumber() { if let v = Double(token) { numbers.append(CGFloat(v)) }; token = "" }
    for ch in d {
      if ch.isLetter && ch != "e" {
        endNumber(); flush(); command = ch
        if ch == "Z" { flush() }
      } else if ch == " " || ch == "," {
        endNumber()
      } else if ch == "-" && !token.isEmpty && token.last != "e" {
        endNumber(); token = "-"
      } else {
        token.append(ch)
      }
    }
    endNumber(); flush()
    return p
  }
}
