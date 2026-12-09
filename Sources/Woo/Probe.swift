// `Woo --probe`: talk to the keyboard from the command line, without the menu bar app.
//   Woo --probe          print the active profile slot and the rendered bar, paint it red for 3 s, then reset
//   Woo --probe read     print only
//   Woo --probe layers   decode the active profile's light bar layers and the global bar effect
//   Woo --probe gradient try the keyboard's own multi-color layer types (black between trials), then hand back
//   Woo --probe sleepwatch  watch the keys and the bar through the keyboard's RGB sleep (don't touch the
//                        keyboard): every 5 s the keys' average brightness and the bar; at 90 s and 230 s,
//                        paint the bar magenta and read it back, to see whether the bar can be lit while asleep.
//                        Tried December 2026 on an 80HE+ (Wootility: dim at 1 min, off at 3 min): the light bar
//                        sleeps with the keys. Dimming isn't visible in the readback (it's applied after); once
//                        off, the readback is all black, an upload neither lights the bar nor wakes the keyboard,
//                        and the uploaded colors appear when a key wakes it.
//   Woo --probe dimkeys  the RGB SDK's direct key colors: dim the keys to 30% of what they show for 5 s,
//                        then hand them back to the keyboard ("reset all"), printing the bar throughout.
//                        Tried December 2026 on an 80HE+: works. The readback (keys avg 88 -> 27 -> 89 after the
//                        reset) shows the keys dim; Woo's own bar layers stay as they are, and the keyboard's
//                        effect under them (unlit bar LEDs) dims with the keys. While dimmed, the keys hold
//                        still: the readback then returns Woo's colors, so the moving effect can't be followed.
//   Woo --probe reset    give the bar back to the keyboard's own effect
import Foundation
import WooCore

enum Probe {
  /// Print protobuf fields, guessing that length-delimited fields that parse cleanly are messages.
  static func dump(_ bytes: [UInt8], indent: String, depth: Int = 0) {
    func size(_ fs: [PB.Field]) -> Int {
      fs.reduce(0) { n, f in
        let tag = PB.raw(UInt64(f.field << 3 | f.wire)).count
        switch f.wire {
        case 0: return n + tag + PB.raw(f.value ?? 0).count
        case 2: let c = f.bytes?.count ?? 0; return n + tag + PB.raw(UInt64(c)).count + c
        case 5: return n + tag + 4
        default: return n + tag + 8
        }
      }
    }
    for f in PB.fields(bytes) {
      if let sub = f.bytes {
        let inner = PB.fields(sub)
        if depth < 6, !sub.isEmpty, !inner.isEmpty, inner.allSatisfy({ $0.field > 0 && $0.field < 64 }), size(inner) == sub.count {
          print("\(indent)\(f.field): {")
          dump(sub, indent: indent + "  ", depth: depth + 1)
          print("\(indent)}")
        } else {
          print("\(indent)\(f.field): bytes \(sub.map { String(format: "%02x", $0) }.joined())")
        }
      } else if let v = f.value {
        print("\(indent)\(f.field): \(v) (0x\(String(v, radix: 16)))")
      } else {
        print("\(indent)\(f.field): (64-bit)")
      }
    }
  }

  static func run(_ args: [String]) -> Int32 {
    let mode = args.first ?? "paint"
    do {
      let bar = try Lightbar.open()
      defer { bar.close() }
      bar.log = { print("hid:", $0) }
      let slot = try bar.activeSlot()
      print("keyboard: \(bar.product), active profile slot \(slot)")
      print("rendered bar:", try bar.renderedBar().map(\.description).joined(separator: " "))
      switch mode {
      case "read": break
      case "layers":
        for (name, cmd) in [("profile light bar (66)", Lightbar.Cmd.getLedBarProfile), ("global light bar (67)", .getGlobalLedBar)] {
          for arg in [UInt8(slot), 0] {
            if let b = try? bar.body(cmd, arg) {
              print("\(name), arg \(arg): \(b.count) bytes")
              dump(b, indent: "  ")
              break
            } else { print("\(name), arg \(arg): no answer") }
          }
        }
      case "gradient":
        // Can the firmware draw a gradient in colors Woo picks? Tried December 2026 on an 80HE+: no.
        // Layer types copied from the global effect: 3 = one static color, 4 = a moving multi-color field,
        // 5 = breathing. Their colors come from the keyboard's own theme; field 2 of type 4 sets the spread
        // (palette 1 -> 1 is uniform, 1 -> 10 varies along the bar), not colors. Every literal color encoding
        // tried (ARGB, RGBA, {r,g,b}) renders black. Only solid layers (6) take Woo's colors.
        func argb(_ c: RGB) -> UInt64 { 0xff00_0000 | UInt64(c.r) << 16 | UInt64(c.g) << 8 | UInt64(c.b) }
        func color(_ c: RGB) -> [UInt8] { PB.varint(1, 0) + PB.varint(2, argb(c)) }
        func palette(_ i: UInt64) -> [UInt8] { PB.varint(1, 1) + PB.varint(2, i) }
        func canvas(_ s: Int, _ e: Int) -> [UInt8] { PB.varint(1, UInt64(s)) + PB.varint(2, UInt64(e)) }
        func grad(_ s: Int, _ e: Int, _ stops: [[UInt8]], repeated: Bool = false) -> [UInt8] {
          let body = repeated ? stops.flatMap { PB.len(1, $0) } : stops.enumerated().flatMap { PB.len($0.offset + 1, $0.element) }
          return PB.len(4, PB.len(1, canvas(s, e)) + PB.len(2, body))
        }
        let red = RGB(255, 0, 0), yellow = RGB(255, 200, 0), green = RGB(0, 210, 90), blue = RGB(0, 0, 255)
        if let c = try? bar.body(.getLedBarColors) { print("colors (68): \(c.count) bytes"); dump(c, indent: "  ") }
        if let c = try? bar.body(.getLedBarColors, UInt8(slot)) { print("colors (68), arg slot: \(c.count) bytes"); dump(c, indent: "  ") }
        let full = canvas(0, 9)
        func rgba(_ c: RGB) -> [UInt8] { PB.varint(1, 0) + PB.varint(2, UInt64(c.r) << 24 | UInt64(c.g) << 16 | UInt64(c.b) << 8 | 0xff) }
        func rgbMsg(_ c: RGB) -> [UInt8] { PB.varint(1, UInt64(c.r)) + PB.varint(2, UInt64(c.g)) + PB.varint(3, UInt64(c.b)) }
        func t4(_ stops: [UInt8], extra: [UInt8] = []) -> [UInt8] { PB.len(4, PB.len(1, full) + PB.len(2, stops) + extra) }
        let trials: [(String, [[UInt8]])] = [
          ("9 type 4, RGBA red → blue", [t4(PB.len(1, rgba(red)) + PB.len(2, rgba(blue)))]),
          ("10 type 4, {r,g,b} red → blue", [t4(PB.len(1, rgbMsg(red)) + PB.len(2, rgbMsg(blue)))]),
          ("11 type 4, kind 2 red → blue (argb)", [t4(PB.len(1, PB.varint(1, 2) + PB.varint(2, argb(red))) + PB.len(2, PB.varint(1, 2) + PB.varint(2, argb(blue))))]),
          ("12 type 4, palette 1 → 10, field 3 = 0", [t4(PB.len(1, palette(1)) + PB.len(2, palette(10)), extra: PB.varint(3, 0))]),
          ("13 type 4, palette 1 → 10, field 3 = 1", [t4(PB.len(1, palette(1)) + PB.len(2, palette(10)), extra: PB.varint(3, 1))]),
          ("14 type 4, palette 1 → 1", [t4(PB.len(1, palette(1)) + PB.len(2, palette(1)))]),
          ("15 type 4, palette 10 → 10", [t4(PB.len(1, palette(10)) + PB.len(2, palette(10)))]),
          ("16 type 4, kind 0 small value 5 → 200", [t4(PB.len(1, PB.varint(1, 0) + PB.varint(2, 5)) + PB.len(2, PB.varint(1, 0) + PB.varint(2, 200)))]),
        ]
        for (name, layers) in trials {
          try bar.upload(slot: slot, layers: [solidLayer(.black, 0, 9)], inheritGlobal: false, brightness: 255)
          Thread.sleep(forTimeInterval: 0.4)
          try bar.upload(slot: slot, layers: layers, inheritGlobal: false, brightness: 255)
          Thread.sleep(forTimeInterval: 0.5)
          let a = try bar.renderedBar().map(\.description).joined(separator: " ")
          Thread.sleep(forTimeInterval: 0.7)
          let b = try bar.renderedBar().map(\.description).joined(separator: " ")
          print("\(name)\n  \(a)\n  \(b == a ? "(same 0.7 s later)" : b)")
          Thread.sleep(forTimeInterval: 1.0)
        }
        try bar.activate(slot: slot); print("re-activated saved profile \(slot)")
      case "sleepwatch":
        func bright(_ c: RGB) -> Int { (Int(c.r) + Int(c.g) + Int(c.b)) / 3 }
        func line(_ label: String) throws {
          let all = try bar.rendered().map { RGB(rgb565: $0) }
          let keys = all.dropLast(Lightbar.ledCount).filter { $0 != .black }
          let keyAvg = keys.isEmpty ? 0 : keys.map(bright).reduce(0, +) / keys.count
          let lit = all.dropLast(Lightbar.ledCount).filter { $0 != .black }.count
          let b = all.suffix(Lightbar.ledCount)
          print("\(label) keys: \(lit) lit, avg \(keyAvg) | bar avg \(b.map(bright).reduce(0, +) / Lightbar.ledCount): \(b.map(\.description).joined(separator: " "))")
          fflush(stdout)
        }
        let start = Date()
        var tested: Set<Int> = []
        while Date().timeIntervalSince(start) < 300 {
          let t = Int(Date().timeIntervalSince(start))
          try line(String(format: "%3ds", t))
          for at in [90, 230] where t >= at && !tested.contains(at) {
            tested.insert(at)
            try bar.upload(slot: slot, layers: [solidLayer(RGB(255, 0, 255), 0, 9)], inheritGlobal: false, brightness: 255)
            Thread.sleep(forTimeInterval: 0.5); try line("  magenta +0.5s")
            Thread.sleep(forTimeInterval: 2.0); try line("  magenta +2.5s")
          }
          Thread.sleep(forTimeInterval: 5)
        }
      case "dimkeys":
        let words = try bar.rendered()
        print("rendered words: \(words.count)")
        let cols = Lightbar.keyColumns
        func barLine(_ label: String) throws { print(label, try bar.renderedBar().map(\.description).joined(separator: " ")) }
        try barLine("bar before:")
        try bar.dimKeys(0.3)
        Thread.sleep(forTimeInterval: 0.5)
        let after = try bar.rendered()
        let keyAvg = { (ws: [UInt16]) -> Int in
          let cs = ws.prefix(6 * cols).map { RGB(rgb565: $0) }.filter { $0 != .black }
          return cs.isEmpty ? 0 : cs.map { (Int($0.r) + Int($0.g) + Int($0.b)) / 3 }.reduce(0, +) / cs.count
        }
        print("keys avg before \(keyAvg(words)), after \(keyAvg(after))")
        try barLine("bar while dimmed:")
        Thread.sleep(forTimeInterval: 4.5)
        try bar.restoreKeys()
        Thread.sleep(forTimeInterval: 0.5)
        print("keys avg after reset \(keyAvg(try bar.rendered()))")
        try barLine("bar after reset:")
      case "nested":
        // Do overlapping layers stack (later on top), so four nested layers show seven runs? And how long
        // after an upload does the bar show it (the firmware's frame time)?
        let red = RGB(255, 0, 0), yellow = RGB(255, 255, 0), green = RGB(0, 255, 0), blue = RGB(0, 0, 255)
        for (name, layers) in [
          ("outer first", [solidLayer(red, 0, 9), solidLayer(yellow, 1, 8), solidLayer(green, 2, 7), solidLayer(blue, 3, 6)]),
          ("inner first", [solidLayer(blue, 3, 6), solidLayer(green, 2, 7), solidLayer(yellow, 1, 8), solidLayer(red, 0, 9)]),
        ] {
          try bar.upload(slot: slot, layers: layers, inheritGlobal: false, brightness: 255)
          Thread.sleep(forTimeInterval: 0.4)
          print("\(name):", try bar.renderedBar().map(\.description).joined(separator: " "))
        }
        var latencies: [Int] = []
        for c in [red, green, blue, yellow, red, green] {
          try bar.upload(slot: slot, layers: [solidLayer(c, 0, 9)], inheritGlobal: false, brightness: 255)
          let t0 = Date()
          func near(_ a: RGB) -> Bool { abs(Int(a.r) - Int(c.r)) < 40 && abs(Int(a.g) - Int(c.g)) < 40 && abs(Int(a.b) - Int(c.b)) < 40 }
          while Date().timeIntervalSince(t0) < 0.5, !near(try bar.renderedBar()[0]) {}
          latencies.append(Int(Date().timeIntervalSince(t0) * 1000))
        }
        print("upload to rendered (ms):", latencies)
        try bar.activate(slot: slot); print("re-activated saved profile \(slot)")
      case "reset":
        try bar.reset(slot: slot); print("reset")
      case "restore":
        try bar.activate(slot: slot); print("re-activated saved profile \(slot)")
      default:
        try bar.upload(slot: slot, layers: [solidLayer(RGB(255, 0, 0), 0, 9)], inheritGlobal: false, brightness: 255)
        Thread.sleep(forTimeInterval: 0.3)
        print("after red upload:", try bar.renderedBar().map(\.description).joined(separator: " "))
        Thread.sleep(forTimeInterval: 2.7)
        try bar.reset(slot: slot)
        Thread.sleep(forTimeInterval: 0.3)
        print("after reset:", try bar.renderedBar().map(\.description).joined(separator: " "))
      }
      return 0
    } catch {
      print("error: \(error)")
      return 1
    }
  }
}
