use std::{env, fs, path::Path, process::Command};

fn main() {
    let rustc = env::var("RUSTC").expect("RUSTC is set");
    let version = Command::new(rustc)
        .arg("--version")
        .output()
        .expect("rustc runs");
    assert!(version.status.success(), "rustc --version failed");
    let version = String::from_utf8(version.stdout).expect("version is utf-8");
    // The cc crate compiles C at this level and fails without it.
    env::var("OPT_LEVEL").expect("OPT_LEVEL is set");
    let out_dir = env::var("OUT_DIR").expect("OUT_DIR is set");
    // Build scripts run the C compiler from directories under OUT_DIR.
    let build_dir = Path::new(&out_dir).join("build");
    fs::create_dir(&build_dir).expect("OUT_DIR is writable");
    // An assembly file is two jobs, each a child process of the compiler.
    fs::write(build_dir.join("empty.S"), "").expect("OUT_DIR is writable");
    let cc = env::var("CC").expect("CC is set");
    let assembled = Command::new(cc)
        .args(["-c", "empty.S", "-o", "empty.o"])
        .current_dir(&build_dir)
        .output()
        .expect("cc runs");
    assert!(
        assembled.status.success(),
        "cc failed to assemble: {}",
        String::from_utf8_lossy(&assembled.stderr)
    );
    fs::write(
        Path::new(&out_dir).join("version.rs"),
        format!("pub const RUSTC_VERSION: &str = {:?};\n", version.trim()),
    )
    .expect("OUT_DIR is writable");
}
