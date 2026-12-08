// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PortKit",
    platforms: [.iOS(.v16), .macOS(.v13), .tvOS(.v17)],
    products: [
        .library(name: "PortKitLauncher", targets: ["PortKitLauncher"]),
        .library(name: "PortKitCore", targets: ["PortKitCore"]),
        .library(name: "PortKitUI", targets: ["PortKitUI"]),
        .library(name: "PortKitSaves", targets: ["PortKitSaves"]),
        // The launcher row ("Sync saves"). Kept apart so PortKitSaves itself needs nothing else (PS3 builds it with CMake).
        .library(name: "PortKitSavesUI", targets: ["PortKitSavesUI"]),
    ],
    targets: [
        .target(name: "PortKitLauncher", resources: [.copy("Resources/PS2Dashboard"), .copy("Resources/PS3Dashboard")]),
        .target(name: "PortKitCore", linkerSettings: [.linkedFramework("QuartzCore"), .linkedFramework("Metal")]),
        .target(name: "PortKitUI", dependencies: ["PortKitCore", "PortKitLauncher"]),
        .target(name: "PortKitSaves", linkerSettings: [.linkedFramework("CloudKit")]),
        .target(name: "PortKitSavesUI", dependencies: ["PortKitSaves", "PortKitUI"]),
        .testTarget(name: "PortKitTests", dependencies: ["PortKitCore", "PortKitLauncher"]),
        .testTarget(name: "PortKitContactTests", dependencies: ["PortKitCore"]),
        .testTarget(name: "PortKitSavesTests", dependencies: ["PortKitSaves"]),
    ]
)
