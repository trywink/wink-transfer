// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WinkTransfer",
    platforms: [.iOS(.v13), .macOS(.v11)],
    products: [.library(name: "WinkTransfer", targets: ["WinkTransfer"])],
    targets: [
        .binaryTarget(name: "CWinkTransfer", path: "Artifacts/CWinkTransfer.xcframework"),
        .target(name: "WinkTransferBridge", dependencies: ["CWinkTransfer"], path: "Sources/WinkTransfer"),
        .target(name: "WinkTransfer", dependencies: ["WinkTransferBridge"], path: "Sources/Files"),
        .testTarget(name: "WinkTransferTests", dependencies: ["WinkTransferBridge", "CWinkTransfer"]),
        .testTarget(name: "FileTests", dependencies: ["WinkTransfer"], resources: [.copy("Stripes.png")])
    ]
)
