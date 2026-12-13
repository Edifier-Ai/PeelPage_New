// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PenguinCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "PenguinCore", targets: ["PenguinCore"]),
        .executable(name: "PenguinCoreChecks", targets: ["PenguinCoreChecks"])
    ],
    targets: [
        .target(name: "PenguinCore"),
        .executableTarget(name: "PenguinCoreChecks", dependencies: ["PenguinCore"]),
        .testTarget(name: "PenguinCoreTests", dependencies: ["PenguinCore"])
    ]
)
