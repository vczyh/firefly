// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Firefly",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "FireflyCore", targets: ["FireflyCore"]),
        .executable(name: "Firefly", targets: ["Firefly"])
    ],
    targets: [
        .target(name: "FireflyCore"),
        .executableTarget(name: "Firefly", dependencies: ["FireflyCore"]),
        .testTarget(name: "FireflyCoreTests", dependencies: ["FireflyCore", "Firefly"])
    ]
)
