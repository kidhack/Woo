// swift-tools-version:6.0
import PackageDescription

let package = Package(
  name: "Woo",
  platforms: [.macOS(.v14)],
  products: [.executable(name: "Woo", targets: ["Woo"]), .executable(name: "WooHook", targets: ["WooHook"])],
  dependencies: [
    // auto-update (only the app links it; build.sh embeds Sparkle.framework in Woo.app/Contents/Frameworks)
    .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1"),
  ],
  targets: [
    .target(name: "WooCore", path: "Sources/WooCore", swiftSettings: [.swiftLanguageMode(.v5)]),
    .executableTarget(name: "Woo", dependencies: ["WooCore", .product(name: "Sparkle", package: "Sparkle")], path: "Sources/Woo", swiftSettings: [.swiftLanguageMode(.v5)]),
    // Claude Code hook; Foundation only so it starts fast (it runs after every tool call)
    .executableTarget(name: "WooHook", path: "Sources/WooHook", swiftSettings: [.swiftLanguageMode(.v5)]),
    .testTarget(name: "WooCoreTests", dependencies: ["WooCore"], path: "Tests/WooCoreTests",
                resources: [.copy("Fixtures")], swiftSettings: [.swiftLanguageMode(.v5)]),
  ]
)
