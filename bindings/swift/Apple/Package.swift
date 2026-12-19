// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "WinkTransfer", platforms: [.iOS(.v13), .macOS(.v11)], products: [.library(name: "WinkTransfer", targets: ["WinkTransfer"])], targets: [.binaryTarget(name: "CWinkTransfer", path: "Artifacts/CWinkTransfer.xcframework"), .target(name: "WinkTransfer", dependencies: ["CWinkTransfer"]), .testTarget(name: "WinkTransferTests", dependencies: ["WinkTransfer"])])
