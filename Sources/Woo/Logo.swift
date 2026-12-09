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
    "M274.681 125.248C282.856 117.801 297.697 118.095 303.973 127.318C310.145 136.39 309.447 144.421 308.478 155.549L308.429 156.11C307.437 167.527 295.89 291.467 295.877 291.609C295.877 291.609 295.878 311.031 297.165 316.676C299.378 313.35 303.209 295.867 303.973 292.571C305.068 274.887 314.062 192.768 314.062 192.768L336.6 315.395C339.5 328.595 343.023 331.521 348.958 332.127C357.638 333.014 364.277 333.07 371.345 313.351C375.599 301.48 395.11 243.371 400.577 228.264C406.044 213.157 408.275 207.509 417.025 203.557C425.775 199.606 436.702 201.825 439.904 212.077C443.105 222.329 438.52 232.348 436.054 241.023C433.622 249.579 399.649 350.34 396.187 365.826C392.726 381.311 394.682 382.485 388.393 424.967C382.104 467.449 365.141 484.991 350.845 505.212C336.55 525.431 221.794 524.421 207.368 505.212C192.943 486.002 179.166 424.139 179.166 396.398V395.093C179.168 367.96 179.17 346.134 171.408 324.031C168.235 314.995 129.896 216.996 125.449 204.881C121.002 192.769 118.361 185.111 121.138 175.632C123.916 166.152 136.95 160.451 148.132 164.87C159.314 169.289 162.732 179.697 167.443 190.976C172.15 202.246 197.353 262.046 197.393 262.141C197.44 262.265 205.928 284.635 218.284 304.007C224.243 313.351 228.911 313.869 234.588 312.054C240.671 310.108 242.182 308.254 245.979 295.96C249.791 283.616 249.983 274.882 252.247 262.14C254.511 249.397 263.798 164.851 264.868 152.822C265.938 140.793 266.507 132.697 274.681 125.248Z",
    // the second o
    "M1317.48 468C1249.88 468 1201.88 418 1201.88 356C1201.88 294 1249.88 243.6 1317.48 243.6C1383.48 243.6 1433.48 294 1433.48 356C1433.48 418 1385.48 468 1317.48 468ZM1317.88 404.4C1345.07 404.4 1366.68 382.8 1366.68 355.6C1366.68 328.4 1345.07 306.8 1317.88 306.8C1290.67 306.8 1269.08 328.4 1269.08 355.6C1269.08 382.8 1290.67 404.4 1317.88 404.4Z",
    // the first o
    "M1060.44 468C992.844 468 944.844 418 944.844 356C944.844 294 992.844 243.6 1060.44 243.6C1126.44 243.6 1176.44 294 1176.44 356C1176.44 418 1128.44 468 1060.44 468ZM1060.84 404.4C1088.04 404.4 1109.64 382.8 1109.64 355.6C1109.64 328.4 1088.04 306.8 1060.84 306.8C1033.64 306.8 1012.04 328.4 1012.04 355.6C1012.04 382.8 1033.64 404.4 1060.84 404.4Z",
    // the w
    "M641.4 464L561 172H631.8L677.8 352L728.2 172H795L845.4 352.4L891.4 172H961.4L879.8 464H812.6L761.4 280L711 464H641.4Z",
  ]

  /// The whole mark in SVG coordinates.
  static let path: Path = {
    var p = Path()
    for d in paths { p.addPath(parse(d)) }
    return p
  }()
  /// The SVG's viewBox, margins included: the logo keeps the padding it was drawn with.
  static let bounds = CGRect(x: 0, y: 0, width: 1554, height: 640)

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
