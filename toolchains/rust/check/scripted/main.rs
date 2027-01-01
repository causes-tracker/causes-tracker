#[cfg(scripted)]
include!(env!("VERSION_RS"));

fn main() {
    println!("built by {RUSTC_VERSION}");
}
