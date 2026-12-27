// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "MerjaKit",
  defaultLocalization: "fr",
  platforms: [.iOS("26.1"), .macOS("26.0"), .watchOS("26.0")],
  products: [.library(name: "MerjaKit", targets: ["MerjaKit"])],
  targets: [
    .target(name: "MerjaKit", swiftSettings: [.enableUpcomingFeature("NonisolatedNonsendingByDefault")]),
    .testTarget(name: "MerjaKitTests", dependencies: ["MerjaKit"]),
  ]
)
