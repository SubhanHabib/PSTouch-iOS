// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PSTouch-iOS",
    platforms: [.iOS(.v16), .macOS(.v13), .tvOS(.v17)],
    products: [
        .library(name: "PSTouchLauncher", targets: ["PSTouchLauncher"]),
        .library(name: "PSTouchCore", targets: ["PSTouchCore"]),
        .library(name: "PSTouchUI", targets: ["PSTouchUI"]),
        .library(name: "PSTouchSaves", targets: ["PSTouchSaves"]),
        // The launcher row ("Sync saves"). Kept apart so PSTouchSaves itself needs nothing else (PS3 builds it with CMake).
        .library(name: "PSTouchSavesUI", targets: ["PSTouchSavesUI"]),
    ],
    targets: [
        .target(name: "PSTouchLauncher", resources: [.copy("Resources/PS2Dashboard"), .copy("Resources/PS3Dashboard")]),
        .target(name: "PSTouchCore", linkerSettings: [.linkedFramework("QuartzCore"), .linkedFramework("Metal")]),
        .target(name: "PSTouchUI", dependencies: ["PSTouchCore", "PSTouchLauncher"]),
        .target(name: "PSTouchSaves", linkerSettings: [.linkedFramework("CloudKit")]),
        .target(name: "PSTouchSavesUI", dependencies: ["PSTouchSaves", "PSTouchUI"]),
        .testTarget(name: "PSTouchTests", dependencies: ["PSTouchCore", "PSTouchLauncher"]),
        .testTarget(name: "PSTouchContactTests", dependencies: ["PSTouchCore"]),
        .testTarget(name: "PSTouchSavesTests", dependencies: ["PSTouchSaves"]),
    ]
)
