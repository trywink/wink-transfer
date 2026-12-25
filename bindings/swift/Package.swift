// swift-tools-version: 5.9
import PackageDescription

#if os(Linux)
import Foundation
#if arch(arm64)
let arch = "arm64"
#elseif arch(x86_64)
let arch = "x86_64"
#else
#error("WinkTransfer supports Linux on ARM64 and x86_64")
#endif
let archive = "Artifacts/CWinkTransfer-linux-\(arch).artifactbundle.zip"
let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let native = FileManager.default.fileExists(atPath: directory.appendingPathComponent(archive).path)
    ? Target.binaryTarget(name: "CWinkTransfer", path: archive)
    : Target.systemLibrary(name: "CWinkTransfer")
#else
let native = Target.binaryTarget(name: "CWinkTransfer", path: "Artifacts/CWinkTransfer.xcframework")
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
        .target(name: "WinkTransferBridge", dependencies: ["CWinkTransfer"]),
        .target(name: "WinkTransfer", dependencies: ["WinkTransferBridge"], exclude: excluded, resources: resources),
        .testTarget(name: "WinkTransferTests", dependencies: ["WinkTransferBridge", "CWinkTransfer"]),
        .testTarget(name: "FileTests", dependencies: ["WinkTransfer"], resources: [.copy("Stripes.png")])
    ]
)
