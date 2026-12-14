// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "ThaiLookup",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "ThaiLookup", targets: ["ThaiLookup"]),
    .executable(name: "thai-benchmark", targets: ["ThaiBenchmark"]),
  ],
  targets: [
    .target(name: "ThaiLookup"),
    .executableTarget(name: "ThaiBenchmark", dependencies: ["ThaiLookup"]),
    .testTarget(name: "ThaiLookupTests", dependencies: ["ThaiLookup"]),
  ]
)
