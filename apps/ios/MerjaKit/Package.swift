// swift-tools-version: 6.2
import PackageDescription

let settings: [SwiftSetting] = [.enableUpcomingFeature("NonisolatedNonsendingByDefault")]

let package = Package(
  name: "MerjaKit",
  defaultLocalization: "fr",
  platforms: [.iOS("26.1"), .macOS("26.0"), .watchOS("26.0")],
  products: [
    .library(name: "MerjaKit", targets: ["MerjaKit"]),
    // À part : la montre et les extensions se servent de MerjaKit et ne doivent rien embarquer de plus.
    .library(name: "MerjaSSH", targets: ["MerjaSSH"]),
  ],
  dependencies: [
    .package(url: "https://github.com/apple/swift-nio-ssh.git", from: "0.15.5"),
    .package(url: "https://github.com/apple/swift-nio.git", from: "2.106.1"),
    .package(url: "https://github.com/apple/swift-crypto.git", "4.0.0"..<"6.0.0"),
  ],
  targets: [
    // Les traductions du cœur et de l'app : voir docs/fr/langues.md.
    .target(name: "MerjaKit", resources: [.process("Resources")], swiftSettings: settings),
    .testTarget(name: "MerjaKitTests", dependencies: ["MerjaKit"]),
    .target(
      name: "MerjaSSH",
      dependencies: [
        "MerjaKit",
        .product(name: "NIOSSH", package: "swift-nio-ssh"),
        .product(name: "NIOCore", package: "swift-nio"),
        .product(name: "NIOPosix", package: "swift-nio"),
        .product(name: "Crypto", package: "swift-crypto"),
      ],
      swiftSettings: settings),
    .testTarget(name: "MerjaSSHTests", dependencies: ["MerjaSSH"]),
  ]
)
