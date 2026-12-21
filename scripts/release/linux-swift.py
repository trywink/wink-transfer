"""Package the host's Linux static library for SwiftPM (SE-0482)."""
import argparse
import json
from pathlib import Path
import platform
import subprocess
import tempfile
import zipfile


def build(out, version, arch, library):
    machine = {"arm64": "aarch64", "x86_64": "x86_64"}[arch]
    if platform.system() != "Linux" or platform.machine() != machine:
        raise SystemExit(f"Build on Linux {machine}")
    variant = {
        "path": "libwink_transfer.a",
        "supportedTriples": [f"{machine}-unknown-linux-gnu"],
        "staticLibraryMetadata": {
            "headerPaths": ["include"],
            "moduleMapPath": "include/module.modulemap",
        },
    }
    artifact = {"type": "staticLibrary", "version": version, "variants": [variant]}
    manifest = {"schemaVersion": "1.0", "artifacts": {"CWinkTransfer": artifact}}
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out) as work:
        stripped = Path(work) / library.name
        subprocess.run(["strip", "--strip-debug", "-o", stripped, library], check=True)
        files = {
            "info.json": json.dumps(manifest, indent=2).encode(),
            "include/wink_transfer.h": Path("include/wink_transfer.h").read_bytes(),
            "include/module.modulemap": b'module CWinkTransfer { header "wink_transfer.h" export * }\n',
            "libwink_transfer.a": stripped.read_bytes(),
            "LICENSE": Path("LICENSE").read_bytes(),
            "THIRD_PARTY_NOTICES.md": Path("THIRD_PARTY_NOTICES.md").read_bytes(),
        }
        archive = Path(work) / f"CWinkTransfer-linux-{arch}.artifactbundle.zip"
        with zipfile.ZipFile(archive, "w") as bundle:
            for name, data in files.items():
                entry = zipfile.ZipInfo(f"CWinkTransfer.artifactbundle/{name}")
                entry.external_attr = 0o100644 << 16
                bundle.writestr(entry, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
        archive.replace(out / archive.name)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("out", type=Path)
    cli.add_argument("version")
    cli.add_argument("arch", choices=("arm64", "x86_64"))
    cli.add_argument("library", type=Path)
    args = cli.parse_args()
    build(args.out, args.version, args.arch, args.library)
