// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TransferConformance",
    platforms: [.macOS(.v11), .iOS(.v13)],
    dependencies: [.package(name: "WinkTransfer", path: Context.environment["WINK_SWIFT_PACKAGE"] ?? "../../../bindings/swift")],
    targets: [
        .executableTarget(
            name: "TransferConformance",
            dependencies: [.product(name: "WinkTransfer", package: "WinkTransfer")],
            path: "Sources"
        )
    ]
)
