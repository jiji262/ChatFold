// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "ChatFold",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "ChatFold"),
        .testTarget(name: "ChatFoldTests", dependencies: ["ChatFold"], path: "Tests")
    ]
)
