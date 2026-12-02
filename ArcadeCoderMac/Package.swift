// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ArcadeCoder",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "CZlib", linkerSettings: [.linkedLibrary("z")]),
        .target(name: "ArcadeKit", dependencies: ["CZlib"]),
        .executableTarget(name: "ArcadeCoder", dependencies: ["ArcadeKit"]),
        .executableTarget(name: "ProtoCheck", dependencies: ["ArcadeKit"]),
    ]
)
