#!/usr/bin/env python3
"""Print a root SwiftPM manifest for a versioned GitHub release asset."""

import argparse
import json
import re
import subprocess
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--local", action="store_true", help="test a ZIP next to the manifest")
    parser.add_argument("version", metavar="VERSION", help="exact Git tag, e.g. 1.0.0 or v1.0.0")
    parser.add_argument("archive", metavar="ZIP", type=Path)
    args = parser.parse_args()
    if not re.fullmatch(r"v?[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?", args.version):
        parser.error("VERSION must be a release tag, e.g. 1.0.0 or v1.0.0-rc.1")
    asset = "CWinkTransfer.xcframework.zip"
    if args.archive.name != asset or not args.archive.is_file():
        parser.error(f"ZIP must point to an existing {asset}")
    checksum = subprocess.check_output(
        ["swift", "package", "compute-checksum", str(args.archive.resolve())], text=True
    ).strip()
    if not re.fullmatch("[0-9a-f]{64}", checksum):
        parser.error("invalid SwiftPM checksum")
    url = f"https://github.com/trywink/wink-transfer/releases/download/{args.version}/{asset}"
    binary = f'url: "{url}",\n            checksum: "{checksum}"'
    excludes = ["Apple/Tests", "Apple/Sources/Files"]
    if args.local:
        binary = f'path: "{asset}"'
    else:
        excludes.extend(["Apple/Package.swift", "README.md",
                         "build-xcframework.sh", "module.modulemap", "smoke.swift"])
    exclusions = json.dumps(excludes)
    print(f'''// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WinkTransfer",
    platforms: [.iOS(.v13), .macOS(.v11)],
    products: [.library(name: "WinkTransfer", targets: ["WinkTransfer"])],
    targets: [
        .binaryTarget(
            name: "CWinkTransfer",
            {binary}
        ),
        .target(
            name: "WinkTransferBridge",
            dependencies: ["CWinkTransfer"],
            path: "bindings/swift",
            exclude: {exclusions},
            sources: ["WinkTransfer.swift", "Apple/Sources/WinkTransfer/NativeMedia.swift"]
        ),
        .target(
            name: "WinkTransfer",
            dependencies: ["WinkTransferBridge"],
            path: "bindings/swift/Apple/Sources/Files"
        ),
        .testTarget(
            name: "WinkTransferTests",
            dependencies: ["WinkTransferBridge"],
            path: "bindings/swift/Apple/Tests/WinkTransferTests"
        ),
        .testTarget(
            name: "FileTests",
            dependencies: ["WinkTransfer"],
            path: "bindings/swift/Apple/Tests/FileTests",
            resources: [.copy("Stripes.png")]
        )
    ]
)''')


if __name__ == "__main__":
    main()
