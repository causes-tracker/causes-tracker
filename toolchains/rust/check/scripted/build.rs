use std::{env, fs, path::Path, process::Command};

fn main() {
    let rustc = env::var("RUSTC").expect("RUSTC is set");
    let version = Command::new(rustc)
        .arg("--version")
        .output()
        .expect("rustc runs");
    assert!(version.status.success(), "rustc --version failed");
    let version = String::from_utf8(version.stdout).expect("version is utf-8");
    let os = env::var("CARGO_CFG_TARGET_OS").expect("CARGO_CFG_TARGET_OS is set");
    assert_eq!(os, "linux");
    // The cc crate compiles C at this level and fails without it.
    env::var("OPT_LEVEL").expect("OPT_LEVEL is set");
    let out_dir = env::var("OUT_DIR").expect("OUT_DIR is set");
    // Build scripts run the C compiler from directories under OUT_DIR.
    let build_dir = Path::new(&out_dir).join("build");
    fs::create_dir(&build_dir).expect("OUT_DIR is writable");
    // An assembly file is two jobs, each a child process of the compiler.
    fs::write(build_dir.join("empty.S"), "nop\n").expect("OUT_DIR is writable");
    let cc = env::var("CC").expect("CC is set");
    let assembled = Command::new(cc)
        .args(["-g", "-c", "empty.S", "-o", "empty.o"])
        .current_dir(&build_dir)
        .output()
        .expect("cc runs");
    assert!(
        assembled.status.success(),
        "cc failed to assemble: {}",
        String::from_utf8_lossy(&assembled.stderr)
    );
    // The directory differs from one build to the next, so an object that
    // records it does too.
    let object = fs::read(build_dir.join("empty.o")).expect("cc wrote empty.o");
    assert!(
        !object
            .windows(out_dir.len())
            .any(|bytes| bytes == out_dir.as_bytes()),
        "the object records {out_dir}"
    );
    fs::write(
        Path::new(&out_dir).join("version.rs"),
        format!("pub const RUSTC_VERSION: &str = {:?};\n", version.trim()),
    )
    .expect("OUT_DIR is writable");
    println!("cargo::rustc-check-cfg=cfg(scripted)");
    println!("cargo:rustc-cfg=scripted");
    println!("cargo:rustc-env=VERSION_RS={out_dir}/version.rs");
}
