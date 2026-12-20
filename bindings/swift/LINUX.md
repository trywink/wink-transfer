# Swift on Linux

**Source only.** The Linux package links the Rust library through its C interface. The release XCFramework and the optional ImageIO and AVFoundation conversions are specific to Apple platforms. Tested with Swift 6.4 on Linux ARM64.

From the repository root, build the shared library and run the file and bridge tests.

```sh
CARGO_TARGET_DIR="$PWD/target-linux" cargo build --locked --release
lib="$PWD/target-linux/release"
export LD_LIBRARY_PATH="$lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
swift test --package-path bindings/swift -Xlinker "-L$lib"
```

For a local checkout next to your app, use `.package(name: "WinkTransfer", path: "../wink-transfer/bindings/swift")` and `.product(name: "WinkTransfer", package: "WinkTransfer")`. Pass the library search path when building your app and make `libwink_transfer.so` available at runtime.
