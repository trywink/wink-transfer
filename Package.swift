// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WinkTransfer",
    platforms: [.iOS(.v13), .macOS(.v11)],
    products: [.library(name: "WinkTransfer", targets: ["WinkTransfer"])],
    targets: [
        .binaryTarget(
            name: "CWinkTransfer",
            url: "https://github.com/trywink/wink-transfer/releases/download/0.1.0/CWinkTransfer.xcframework.zip",
            checksum: "daee19512e1beee103aef7e9bde9f52cfc01edf1850197d42d5e591bef8b0686"
        ),
        .target(
            name: "WinkTransferBridge",
            dependencies: ["CWinkTransfer"],
            path: "bindings/swift/Sources/WinkTransferBridge"
        ),
        .target(
            name: "WinkTransfer",
            dependencies: ["WinkTransferBridge"],
            path: "bindings/swift/Sources/WinkTransfer"
        ),
        .testTarget(
            name: "WinkTransferTests",
            dependencies: ["WinkTransferBridge", "CWinkTransfer"],
            path: "bindings/swift/Tests/WinkTransferTests"
        ),
        .testTarget(
            name: "FileTests",
            dependencies: ["WinkTransfer"],
            path: "bindings/swift/Tests/FileTests",
            resources: [.copy("Stripes.png")]
        )
    ]
)
