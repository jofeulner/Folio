// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Folio",
    defaultLocalization: "de",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "FolioCore", targets: ["FolioCore"]),
        .executable(name: "Folio", targets: ["Folio"]),
    ],
    targets: [
        .target(name: "FolioCore"),
        .executableTarget(
            name: "Folio",
            dependencies: ["FolioCore"],
            resources: [.process("Resources")]
        ),
        .testTarget(name: "FolioCoreTests", dependencies: ["FolioCore"]),
        .testTarget(name: "FolioTests", dependencies: ["Folio", "FolioCore"]),
    ],
    swiftLanguageModes: [.v6]
)
