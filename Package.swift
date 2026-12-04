// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RecompGamepad",
    platforms: [.iOS(.v16), .macOS(.v13), .tvOS(.v17)],
    products: [
        .library(name: "RecompLauncherUI", targets: ["RecompLauncherUI"]),
        .library(name: "RecompGamepadCore", targets: ["RecompGamepadCore"]),
        .library(name: "RecompGamepadUI", targets: ["RecompGamepadUI"]),
    ],
    targets: [
        .target(name: "RecompLauncherUI", resources: [.copy("Resources/PS2Dashboard"), .copy("Resources/PS3Dashboard")]),
        .target(name: "RecompGamepadCore", linkerSettings: [.linkedFramework("QuartzCore"), .linkedFramework("Metal")]),
        .target(name: "RecompGamepadUI", dependencies: ["RecompGamepadCore", "RecompLauncherUI"]),
        .testTarget(name: "RecompGamepadTests", dependencies: ["RecompGamepadCore"]),
        .testTarget(name: "RecompGamepadContactTests", dependencies: ["RecompGamepadCore"]),
    ]
)
