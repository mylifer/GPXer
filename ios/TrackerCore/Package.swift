// swift-tools-version:6.0
import PackageDescription

// Kayıt motoru: Apple çatılarına bağlı değildir, Linux'ta da sınanır.
let package = Package(
    name: "TrackerCore",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [.library(name: "TrackerCore", targets: ["TrackerCore"])],
    targets: [
        .target(name: "TrackerCore"),
        .executableTarget(name: "replay", dependencies: ["TrackerCore"]),
        .testTarget(name: "TrackerCoreTests", dependencies: ["TrackerCore"]),
    ]
)
