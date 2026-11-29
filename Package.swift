// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RecompGamepad",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "RecompGamepadCore", targets: ["RecompGamepadCore"]),
        .library(name: "RecompGamepadUI", targets: ["RecompGamepadUI"]),
    ],
    targets: [
        .target(name: "RecompGamepadCore", linkerSettings: [.linkedFramework("QuartzCore")]),
        .target(name: "RecompGamepadUI", dependencies: ["RecompGamepadCore"]),
        .testTarget(name: "RecompGamepadTests", dependencies: ["RecompGamepadCore"]),
    ]
)
