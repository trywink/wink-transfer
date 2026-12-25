#!/usr/bin/env python3
"""Print a root SwiftPM manifest for a versioned GitHub release asset."""

import argparse
import re
import hashlib
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--local", action="store_true", help="test a ZIP next to the manifest")
    parser.add_argument("version", metavar="VERSION", help="exact Git tag, e.g. 1.0.0 or v1.0.0")
    parser.add_argument("archive", metavar="ZIP", type=Path)
    args = parser.parse_args()
    if not re.fullmatch(r"v?[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?", args.version):
        parser.error("VERSION must be a release tag, e.g. 1.0.0 or v1.0.0-rc.1")
    apple = "CWinkTransfer.xcframework.zip"
    arm = "CWinkTransfer-linux-arm64.artifactbundle.zip"
    x64 = "CWinkTransfer-linux-x86_64.artifactbundle.zip"
    if not args.archive.is_file() or args.archive.name not in (apple, arm, x64):
        parser.error("Expected a CWinkTransfer release archive")

    def target(asset):
        if args.local:
            location = f'path: "{asset}"'
        else:
            path = args.archive.with_name(asset)
            checksum = hashlib.sha256(path.read_bytes()).hexdigest()
            url = f"https://github.com/trywink/wink-transfer/releases/download/{args.version}/{asset}"
            location = f'url: "{url}",\n    checksum: "{checksum}"'
        return f'let native = Target.binaryTarget(\n    name: "CWinkTransfer",\n    {location}\n)'

    if args.local:
        native = target(args.archive.name)
    else:
        native = f"""#if os(Linux) && arch(arm64)
{target(arm)}
#elseif os(Linux) && arch(x86_64)
{target(x64)}
#elseif os(Linux)
#error("WinkTransfer supports Linux on ARM64 and x86_64")
#else
{target(apple)}
#endif"""
    print(f'''// swift-tools-version: 5.9
import PackageDescription

{native}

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
)''')


if __name__ == "__main__":
    main()
