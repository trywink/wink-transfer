//! Tests always unwind, whatever the profile says. An example uses the release
//! profile, so this stops a native release whose panics would close the app.
fn main() {
    assert!(std::panic::catch_unwind(|| panic!("expected by this check")).is_err());
    println!("Panics are contained");
}
