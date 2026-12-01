// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Nexrail",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "Nexrail", targets: ["Nexrail"])
    ],
    targets: [
        .executableTarget(
            name: "Nexrail",
            path: "Sources/Nexrail"
        )
    ]
)
