// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "DontBurnCore",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "DontBurnCore", targets: ["DontBurnCore"]),
        // What the hook tool links, and nothing else of the package.
        .library(name: "DontBurnHook", targets: ["DontBurnHook"]),
    ],
    targets: [
        .target(
            name: "DontBurnHook",
            swiftSettings: [.treatAllWarnings(as: .error)],
        ),
        .target(
            name: "DontBurnCore",
            dependencies: ["DontBurnHook"],
            swiftSettings: [.treatAllWarnings(as: .error)],
        ),
        .testTarget(
            name: "DontBurnCoreTests",
            dependencies: ["DontBurnCore"],
            swiftSettings: [.treatAllWarnings(as: .error)],
        ),
    ],
)
