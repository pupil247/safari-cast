// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CastKit",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "CastKit", targets: ["CastKit"]),
    ],
    targets: [
        .target(name: "CastKit"),
        .testTarget(name: "CastKitTests", dependencies: ["CastKit"]),
    ]
)
