// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacToolbox",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "MacToolboxCore", targets: ["MacToolboxCore"]),
        .executable(name: "MacToolboxApp", targets: ["MacToolboxApp"])
    ],
    targets: [
        .target(
            name: "MacToolboxCore",
            path: "Sources/MacToolboxCore"
        ),
        .executableTarget(
            name: "MacToolboxApp",
            dependencies: ["MacToolboxCore"],
            path: "Sources/MacToolboxApp",
            exclude: ["README.md"]
        ),
        .testTarget(
            name: "MacToolboxCoreTests",
            dependencies: ["MacToolboxCore"],
            path: "Tests/MacToolboxCoreTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
