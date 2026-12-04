// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RecompGamepad",
    platforms: [.iOS(.v16), .macOS(.v13), .tvOS(.v17)],
    products: [
        .library(name: "RecompLauncherUI", targets: ["RecompLauncherUI"]),
        .library(name: "RecompGamepadCore", targets: ["RecompGamepadCore"]),
        .library(name: "RecompGamepadUI", targets: ["RecompGamepadUI"]),
        .library(name: "RecompSaves", targets: ["RecompSaves"]),
        // The launcher row ("Sync saves"). Kept apart so RecompSaves itself needs nothing else (PS3 builds it with CMake).
        .library(name: "RecompSavesUI", targets: ["RecompSavesUI"]),
    ],
    targets: [
        .target(name: "RecompLauncherUI", resources: [.copy("Resources/PS2Dashboard"), .copy("Resources/PS3Dashboard")]),
        .target(name: "RecompGamepadCore", linkerSettings: [.linkedFramework("QuartzCore"), .linkedFramework("Metal")]),
        .target(name: "RecompGamepadUI", dependencies: ["RecompGamepadCore", "RecompLauncherUI"]),
        .target(name: "RecompSaves", linkerSettings: [.linkedFramework("CloudKit")]),
        .target(name: "RecompSavesUI", dependencies: ["RecompSaves", "RecompGamepadUI"]),
        .testTarget(name: "RecompGamepadTests", dependencies: ["RecompGamepadCore"]),
        .testTarget(name: "RecompGamepadContactTests", dependencies: ["RecompGamepadCore"]),
        .testTarget(name: "RecompSavesTests", dependencies: ["RecompSaves"]),
    ]
)
