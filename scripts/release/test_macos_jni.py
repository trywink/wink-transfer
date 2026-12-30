"""Regression tests for the Mach-O metadata in the two macOS JVM packages."""
from io import BytesIO
from struct import pack
import unittest
import zipfile

from macos_jni import verify_macos_jar


ARM64 = 0x0100000C
X86_64 = 0x01000007
RESOURCE = "dev/trywink/transfer/native/libwink_transfer_jni.dylib"


def dylib(cpu, *commands):
    body = b"".join(commands)
    return pack("<8I", 0xFEEDFACF, cpu, 0, 6, len(commands), len(body), 0, 0) + body


def build_version(minos=0x0B0000, sdk=0x0F0500, platform=1):
    return pack("<8I", 0x32, 32, platform, minos, sdk, 1, 3, 0x010000)


def jar(data, resource=RESOURCE):
    stream = BytesIO()
    with zipfile.ZipFile(stream, "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr(resource, data)
    return stream


class MacJniTests(unittest.TestCase):
    def test_both_classifiers_with_newer_sdk(self):
        uuid = pack("<II16x", 0x1B, 24)
        for cpu, classifier in ((ARM64, "macos-arm64"), (X86_64, "macos-x86_64")):
            with self.subTest(classifier=classifier):
                verify_macos_jar(jar(dylib(cpu, uuid, build_version())), classifier)

    def test_host_version_instead_of_deployment_target(self):
        command = build_version(minos=0x0F0000, sdk=0x0B0000)
        for cpu, classifier in ((ARM64, "macos-arm64"), (X86_64, "macos-x86_64")):
            with self.subTest(classifier=classifier):
                with self.assertRaisesRegex(SystemExit, rf"{classifier}.*15\.0\.0, expected 11\.0\.0"):
                    verify_macos_jar(jar(dylib(cpu, command)), classifier)

    def test_exact_target_including_minor_and_patch(self):
        for version in (0x0A0F00, 0x0B0001, 0x0B0100):
            with self.subTest(version=version), self.assertRaisesRegex(SystemExit, "expected 11.0.0"):
                verify_macos_jar(jar(dylib(ARM64, build_version(version))), "macos-arm64")

    def test_legacy_macos_command(self):
        legacy = pack("<4I", 0x24, 16, 0x0B0000, 0x0F0000)
        verify_macos_jar(jar(dylib(X86_64, legacy)), "macos-x86_64")

    def test_wrong_architecture_or_platform(self):
        with self.assertRaisesRegex(SystemExit, "CPU type"):
            verify_macos_jar(jar(dylib(X86_64, build_version())), "macos-arm64")
        with self.assertRaisesRegex(SystemExit, "platform"):
            verify_macos_jar(jar(dylib(ARM64, build_version(platform=2))), "macos-arm64")

    def test_wrong_resource_path(self):
        with self.assertRaisesRegex(SystemExit, "libwink_transfer_jni.dylib"):
            verify_macos_jar(jar(dylib(ARM64, build_version()), "other.dylib"), "macos-arm64")

    def test_duplicate_resource(self):
        data = dylib(ARM64, build_version())
        stream = jar(data)
        with zipfile.ZipFile(stream, "a") as archive, self.assertWarns(UserWarning):
            archive.writestr(RESOURCE, data)
        with self.assertRaisesRegex(SystemExit, "exactly one"):
            verify_macos_jar(stream, "macos-arm64")

    def test_missing_ambiguous_or_malformed_metadata(self):
        command = build_version()
        for data in (b"bad", bytes(32), dylib(ARM64), dylib(ARM64, command, command),
                     dylib(ARM64, command)[:-1], dylib(ARM64, pack("<II", 0x32, 8)),
                     dylib(ARM64, command, pack("<II", 0x1B, 0)),
                     dylib(ARM64, pack("<6I", 0x32, 24, 1, 0x0B0000, 0x0F0000, 1))):
            with self.subTest(data=data), self.assertRaises(SystemExit):
                verify_macos_jar(jar(data), "macos-arm64")


if __name__ == "__main__":
    unittest.main()
