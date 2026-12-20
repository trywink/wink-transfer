// swift-tools-version: 5.9
import PackageDescription

#if os(Linux)
let native = Target.systemLibrary(name: "CWinkTransfer")
#else
let native = Target.binaryTarget(name: "CWinkTransfer", path: "Artifacts/CWinkTransfer.xcframework")
#endif

let package = Package(
    name: "WinkTransfer",
    platforms: [.iOS(.v13), .macOS(.v11)],
    products: [.library(name: "WinkTransfer", targets: ["WinkTransfer"])],
    targets: [
        native,
        .target(name: "WinkTransferBridge", dependencies: ["CWinkTransfer"]),
        .target(name: "WinkTransfer", dependencies: ["WinkTransferBridge"]),
        .testTarget(name: "WinkTransferTests", dependencies: ["WinkTransferBridge", "CWinkTransfer"]),
        .testTarget(name: "FileTests", dependencies: ["WinkTransfer"], resources: [.copy("Stripes.png")])
    ]
)
