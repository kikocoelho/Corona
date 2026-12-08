// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Corona",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "CoronaCore", targets: ["CoronaCore"]),
        .executable(name: "corona", targets: ["CoronaCLI"]),
        .executable(name: "CoronaApp", targets: ["CoronaApp"]),
    ],
    targets: [
        .target(
            name: "CoronaCore",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("AppKit"),
            ]
        ),
        .executableTarget(
            name: "CoronaCLI",
            dependencies: ["CoronaCore"]
        ),
        .executableTarget(
            name: "CoronaApp",
            dependencies: ["CoronaCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreGraphics"),
            ]
        ),
        .testTarget(
            name: "CoronaCoreTests",
            dependencies: ["CoronaCore"]
        ),
    ]
)
