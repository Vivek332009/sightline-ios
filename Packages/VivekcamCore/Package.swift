// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VivekcamCore",
    platforms: [
        .iOS(.v18),
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "VivekcamCore",
            targets: ["VivekcamCore"]
        )
    ],
    targets: [
        .target(
            name: "VivekcamCore",
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "VivekcamCoreTests",
            dependencies: ["VivekcamCore"]
        )
    ]
)
