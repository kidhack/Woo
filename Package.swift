// swift-tools-version:6.0
import PackageDescription

let package = Package(
  name: "Woo",
  platforms: [.macOS(.v14)],
  products: [.executable(name: "Woo", targets: ["Woo"]), .executable(name: "WooHook", targets: ["WooHook"])],
  targets: [
    .target(name: "WooCore", path: "Sources/WooCore", swiftSettings: [.swiftLanguageMode(.v5)]),
    .executableTarget(name: "Woo", dependencies: ["WooCore"], path: "Sources/Woo", swiftSettings: [.swiftLanguageMode(.v5)]),
    // Claude Code hook; Foundation only so it starts fast (it runs after every tool call)
    .executableTarget(name: "WooHook", path: "Sources/WooHook", swiftSettings: [.swiftLanguageMode(.v5)]),
    .testTarget(name: "WooCoreTests", dependencies: ["WooCore"], path: "Tests/WooCoreTests",
                resources: [.copy("Fixtures")], swiftSettings: [.swiftLanguageMode(.v5)]),
  ]
)
