//! Runs a cargo build script and writes down what it asks for, a line each.
//!
//! `flags` gets rustc's flags, and `env:NAME=value` for a variable of the compile.
//! `links` gets variables for the build scripts of the crates that link this one.
//! Neither path is the same when they are read, so `@OUT_DIR@` stands for OUT_DIR and `@PWD@` for the directory the action runs in.
//!
//! Invoked as:
//!   build_script <script> <clang sysroot> <flags> <links> [<dependency's links> <dependency's OUT_DIR>]...

use std::{
    collections::BTreeMap,
    env,
    error::Error,
    fs,
    os::unix::fs::PermissionsExt,
    path::Path,
    process::{Command, Stdio},
};

/// What one line of a build script's output asks for.
#[derive(Debug, PartialEq)]
enum Request {
    Nothing,
    /// A line of `flags`.
    Compile(String),
    /// A variable for dependents, without the prefix that names this package.
    Dependents {
        key: String,
        value: String,
    },
}

/// Fails on a request that would otherwise go unmet.
fn request(line: &str) -> Result<Request, String> {
    let Some(asked) = line
        .strip_prefix("cargo::")
        .or_else(|| line.strip_prefix("cargo:"))
    else {
        return Ok(Request::Nothing);
    };
    let unmet = || format!("build script printed: {line}");
    let (key, value) = asked.split_once('=').ok_or_else(unmet)?;
    let compile = |flag: &str| Ok(Request::Compile(format!("{flag}{value}")));
    match key {
        "rerun-if-changed" | "rerun-if-env-changed" | "warning" => Ok(Request::Nothing),
        "rustc-cfg" => compile("--cfg="),
        "rustc-check-cfg" => compile("--check-cfg="),
        "rustc-env" => compile("env:"),
        "rustc-link-lib" => compile("-l"),
        "rustc-link-search" => compile("-L"),
        "metadata" => {
            let (key, value) = value.split_once('=').ok_or_else(unmet)?;
            Ok(Request::Dependents {
                key: key.to_owned(),
                value: value.to_owned(),
            })
        }
        _ if key == "error" || key.starts_with("rustc-") => Err(unmet()),
        _ => Ok(Request::Dependents {
            key: key.to_owned(),
            value: value.to_owned(),
        }),
    }
}

/// The `CARGO_CFG_` variables for what `rustc --print=cfg` printed.
fn cfg_variables(printed: &str) -> BTreeMap<String, String> {
    let mut values: BTreeMap<&str, Vec<&str>> = BTreeMap::new();
    for line in printed.lines().filter(|line| *line != "debug_assertions") {
        let (name, value) = match line.split_once('=') {
            Some((name, value)) => (name, Some(value.trim_matches('"'))),
            None => (line, None),
        };
        values.entry(name).or_default().extend(value);
    }
    values
        .into_iter()
        .map(|(name, values)| (variable("CARGO_CFG", name), values.join(",")))
        .collect()
}

fn variable(prefix: &str, name: &str) -> String {
    format!("{prefix}_{name}").to_uppercase().replace('-', "_")
}

fn output(command: &mut Command) -> Result<String, Box<dyn Error>> {
    let output = command.stderr(Stdio::inherit()).output();
    let output = output.map_err(|e| format!("{command:?}: {e}"))?;
    if !output.status.success() {
        return Err(format!("{command:?}: {}", output.status).into());
    }
    Ok(String::from_utf8(output.stdout)?)
}

/// Writes a clang that carries its own flags, as not every script passes CFLAGS on.
fn write_compiler(at: &Path, clang: &str, sysroot: &str, pwd: &str) -> Result<(), Box<dyn Error>> {
    let mut resources = fs::read_dir(format!("{sysroot}/usr/lib/clang"))?;
    let resources = resources.next().ok_or("no clang resources")??.path();
    // Assembly is two jobs, each a child clang; -no-canonical-prefixes makes
    // the child the loader script this one runs.
    // An object would record the directory the action runs in.
    let script = format!(
        "#!/bin/sh\nexec '{clang}' '--sysroot={sysroot}' '-resource-dir={}' \
         '-ffile-prefix-map={pwd}=.' -no-canonical-prefixes \"$@\"\n",
        resources.display()
    );
    fs::write(at, script)?;
    fs::set_permissions(at, fs::Permissions::from_mode(0o755))?;
    Ok(())
}

fn main() -> Result<(), Box<dyn Error>> {
    let args: Vec<String> = env::args().skip(1).collect();
    let [script, sysroot, flags, links, dependencies @ ..] = args.as_slice() else {
        return Err("too few arguments".into());
    };
    let pwd = env::current_dir()?;
    let pwd = pwd.to_str().ok_or("working directory is not utf-8")?;
    let absolute = |name: &str| env::var(name).map(|path| format!("{pwd}/{path}"));

    let rustc = absolute("RUSTC")?;
    let out_dir = absolute("OUT_DIR")?;
    let manifest_dir = absolute("CARGO_MANIFEST_DIR")?;
    let compiler = Path::new(pwd).join("clang.sh");
    write_compiler(
        &compiler,
        &absolute("CC")?,
        &format!("{pwd}/{sysroot}"),
        pwd,
    )?;
    fs::create_dir_all(&out_dir)?;

    let target = env::var("TARGET")?;
    let cfg = output(Command::new(&rustc).args(["--print=cfg", "--target", &target]))?;
    let mut run = Command::new(format!("{pwd}/{script}"));
    run.current_dir(&manifest_dir)
        .envs(cfg_variables(&cfg))
        .env("AR", absolute("AR")?)
        .env("CARGO_MANIFEST_DIR", &manifest_dir)
        .env("CC", &compiler)
        .env("CXX", &compiler)
        .env("OUT_DIR", &out_dir)
        .env("RUSTC", &rustc);
    if let Ok(cargo) = absolute("CARGO") {
        run.env("CARGO", cargo);
    }
    for [links, out_dir] in dependencies.as_chunks().0 {
        let given = fs::read_to_string(links)?
            .replace("@OUT_DIR@", &format!("{pwd}/{out_dir}"))
            .replace("@PWD@", pwd);
        run.envs(given.lines().filter_map(|line| line.split_once('=')));
    }

    let package = env::var("CARGO_MANIFEST_LINKS").ok();
    let (mut for_compile, mut for_dependents) = (String::new(), String::new());
    let printed = output(&mut run)?
        .replace(&out_dir, "@OUT_DIR@")
        .replace(pwd, "@PWD@");
    for line in printed.lines() {
        match (request(line)?, &package) {
            (Request::Compile(line), _) => for_compile += &format!("{line}\n"),
            (Request::Dependents { key, value }, Some(package)) => {
                let name = variable(&format!("DEP_{package}"), &key);
                for_dependents += &format!("{name}={value}\n");
            }
            (Request::Dependents { .. }, None) | (Request::Nothing, _) => {}
        }
    }
    fs::write(flags, for_compile)?;
    fs::write(links, for_dependents)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn compile(line: &str) -> Result<Request, String> {
        Ok(Request::Compile(line.to_owned()))
    }

    #[test]
    fn requests_of_the_compile_become_flags() {
        assert_eq!(request("cargo:rustc-cfg=a=\"b\""), compile("--cfg=a=\"b\""));
        assert_eq!(request("cargo::rustc-cfg=a"), compile("--cfg=a"));
        assert_eq!(
            request("cargo::rustc-check-cfg=cfg(a)"),
            compile("--check-cfg=cfg(a)")
        );
        assert_eq!(request("cargo:rustc-env=A=b=c"), compile("env:A=b=c"));
        assert_eq!(
            request("cargo:rustc-link-lib=static=a"),
            compile("-lstatic=a")
        );
        assert_eq!(
            request("cargo:rustc-link-search=native=@OUT_DIR@"),
            compile("-Lnative=@OUT_DIR@")
        );
    }

    #[test]
    fn other_keys_are_for_dependents() {
        let include = Ok(Request::Dependents {
            key: "include".to_owned(),
            value: "a=b".to_owned(),
        });
        assert_eq!(request("cargo:include=a=b"), include);
        assert_eq!(request("cargo::metadata=include=a=b"), include);
    }

    #[test]
    fn what_asks_nothing_of_the_build_is_passed_over() {
        for line in [
            "compiling a.c",
            "cargo:rerun-if-changed=a",
            "cargo:warning=a",
        ] {
            assert_eq!(request(line), Ok(Request::Nothing), "{line}");
        }
    }

    #[test]
    fn unmet_requests_fail() {
        for line in ["cargo:rustc-link-arg=-s", "cargo::error=a", "cargo:a"] {
            assert!(request(line).is_err(), "{line}");
        }
    }

    #[test]
    fn cfgs_become_variables() {
        let printed = "debug_assertions\ntarget_feature=\"a\"\ntarget_feature=\"b\"\n\
                       target_has_atomic\ntarget_has_atomic=\"8\"\nunix\n";
        let expected = [
            ("CARGO_CFG_TARGET_FEATURE", "a,b"),
            ("CARGO_CFG_TARGET_HAS_ATOMIC", "8"),
            ("CARGO_CFG_UNIX", ""),
        ];
        assert_eq!(
            cfg_variables(printed),
            expected
                .map(|(name, value)| (name.to_owned(), value.to_owned()))
                .into()
        );
    }

    #[test]
    fn variables_are_named_as_cargo_names_them() {
        assert_eq!(variable("DEP_a-b", "lib-dir"), "DEP_A_B_LIB_DIR");
    }
}
