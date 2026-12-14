// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Runner",
  dependencies: [.package(path: "../../../Packages/Deinflection")],
  targets: [
    .executableTarget(
      name: "Runner",
      dependencies: [.product(name: "MinekiDeinflection", package: "Deinflection")])
  ]
)
