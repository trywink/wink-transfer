// swift-tools-version: 5.9
import PackageDescription

#if os(Linux) && arch(arm64)
let native = Target.binaryTarget(
    name: "CWinkTransfer",
    url: "https://github.com/trywink/wink-transfer/releases/download/0.1.6/CWinkTransfer-linux-arm64.artifactbundle.zip",
    checksum: "54ce9d7fc601e119a5eb02648efafa873393cd3a67f3995741dc2903ccb83fd1"
)
#elseif os(Linux) && arch(x86_64)
let native = Target.binaryTarget(
    name: "CWinkTransfer",
    url: "https://github.com/trywink/wink-transfer/releases/download/0.1.6/CWinkTransfer-linux-x86_64.artifactbundle.zip",
    checksum: "492f5370f9297b3e61d3ea2024a6522387ead7e88e5bf4460e4c3bbdf76d98ec"
)
#elseif os(Linux)
#error("WinkTransfer supports Linux on ARM64 and x86_64")
#else
let native = Target.binaryTarget(
    name: "CWinkTransfer",
    url: "https://github.com/trywink/wink-transfer/releases/download/0.1.6/CWinkTransfer.xcframework.zip",
    checksum: "9e305cf80fb87193be4168070fbc76db971ace1009ea6e15b461e8cd3caad339"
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
    platforms: [.iOS(.v13), .macOS(.v11), .macCatalyst(.v14)],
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
