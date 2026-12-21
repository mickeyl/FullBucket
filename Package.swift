// swift-tools-version: 6.2
import PackageDescription

let package = Package(name: "FullBucket", platforms: [.macOS(.v14)], dependencies: [
    .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0")
], targets: [
    .executableTarget(name: "FullBucket", dependencies: [
        .product(name: "Sparkle", package: "Sparkle")
    ]),
    .testTarget(name: "FullBucketTests", dependencies: ["FullBucket"])
])
