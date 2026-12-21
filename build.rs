fn main() {
    // The classic arm64 lazy-binding layout can leave the Mach-O string table
    // misaligned. Use chained fixups for the standalone macOS dylib only.
    if std::env::var("TARGET").as_deref() == Ok("aarch64-apple-darwin") {
        println!("cargo:rustc-cdylib-link-arg=-Wl,-fixup_chains");
    }
}
