// swift-tools-version: 5.9
import PackageDescription

#if os(Linux) && arch(arm64)
let native = Target.binaryTarget(
    name: "CWinkTransfer",
    url: "https://github.com/trywink/wink-transfer/releases/download/0.1.5/CWinkTransfer-linux-arm64.artifactbundle.zip",
    checksum: "c897d78c25e9f1e26452cec2f5c1569ab6e19b799073a1ae152d710f329e141e"
)
#elseif os(Linux) && arch(x86_64)
let native = Target.binaryTarget(
    name: "CWinkTransfer",
    url: "https://github.com/trywink/wink-transfer/releases/download/0.1.5/CWinkTransfer-linux-x86_64.artifactbundle.zip",
    checksum: "5a24df74126120687e6cef79358abfa71c27a660601ec39cd8f466c4533d978f"
)
#elseif os(Linux)
#error("WinkTransfer supports Linux on ARM64 and x86_64")
#else
let native = Target.binaryTarget(
    name: "CWinkTransfer",
    url: "https://github.com/trywink/wink-transfer/releases/download/0.1.5/CWinkTransfer.xcframework.zip",
    checksum: "b7458f21459ea40b0fa6fce90ccb940c7529cea2bc46ac66e61ce2784e7afb26"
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
