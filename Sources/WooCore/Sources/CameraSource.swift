// The camera: while any camera is running (what puts the green dot in the menu bar), the whole bar turns
// green (a status). CoreMediaIO reports this per camera without any permission; it doesn't say which app.
import CoreMediaIO
import Foundation

public final class CameraSource: AttentionSource {
  public let id = "camera", name = "Camera"
  /// A handful of property reads, no process: cheap enough to just look every second.
  public let pollInterval: TimeInterval = 1
  public var config = Config.Camera()
  /// Names of the cameras that are running.
  public private(set) var running: [String] = []
  public var inUse: Bool { !running.isEmpty }
  /// Replaceable for tests.
  public var lookup: () -> [String] = CameraSource.runningCameras

  public init() {}

  public func poll(now: Date) -> Bool {
    let next = config.enabled ? lookup() : []
    defer { running = next }
    return next != running
  }

  public var status: RGB? { inUse ? config.color.rgb() : nil }

  public var summary: String {
    guard config.enabled else { return "Camera: not watched" }
    return inUse ? "Camera: on (\(running.joined(separator: ", ")))" : "Camera: off"
  }

  public static func runningCameras() -> [String] {
    let system = CMIOObjectID(kCMIOObjectSystemObject)
    var a = address(kCMIOHardwarePropertyDevices), size: UInt32 = 0, used: UInt32 = 0
    guard CMIOObjectGetPropertyDataSize(system, &a, 0, nil, &size) == 0, size > 0 else { return [] }
    var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
    guard CMIOObjectGetPropertyData(system, &a, 0, nil, size, &used, &ids) == 0 else { return [] }
    return ids.compactMap { id in
      var r = address(kCMIODevicePropertyDeviceIsRunningSomewhere), on: UInt32 = 0
      guard CMIOObjectGetPropertyData(id, &r, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &on) == 0, on != 0 else { return nil }
      var n = address(kCMIOObjectPropertyName), name: Unmanaged<CFString>?
      _ = CMIOObjectGetPropertyData(id, &n, 0, nil, UInt32(MemoryLayout<Unmanaged<CFString>?>.size), &used, &name)
      return name?.takeRetainedValue() as String? ?? "camera \(id)"
    }.sorted()
  }

  static func address(_ selector: Int) -> CMIOObjectPropertyAddress {
    CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(selector), mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                              mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
  }
}
