// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "GyverTwink",
    platforms: [
        .iOS(.v16),
    ],
    products: [
        .library(
            name: "GyverTwink",
            targets: ["GyverTwink"]
        ),
    ],
    targets: [
        .target(
            name: "GyverTwink",
            path: "GyverTwink",
            exclude: ["Resources"]
        ),
    ],
    swiftLanguageModes: [.v5]
)
