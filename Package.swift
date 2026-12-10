// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CompBar",
    platforms: [.macOS("27.0")],
    products: [
        .executable(name: "CompBar", targets: ["CompBarApp"])
    ],
    targets: [
        .executableTarget(name: "CompBarApp")
    ]
)
