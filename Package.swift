// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SwimUltraCore",
    platforms: [.macOS(.v13), .watchOS("11.0")],
    products: [.library(name: "SwimUltraCore", targets: ["SwimUltraCore"])],
    targets: [
        .target(name: "SwimUltraCore", path: "Sources/Core"),
        .testTarget(name: "SwimUltraCoreTests", dependencies: ["SwimUltraCore"], path: "Tests")
    ]
)
