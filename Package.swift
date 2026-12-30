// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Fallacy",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "FallacyKit", targets: ["FallacyKit"]),
        .executable(name: "fallacy-mcp", targets: ["fallacy-mcp"]),
    ],
    targets: [
        .target(
            name: "FallacyKit",
            linkerSettings: [
                .linkedFramework("Metal"),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("GameController"),
                .linkedFramework("AppKit"),
                .linkedFramework("FoundationModels"),
            ]
        ),
        .executableTarget(
            name: "fallacy-mcp",
            dependencies: ["FallacyKit"]
        ),
        .testTarget(
            name: "FallacyKitTests",
            dependencies: ["FallacyKit"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
