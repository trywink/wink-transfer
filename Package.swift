// swift-tools-version: 5.9
import PackageDescription

#if os(Linux) && arch(arm64)
let native = Target.binaryTarget(
    name: "CWinkTransfer",
    url: "https://github.com/trywink/wink-transfer/releases/download/0.1.2/CWinkTransfer-linux-arm64.artifactbundle.zip",
    checksum: "6e1728985c1c95d40d2eaa87228c829507b1dcd98abfd388109629ef61402a55"
)
#elseif os(Linux) && arch(x86_64)
let native = Target.binaryTarget(
    name: "CWinkTransfer",
    url: "https://github.com/trywink/wink-transfer/releases/download/0.1.2/CWinkTransfer-linux-x86_64.artifactbundle.zip",
    checksum: "b33a8f96ae90c6db1d052a7c4def716f8447a9316d3f2df9f03a7846b5eb7ace"
)
#elseif os(Linux)
#error("WinkTransfer supports Linux on ARM64 and x86_64")
#else
let native = Target.binaryTarget(
    name: "CWinkTransfer",
    url: "https://github.com/trywink/wink-transfer/releases/download/0.1.2/CWinkTransfer.xcframework.zip",
    checksum: "0779374879c46e08518a93e4abd5293d4d135a1d5cd110f4deed5884bc938390"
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
