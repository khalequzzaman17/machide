// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacHide",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "MacHideCore",
            targets: ["MacHideCore"]
        ),
        .executable(
            name: "MacHide",
            targets: ["MacHide"]
        )
    ],
    targets: [
        .target(
            name: "MacHideCore",
            path: "MacHide/Core"
        ),
        .executableTarget(
            name: "MacHide",
            dependencies: ["MacHideCore"],
            path: "MacHide",
            exclude: [
                "Core",
                "Info.plist",
                "MacHide.entitlements",
                "Assets.xcassets"
            ],
            sources: [
                "App",
                "Views"
            ]
        ),
        .testTarget(
            name: "MacHideTests",
            dependencies: ["MacHideCore"],
            path: "MacHideTests"
        )
    ]
)
