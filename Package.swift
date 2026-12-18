// swift-tools-version: 6.2
import PackageDescription

let package = Package(name: "FullBucket", platforms: [.macOS(.v14)], targets: [
    .executableTarget(name: "FullBucket"),
    .testTarget(name: "FullBucketTests", dependencies: ["FullBucket"])
])
