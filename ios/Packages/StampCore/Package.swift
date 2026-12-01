// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StampCore",
    platforms: [.iOS("26.0"), .macOS(.v15)],
    products: [
        .library(name: "StampCore", targets: ["StampCore"])
    ],
    targets: [
        .target(name: "StampCore"),
        .testTarget(name: "StampCoreTests", dependencies: ["StampCore"])
    ],
    swiftLanguageModes: [.v6]
)
