// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "swift-machine",
  platforms: [.iOS(.v17), .watchOS(.v10), .macOS(.v14), .tvOS(.v17), .visionOS(.v1)],
  products: [.library(name: "SwiftMachine", targets: ["SwiftMachine"])],
  targets: [
    .executableTarget(name: "shop", dependencies: ["SwiftMachine", "Examples"], path: "Shop"),
    .target(name: "SwiftMachine"),
    .target(name: "Examples", dependencies: ["SwiftMachine"], path: "Examples"),
    .testTarget(name: "SwiftMachineTests", dependencies: ["SwiftMachine", "Examples"]),
  ]
)
