// swift-tools-version: 5.9
import PackageDescription

#if os(Linux) && arch(arm64)
let native = Target.binaryTarget(
    name: "CWinkTransfer",
    url: "https://github.com/trywink/wink-transfer/releases/download/0.1.3/CWinkTransfer-linux-arm64.artifactbundle.zip",
    checksum: "a606996a48359e0fe59f0ef6ab3b20c316797bbcd3a6cf082af54c6a42c48162"
)
#elseif os(Linux) && arch(x86_64)
let native = Target.binaryTarget(
    name: "CWinkTransfer",
    url: "https://github.com/trywink/wink-transfer/releases/download/0.1.3/CWinkTransfer-linux-x86_64.artifactbundle.zip",
    checksum: "cdb44f2519e8824dcca9f57af5df3c9028321ce05ca12d1363e088292e62a48f"
)
#elseif os(Linux)
#error("WinkTransfer supports Linux on ARM64 and x86_64")
#else
let native = Target.binaryTarget(
    name: "CWinkTransfer",
    url: "https://github.com/trywink/wink-transfer/releases/download/0.1.3/CWinkTransfer.xcframework.zip",
    checksum: "ed41ed0115762f45477dc32bae63dc178ef47d9bc874e2b5d3cc9e42f545dc5b"
)
#endif

let package = Package(
    name: "WinkTransfer",
    platforms: [.iOS(.v13), .macOS(.v11)],
    products: [.library(name: "WinkTransfer", targets: ["WinkTransfer"])],
    targets: [
        native,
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
