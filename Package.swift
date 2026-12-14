// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Mineki",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "MinekiCore", targets: ["MinekiCore"]),
    .library(name: "Deinflection", targets: ["Deinflection"]),
    .library(name: "Dictionaries", targets: ["Dictionaries"]),
    .library(name: "WordAudio", targets: ["WordAudio"]),
    .library(name: "Recording", targets: ["Recording"]),
    .library(name: "Composer", targets: ["Composer"]),
    .library(name: "Outbox", targets: ["Outbox"]),
    .library(name: "AnkiConnect", targets: ["AnkiConnect"]),
    .library(name: "Delivery", targets: ["Delivery"]),
    .executable(name: "dictionary-import", targets: ["DictionaryImport"]),
  ],
  dependencies: [.package(path: "Packages/Deinflection")],
  targets: [
    .systemLibrary(name: "CSQLite", providers: [.apt(["libsqlite3-dev"])]),
    .target(name: "CZlib", publicHeadersPath: "include"),
    .target(name: "MinekiCore"),
    .target(name: "Deinflection", resources: [.process("Japanese/Resources")]),
    .target(
      name: "Dictionaries",
      dependencies: [
        "MinekiCore", "CSQLite", "CZlib",
        .product(name: "MinekiDeinflection", package: "Deinflection"),
      ]),
    .executableTarget(
      name: "DictionaryImport", dependencies: ["Dictionaries", "MinekiCore", "Deinflection"],
      path: "Tools/DictionaryImport"),
    .target(name: "WordAudio", dependencies: ["MinekiCore"]),
    .target(name: "Recording", dependencies: ["MinekiCore"]),
    .target(name: "Composer", dependencies: ["MinekiCore", "Dictionaries"]),
    .target(name: "Outbox", dependencies: ["MinekiCore", "CSQLite"]),
    .target(name: "AnkiConnect", dependencies: ["MinekiCore"]),
    .target(name: "Delivery", dependencies: ["MinekiCore", "WordAudio", "Outbox", "AnkiConnect"]),
    .testTarget(
      name: "DeinflectionTests", dependencies: ["Deinflection"], resources: [.copy("Paradigms.txt")]),
    .testTarget(name: "DictionariesTests", dependencies: ["Dictionaries", "MinekiCore"]),
    .testTarget(name: "OutboxTests", dependencies: ["MinekiCore", "Outbox"]),
    .testTarget(name: "ComposerTests", dependencies: ["MinekiCore", "Composer", "Dictionaries"]),
    .testTarget(
      name: "DeliveryTests",
      dependencies: ["MinekiCore", "Delivery", "WordAudio", "Outbox", "AnkiConnect"]),
  ]
)
