// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PNGExample",
    platforms: [.macOS(.v11)],
    dependencies: [.package(name: "WinkTransfer", path: "../Apple")],
    targets: [
        .executableTarget(
            name: "PNGExample",
            dependencies: [.product(name: "WinkTransfer", package: "WinkTransfer")],
            path: "Sources"
        )
    ]
)
