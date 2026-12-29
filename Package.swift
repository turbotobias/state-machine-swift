// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "state-machine-swift",
  platforms: [.iOS(.v17), .watchOS(.v10), .macOS(.v14), .tvOS(.v17), .visionOS(.v1)],
  products: [.library(name: "StateMachine", targets: ["StateMachine"])],
  targets: [
    .executableTarget(name: "shop", dependencies: ["StateMachine", "Examples"], path: "Shop"),
    .target(name: "StateMachine"),
    .target(name: "Examples", dependencies: ["StateMachine"], path: "Examples"),
    .testTarget(name: "StateMachineTests", dependencies: ["StateMachine", "Examples"]),
  ]
)
