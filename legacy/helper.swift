// helper.swift - small macOS probe for the attention daemon. Build: swiftc -O -o wootattn-helper helper.swift
//   wootattn-helper probe [AppName]   JSON: on-screen windows of the app (default Claude) and whether the mic is live
//   wootattn-helper watch [AppName]   same, printed every 0.5 s while the window set changes (for calibration)
import CoreAudio
import CoreGraphics
import Foundation

func windows(of app: String) -> [[String: Any]] {
  guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return [] }
  var out: [[String: Any]] = []
  for w in list where (w["kCGWindowOwnerName"] as? String) == app {
    let b = w["kCGWindowBounds"] as? [String: Any] ?? [:]
    out.append(["layer": w["kCGWindowLayer"] as? Int ?? -1, "id": w["kCGWindowNumber"] as? Int ?? 0,
                "w": b["Width"] as? Double ?? 0, "h": b["Height"] as? Double ?? 0, "x": b["X"] as? Double ?? 0, "y": b["Y"] as? Double ?? 0,
                "alpha": w["kCGWindowAlpha"] as? Double ?? 1])
  }
  return out
}

func micLive() -> Bool {
  var dev = AudioDeviceID(0); var sz = UInt32(MemoryLayout<AudioDeviceID>.size)
  var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
  guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &sz, &dev) == noErr, dev != 0 else { return false }
  var running = UInt32(0); var sz2 = UInt32(MemoryLayout<UInt32>.size)
  var addr2 = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
  guard AudioObjectGetPropertyData(dev, &addr2, 0, nil, &sz2, &running) == noErr else { return false }
  return running != 0
}

func probe(_ app: String) -> String {
  let d = try! JSONSerialization.data(withJSONObject: ["app": app, "windows": windows(of: app), "mic": micLive()], options: [.sortedKeys])
  return String(data: d, encoding: .utf8)!
}

let args = CommandLine.arguments
let cmd = args.count > 1 ? args[1] : "probe"
let app = args.count > 2 ? args[2] : "Claude"
if cmd == "watch" {
  var last = ""
  while true {
    let s = probe(app)
    if s != last { print(s); fflush(stdout); last = s }
    usleep(500_000)
  }
} else {
  print(probe(app))
}
