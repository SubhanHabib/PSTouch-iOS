// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RecompSaves",
    platforms: [.iOS(.v16), .macOS(.v13), .tvOS(.v17)],
    products: [.library(name: "RecompSaves", targets: ["RecompSaves"])],
    targets: [
        .target(name: "RecompSaves", linkerSettings: [.linkedFramework("CloudKit")]),
        .testTarget(name: "RecompSavesTests", dependencies: ["RecompSaves"]),
    ]
)
