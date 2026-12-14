// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "MinekiDeinflection",
  products: [.library(name: "MinekiDeinflection", targets: ["MinekiDeinflection"])],
  targets: [
    .target(name: "MinekiDeinflection"),
    .testTarget(name: "MinekiDeinflectionTests", dependencies: ["MinekiDeinflection"]),
  ]
)
