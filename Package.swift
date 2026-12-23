// swift-tools-version: 5.9
import PackageDescription

#if os(Linux) && arch(arm64)
let native = Target.binaryTarget(
    name: "CWinkTransfer",
    url: "https://github.com/trywink/wink-transfer/releases/download/0.1.4/CWinkTransfer-linux-arm64.artifactbundle.zip",
    checksum: "be81d7393cc64e27df2053659558debec9d5ad4d0c22878e31f1ac05eab3fd97"
)
#elseif os(Linux) && arch(x86_64)
let native = Target.binaryTarget(
    name: "CWinkTransfer",
    url: "https://github.com/trywink/wink-transfer/releases/download/0.1.4/CWinkTransfer-linux-x86_64.artifactbundle.zip",
    checksum: "8aef6f763f3116420a7cc5b202a453642a7288d83a7b17aed25d366d24e881e7"
)
#elseif os(Linux)
#error("WinkTransfer supports Linux on ARM64 and x86_64")
#else
let native = Target.binaryTarget(
    name: "CWinkTransfer",
    url: "https://github.com/trywink/wink-transfer/releases/download/0.1.4/CWinkTransfer.xcframework.zip",
    checksum: "d101585b0dab75c704599f8dd4fa3c9e44def91cda289feef063e6031301b4cf"
)
#endif

// Apple reads the privacy manifest from the app's resources. Linux has no use for it.
#if os(Linux)
let resources: [Resource] = [], excluded = ["PrivacyInfo.xcprivacy"]
#else
let resources: [Resource] = [.process("PrivacyInfo.xcprivacy")], excluded: [String] = []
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
            path: "bindings/swift/Sources/WinkTransfer",
            exclude: excluded,
            resources: resources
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
