# Swift integration

Run `./build-xcframework.sh` before adding the Apple subdirectory as a local Swift Package dependency. The script builds the locked Rust static library for iOS arm64, iOS Simulator arm64 and macOS arm64 with `cargo -j2`, then creates `Artifacts/CWinkTransfer.xcframework`. Requires Xcode and those three installed Rust targets. No simulator is booted or modified. Run `swift test` in Apple afterward.

`WinkTransfer.compress(kind:input:audio:output:)` takes file URLs and creates a new packet file. `decompress(_:to:)` creates a new directory containing `main` and optionally `audio`, returning the kind. Both pass only UTF-8 paths to Rust; the adapter never reads or copies asset contents. Rust performs validation, I/O and processing and refuses existing destinations (native status 7; I/O status 6). URLs must be absolute local file URLs without NUL and point into application-controlled directories. Remote URLs and content URIs are unsupported. For existing frontend objects, Data overloads borrow their bytes synchronously with withUnsafeBytes; compress(kind:borrowed:audio:) also accepts scoped UnsafeRawBufferPointer values. Neither retains input pointers. Returned Data takes native output ownership with a custom deallocator calling wt_free exactly once. Foundation may inline tiny Data values and release the native allocation immediately.

`pack` and `unpack` remain legacy in-memory APIs. Kind 0 is opaque bytes, 1 PNG, 2 audio, 3 video with optional separate audio. Native ABI version remains 1 with additive path exports.

## Linux smoke

From the Rust crate directory, with Swift installed:

```sh
CARGO_TARGET_DIR=target-linux cargo build --locked --release -j2
swiftc -I bindings/swift bindings/swift/WinkTransfer.swift bindings/swift/smoke.swift -L target-linux/release -lwink_transfer -o target-linux/swift-smoke
LD_LIBRARY_PATH="$PWD/target-linux/release${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" target-linux/swift-smoke
```

The module map references the crate header directly. Linux SwiftPM cannot consume Apple's XCFramework binary target; use the commands above. Linux commands are documented, not executed on this macOS host.
