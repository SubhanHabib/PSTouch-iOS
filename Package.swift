// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RecompSaves",
    platforms: [.iOS(.v16), .macOS(.v13), .tvOS(.v17)],
    products: [
        .library(name: "RecompSaves", targets: ["RecompSaves"]),
        // The launcher row ("Sync saves"). Kept apart so RecompSaves itself needs nothing else (PS3 builds it with CMake).
        .library(name: "RecompSavesUI", targets: ["RecompSavesUI"]),
    ],
    dependencies: [.package(path: "../RecompGamepad")],
    targets: [
        .target(name: "RecompSaves", linkerSettings: [.linkedFramework("CloudKit")]),
        .target(name: "RecompSavesUI", dependencies: ["RecompSaves", .product(name: "RecompGamepadUI", package: "RecompGamepad")]),
        .testTarget(name: "RecompSavesTests", dependencies: ["RecompSaves"]),
    ]
)
