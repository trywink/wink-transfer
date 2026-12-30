"""Check the complete distribution before preparing the final SwiftPM tag."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import zipfile

from macos_jni import DYLIB, verify_macos_jar


PLATFORMS = ("linux-arm64", "linux-x86_64", "macos-arm64", "macos-x86_64")
XC = "CWinkTransfer.xcframework.zip"
SWIFT = "WinkTransfer-SwiftPM.zip"
LINUX = {"aarch64": "CWinkTransfer-linux-arm64.artifactbundle.zip",
         "x86_64": "CWinkTransfer-linux-x86_64.artifactbundle.zip"}


def check(ok, message):
    if not ok:
        raise SystemExit(message)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify_zip(path, required):
    with zipfile.ZipFile(path) as archive:
        check(archive.testzip() is None, f"Corrupt archive: {path}")
        for name in required:
            check(archive.getinfo(name).file_size > 0, f"Empty {name} in {path}")
        for name in ("LICENSE", "THIRD_PARTY_NOTICES.md"):
            key = "META-INF/" + name if path.suffix in (".jar", ".aar") else name
            if path.name in LINUX.values():
                key = "CWinkTransfer.artifactbundle/" + name
            if path.name != XC:
                check(archive.read(key) == Path(name).read_bytes(), f"Stale {key} in {path}")


def assemble(dist, version):
    check(re.fullmatch(r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}", version), "Invalid version")
    check(digest(Path("Cargo.lock")) in Path("THIRD_PARTY_NOTICES.md").read_text(),
          "Review notices after changing Cargo.lock")
    web = f"wink-transfer-web-{version}.tgz"
    android = f"wink-transfer-android-{version}.aar"
    jars = {p: f"wink-transfer-{version}-{p}.jar" for p in PLATFORMS}
    required = {XC, SWIFT, web, android, *jars.values(), *LINUX.values()}
    difference = required.symmetric_difference(p.name for p in dist.iterdir())
    check(not difference, f"Missing or unexpected release assets: {sorted(difference)}")
    verify_zip(dist / XC, [f"CWinkTransfer.xcframework/{p}/libwink_transfer.a"
                           for p in ("ios-arm64", "ios-arm64-simulator", "ios-arm64_x86_64-maccatalyst",
                                     "macos-arm64_x86_64")])
    prefix = "CWinkTransfer.artifactbundle/"
    for machine, name in LINUX.items():
        verify_zip(dist / name, [prefix + f for f in ("info.json", "libwink_transfer.a",
                                                      "include/wink_transfer.h", "include/module.modulemap")])
        with zipfile.ZipFile(dist / name) as package:
            info = json.loads(package.read(prefix + "info.json"))["artifacts"]["CWinkTransfer"]
            check(info["version"] == version and info["type"] == "staticLibrary", name)
            check(info["variants"][0]["supportedTriples"] == [f"{machine}-unknown-linux-gnu"], name)
            check(package.read(prefix + "include/wink_transfer.h") == Path("include/wink_transfer.h").read_bytes(),
                  f"Stale header in {name}")
    sources = sorted(path for pattern in ("*.swift", "*.xcprivacy")
                     for path in Path("bindings/swift/Sources").rglob(pattern))
    verify_zip(dist / SWIFT, ["Package.swift", XC, *(str(path) for path in sources)])
    with zipfile.ZipFile(dist / SWIFT) as package:
        for source in sources:
            check(package.read(str(source)) == source.read_bytes(), f"Stale Swift source: {source}")
        check(package.read(XC) == (dist / XC).read_bytes(), "Local and remote XCFrameworks differ")
    verify_zip(dist / android, ["classes.jar", "AndroidManifest.xml",
                                "jni/arm64-v8a/libwink_transfer_jni.so"])
    for platform, jar in jars.items():
        if platform.startswith("macos-"):
            verify_macos_jar(dist / jar, platform)
            native = DYLIB
        else:
            native = "dev/trywink/transfer/native/libwink_transfer_jni.so"
        verify_zip(dist / jar, ["dev/trywink/transfer/WinkTransfer.class", native])
    with tarfile.open(dist / web, "r:gz") as tgz:
        info = json.load(tgz.extractfile("package/package.json"))
        check(info["version"] == version and info["name"] == "@trywink/transfer", "Wrong web package")
        for name in ("index.mjs", "index.d.mts", "internal/wink.mjs", "wink_transfer.wasm",
                     "internal/mediabunny.min.mjs", "internal/mediabunny.LICENSE",
                     "internal/mediabunny.SOURCE.md", "example.html", "example.worker.mjs"):
            check(tgz.getmember("package/" + name).size > 0, f"Empty {name}")
        for name in ("LICENSE", "THIRD_PARTY_NOTICES.md"):
            check(tgz.extractfile("package/" + name).read() == Path(name).read_bytes(), name)
    manifest = subprocess.check_output([sys.executable, "scripts/release/swift-manifest.py",
                                        version, str(dist / XC)], text=True)
    for asset in (XC, *LINUX.values()):
        check(digest(dist / asset) in manifest, f"SwiftPM checksum mismatch: {asset}")
    with Path("Package.swift").open("x") as output:
        output.write(manifest)
    for name in ("LICENSE", "THIRD_PARTY_NOTICES.md"):
        shutil.copyfile(name, dist / name)
    sums = "".join(f"{digest(p)}  {p.name}\n" for p in sorted(dist.iterdir()))
    (dist / "SHA256SUMS").write_text(sums)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("version")
    cli.add_argument("dist", type=Path)
    args = cli.parse_args()
    assemble(args.dist, args.version)
