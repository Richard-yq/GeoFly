// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "GeoFly",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "GeoFlyCore"),
        .executableTarget(name: "GeoFly", dependencies: ["GeoFlyCore"]),
        .testTarget(name: "GeoFlyCoreTests", dependencies: ["GeoFlyCore"]),
    ]
)
