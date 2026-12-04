// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OneDisplay",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CPrivate"),
        .executableTarget(
            name: "OneDisplay",
            dependencies: ["CPrivate"],
            swiftSettings: [.unsafeFlags(["-swift-version", "5"])]
        ),
    ]
)
