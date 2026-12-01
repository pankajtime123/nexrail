// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "StickyWindowTabs",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "StickyWindowTabs", targets: ["StickyWindowTabs"])
    ],
    targets: [
        .executableTarget(
            name: "StickyWindowTabs",
            path: "Sources/StickyWindowTabs"
        )
    ]
)
