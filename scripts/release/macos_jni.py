"""Check the deployment target recorded in a Mac JAR, without loading the JNI library."""
import argparse
import struct
import zipfile


DYLIB = "dev/trywink/transfer/native/libwink_transfer_jni.dylib"
CPU_TYPES = {"macos-arm64": 0x0100000C, "macos-x86_64": 0x01000007}
TARGET = (11, 0, 0)

# mach-o/loader.h. Each classifier ships one little-endian 64-bit dylib.
MH_MAGIC_64 = 0xFEEDFACF
MH_DYLIB = 6
LC_VERSION_MIN_MACOSX = 0x24
LC_BUILD_VERSION = 0x32
PLATFORM_MACOS = 1


def load_commands(data, classifier):
    if len(data) < 32:
        raise ValueError("truncated Mach-O header")
    magic, cpu, _, kind, count, size, _, _ = struct.unpack_from("<8I", data)
    if magic != MH_MAGIC_64 or kind != MH_DYLIB:
        raise ValueError("expected a thin 64-bit Mach-O dylib")
    if cpu != CPU_TYPES[classifier]:
        raise ValueError(f"wrong CPU type {cpu:#x} for {classifier}")

    offset = 32
    end = offset + size
    if end > len(data):
        raise ValueError("truncated Mach-O load commands")
    for _ in range(count):
        if offset + 8 > end:
            raise ValueError("truncated Mach-O load command")
        command, length = struct.unpack_from("<II", data, offset)
        if length < 8 or length % 8 or offset + length > end:
            raise ValueError(f"invalid Mach-O load command size {length}")
        yield command, memoryview(data)[offset:offset + length]
        offset += length
    if offset != end:
        raise ValueError("inconsistent Mach-O load command count")


def deployment_target(data, classifier):
    minimum = None
    for command, payload in load_commands(data, classifier):
        if command not in (LC_BUILD_VERSION, LC_VERSION_MIN_MACOSX):
            continue
        if minimum is not None:
            raise ValueError("multiple deployment targets")
        if command == LC_BUILD_VERSION:
            if len(payload) < 24:
                raise ValueError("truncated LC_BUILD_VERSION")
            platform, minimum, _sdk, tools = struct.unpack_from("<4I", payload, 8)
            if len(payload) != 24 + tools * 8:
                raise ValueError("invalid LC_BUILD_VERSION tool count")
            if platform != PLATFORM_MACOS:
                raise ValueError(f"expected macOS, got platform {platform}")
        else:
            if len(payload) != 16:
                raise ValueError("invalid LC_VERSION_MIN_MACOSX")
            minimum, _sdk = struct.unpack_from("<II", payload, 8)
    if minimum is None:
        raise ValueError("missing macOS deployment target")
    return minimum >> 16, (minimum >> 8) & 255, minimum & 255


def verify_macos_jar(path, classifier):
    location = f"{path}!{DYLIB} ({classifier})"
    try:
        with zipfile.ZipFile(path) as jar:
            if jar.namelist().count(DYLIB) != 1:
                raise ValueError("expected exactly one JNI library at this path")
            target = deployment_target(jar.read(DYLIB), classifier)
        if target != TARGET:
            actual = ".".join(map(str, target))
            expected = ".".join(map(str, TARGET))
            raise ValueError(f"deployment target macOS {actual}, expected {expected}")
    except (OSError, zipfile.BadZipFile, ValueError) as error:
        raise SystemExit(f"{location}: {error}") from error


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("classifier", choices=CPU_TYPES)
    cli.add_argument("jar")
    args = cli.parse_args()
    verify_macos_jar(args.jar, args.classifier)
