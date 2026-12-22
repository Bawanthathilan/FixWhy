// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FixWhy",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "FixWhyCore"),
        .executableTarget(name: "FixWhy", dependencies: ["FixWhyCore"]),
        .testTarget(name: "FixWhyCoreTests", dependencies: ["FixWhyCore"]),
    ],
    swiftLanguageModes: [.v5]
)
