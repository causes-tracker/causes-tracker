# Rust crates, each compiled by one rustc.
# The outputs run on the musl worker: binaries are static, and proc macros link
# the runtime that rustc itself runs on.

_TARGET = "x86_64-unknown-linux-musl"

# The loader scripts that start clang and lld run dirname.
_PATH = "/bin"

# The rustc component tree with the std component's lib/rustlib/<target>/lib
# laid over it, where rustc looks for core, alloc and std, and the cargo,
# clippy, llvm-tools and rustfmt binaries added to bin/, so one shim tree
# serves every tool.
# rust-lld is linked as ld.lld, the name under which lld links ELF.
def _rust_sysroot_impl(ctx: AnalysisContext) -> list[Provider]:
    out = ctx.actions.declare_output("sysroot", dir = True)
    rustlib = "lib/rustlib/" + _TARGET
    ctx.actions.run(
        cmd_args(
            "/bin/sh",
            "-c",
            'set -eu; cp -a "$1/." "$6/"; mkdir -p "$6/$7/lib"; cp -a "$2/$7/lib/." "$6/$7/lib/"; ' +
            'cp -a "$3/bin/." "$6/bin/"; cp -a "$4/$7/bin/." "$6/bin/"; cp -a "$5/bin/." "$6/bin/"; ' +
            'cp -a "$8/bin/." "$6/bin/"; ' +
            'ln -s "../$7/bin/rust-lld" "$6/bin/ld.lld"',
            "sysroot",
            ctx.attrs.rustc[DefaultInfo].default_outputs[0],
            ctx.attrs.std[DefaultInfo].default_outputs[0],
            ctx.attrs.clippy[DefaultInfo].default_outputs[0],
            ctx.attrs.llvm_tools[DefaultInfo].default_outputs[0],
            ctx.attrs.cargo[DefaultInfo].default_outputs[0],
            out.as_output(),
            rustlib,
            ctx.attrs.rustfmt[DefaultInfo].default_outputs[0],
        ),
        category = "rust_sysroot",
        allow_cache_upload = True,
    )
    return [DefaultInfo(default_output = out)]

rust_sysroot = rule(
    impl = _rust_sysroot_impl,
    attrs = {
        "cargo": attrs.dep(providers = [DefaultInfo], doc = "The unpacked cargo component."),
        "clippy": attrs.dep(providers = [DefaultInfo], doc = "The unpacked clippy component."),
        "llvm_tools": attrs.dep(providers = [DefaultInfo], doc = "The unpacked llvm-tools component."),
        "rustc": attrs.dep(providers = [DefaultInfo], doc = "The unpacked rustc component."),
        "rustfmt": attrs.dep(providers = [DefaultInfo], doc = "The unpacked rustfmt component."),
        "std": attrs.dep(providers = [DefaultInfo], doc = "The unpacked rust-std component."),
    },
)

# What the rules below run, and link or read in every crate.
RustToolchainInfo = provider(fields = {
    "clang": provider_field(Artifact),
    "clang_tools": provider_field(Artifact),
    "clippy_toml": provider_field(Artifact),
    "link_libs": provider_field(Artifact),
    "rust_tools": provider_field(Artifact),
    "rustc_sh": provider_field(Artifact),
    "rustfmt_toml": provider_field(Artifact),
    "sysroot": provider_field(Artifact),
})

def _rust_toolchain_impl(ctx: AnalysisContext) -> list[Provider]:
    def output(dep: Dependency) -> Artifact:
        return dep[DefaultInfo].default_outputs[0]

    return [
        DefaultInfo(),
        RustToolchainInfo(
            clang = output(ctx.attrs.clang),
            clang_tools = output(ctx.attrs.clang_tools),
            clippy_toml = ctx.attrs.clippy_toml,
            link_libs = output(ctx.attrs.link_libs),
            rust_tools = output(ctx.attrs.rust_tools),
            rustc_sh = ctx.attrs.rustc_sh,
            rustfmt_toml = ctx.attrs.rustfmt_toml,
            sysroot = output(ctx.attrs.sysroot),
        ),
    ]

rust_toolchain = rule(
    impl = _rust_toolchain_impl,
    attrs = {
        "clang": attrs.dep(providers = [DefaultInfo], doc = "Sysroot that build scripts compile C against."),
        "clang_tools": attrs.exec_dep(providers = [DefaultInfo], doc = "Tree whose bin/ runs clang."),
        "clippy_toml": attrs.source(doc = "Clippy looks for it in the crate's directory and those above."),
        "link_libs": attrs.dep(providers = [DefaultInfo], doc = "The libc and libgcc_s that proc macros load."),
        "rust_tools": attrs.exec_dep(providers = [DefaultInfo], doc = "Tree whose bin/ runs the sysroot's binaries."),
        "rustc_sh": attrs.source(),
        "rustfmt_toml": attrs.source(),
        "sysroot": attrs.dep(providers = [DefaultInfo]),
    },
    is_toolchain_rule = True,
)

# A library or proc macro.
# artifacts: it and every crate beneath it, for rustc to find by name.
RustCrateInfo = provider(fields = {
    "artifacts": provider_field(typing.Any),
    "crate": provider_field(str),
    "output": provider_field(Artifact),
})

# out_dir and flags: what the build script wrote, and asked of rustc.
# links: the file of variables it gives the build scripts of the crates that
# link it, then out_dir, where they may point.
BuildScriptInfo = provider(fields = {
    "flags": provider_field(Artifact),
    "links": provider_field(cmd_args),
    "out_dir": provider_field(Artifact),
})

def _search_dir(crate: Artifact) -> cmd_args:
    return cmd_args(crate, parent = 1, format = "-Ldependency={}")

_Artifacts = transitive_set(args_projections = {"search": _search_dir})

def _tool(tree: Artifact, name: str) -> cmd_args:
    return cmd_args(cmd_args(tree, format = "{}/bin/" + name), hidden = tree)

def _manifest_dir(ctx: AnalysisContext):
    if ctx.attrs.archive:
        return ctx.attrs.archive[DefaultInfo].default_outputs[0]
    return cmd_args(ctx.label.path, hidden = ctx.attrs.srcs)

def _compile(ctx: AnalysisContext, out: Artifact, flags: list, driver: str = "rustc") -> None:
    toolchain = ctx.attrs._toolchain[RustToolchainInfo]
    manifest_dir = _manifest_dir(ctx)
    if ctx.attrs.archive:
        root = manifest_dir.project(ctx.attrs.crate_root)
    else:
        root = [src for src in ctx.attrs.srcs if src.short_path == ctx.attrs.crate_root][0]

    externs = [(dep[RustCrateInfo].crate, dep) for dep in ctx.attrs.deps + ctx.attrs.proc_macros]
    externs += ctx.attrs.named_deps.items()
    artifacts = ctx.actions.tset(_Artifacts, children = [dep[RustCrateInfo].artifacts for _, dep in externs])

    env = ctx.attrs.env | {"CARGO_MANIFEST_DIR": manifest_dir, "PATH": _PATH}
    script_flags = "-"
    if ctx.attrs.build_script:
        script = ctx.attrs.build_script[BuildScriptInfo]
        env["OUT_DIR"] = script.out_dir
        script_flags = script.flags
    ctx.actions.run(
        cmd_args(
            "/bin/sh",
            toolchain.rustc_sh,
            out.as_output(),
            script_flags,
            _tool(toolchain.rust_tools, driver),
            root,
            "--crate-name=" + ctx.attrs.crate,
            "--edition=" + ctx.attrs.edition,
            "--target=" + _TARGET,
            cmd_args(toolchain.sysroot, format = "--sysroot={}"),
            "-Cmetadata={}".format(ctx.label.raw_target()),
            "-Copt-level={}".format(ctx.attrs.opt_level),
            # Static links take crt, libc and unwind from the sysroot's
            # self-contained directory.
            "-Clink-self-contained=yes",
            "-Clinker-flavor=ld",
            cmd_args(_tool(toolchain.rust_tools, "ld.lld"), format = "-Clinker={}"),
            cmd_args(toolchain.link_libs, format = "-Lnative={}"),
            ['--cfg=feature="{}"'.format(f) for f in ctx.attrs.features],
            "--cap-lints=allow" if ctx.attrs.archive else [],
            [cmd_args("--extern=", name, "=", dep[RustCrateInfo].output, delimiter = "") for name, dep in externs],
            artifacts.project_as_args("search"),
            flags,
        ),
        env = env,
        category = driver.replace("-", "_"),
        allow_cache_upload = True,
    )

# What building one of our own crates also builds: clippy's and rustfmt's passes
# over it.
def _lint(ctx: AnalysisContext, crate_type: list[str]) -> list[Artifact]:
    if ctx.attrs.archive:
        return []
    toolchain = ctx.attrs._toolchain[RustToolchainInfo]

    clippy = ctx.actions.declare_output("clippy/lib{}.rmeta".format(ctx.attrs.crate))
    _compile(ctx, clippy, crate_type + [
        "--emit=metadata",
        "-Dwarnings",
        # A Default would hide that a zero-argument new() mints a fresh
        # identity.
        "-Aclippy::new_without_default",
        cmd_args(hidden = toolchain.clippy_toml),
    ], driver = "clippy-driver")

    rustfmt = ctx.actions.declare_output("rustfmt/ok")
    ctx.actions.run(
        cmd_args(
            "/bin/sh",
            "-c",
            'set -eu; out="$1"; shift; "$@"; : >"$out"',
            "rustfmt",
            rustfmt.as_output(),
            _tool(toolchain.rust_tools, "rustfmt"),
            "--check",
            cmd_args(toolchain.rustfmt_toml, format = "--config-path={}"),
            [src for src in ctx.attrs.srcs if src.extension == ".rs"],
        ),
        env = {"PATH": _PATH},
        category = "rustfmt",
        allow_cache_upload = True,
    )
    return [clippy, rustfmt]

def _rust_library_impl(ctx: AnalysisContext) -> list[Provider]:
    if ctx.attrs.proc_macro:
        out = ctx.actions.declare_output("lib{}.so".format(ctx.attrs.crate))
        crate_type = ["--crate-type=proc-macro", "--extern=proc_macro"]
    else:
        out = ctx.actions.declare_output("lib{}.rlib".format(ctx.attrs.crate))
        crate_type = ["--crate-type=rlib"]
    _compile(ctx, out, crate_type + ["--emit=link"])

    # rustc loads a proc macro without the crates it was built from.
    beneath = [] if ctx.attrs.proc_macro else [
        dep[RustCrateInfo].artifacts
        for dep in ctx.attrs.deps + ctx.attrs.proc_macros + ctx.attrs.named_deps.values()
    ]
    return [
        DefaultInfo(default_output = out, other_outputs = _lint(ctx, crate_type) if ctx.attrs.lint else []),
        RustCrateInfo(
            artifacts = ctx.actions.tset(_Artifacts, value = out, children = beneath),
            crate = ctx.attrs.crate,
            output = out,
        ),
    ]

def _rust_binary_impl(ctx: AnalysisContext) -> list[Provider]:
    out = ctx.actions.declare_output(ctx.attrs.crate)
    crate_type = ["--test"] if ctx.attrs.test else ["--crate-type=bin"]
    _compile(ctx, out, crate_type + ["--emit=link"])
    return [
        DefaultInfo(default_output = out, other_outputs = _lint(ctx, crate_type)),
        RunInfo(args = cmd_args(out)),
    ]

_TOOLCHAIN = attrs.default_only(attrs.toolchain_dep(providers = [RustToolchainInfo], default = "//rust:toolchain"))

_CRATE = {
    "archive": attrs.option(attrs.dep(providers = [DefaultInfo]), default = None, doc = "Unpacked third-party package holding the source; srcs otherwise."),
    "build_script": attrs.option(attrs.dep(providers = [BuildScriptInfo]), default = None),
    "crate": attrs.string(),
    "crate_root": attrs.string(doc = "Path within the package."),
    "deps": attrs.list(attrs.dep(providers = [RustCrateInfo]), default = []),
    "edition": attrs.string(default = "2024"),
    "env": attrs.dict(attrs.string(), attrs.string(), default = {}),
    "features": attrs.list(attrs.string(), default = []),
    "named_deps": attrs.dict(attrs.string(), attrs.dep(providers = [RustCrateInfo]), default = {}, doc = "Dependencies the source calls by another name."),
    "opt_level": attrs.int(default = 3),
    "proc_macros": attrs.list(attrs.exec_dep(providers = [RustCrateInfo]), default = []),
    "srcs": attrs.list(attrs.source(), default = []),
    "_toolchain": _TOOLCHAIN,
}

rust_library = rule(
    impl = _rust_library_impl,
    attrs = _CRATE | {
        "lint": attrs.bool(default = True, doc = "False for a second build of source another target lints."),
        "proc_macro": attrs.bool(default = False),
    },
)

rust_binary = rule(
    impl = _rust_binary_impl,
    attrs = _CRATE | {"test": attrs.bool(default = False, doc = "Whether to build the crate's tests.")},
)

# A package's build script, run as cargo runs it.
def _build_script_run_impl(ctx: AnalysisContext) -> list[Provider]:
    out_dir = ctx.actions.declare_output("out_dir", dir = True)
    flags = ctx.actions.declare_output("flags")
    links = ctx.actions.declare_output("links")
    manifest_dir = _manifest_dir(ctx)
    toolchain = ctx.attrs._toolchain[RustToolchainInfo]
    ctx.actions.run(
        cmd_args(
            ctx.attrs._runner[RunInfo],
            ctx.attrs.build_script[RunInfo],
            toolchain.clang,
            flags.as_output(),
            links.as_output(),
            [dep[BuildScriptInfo].links for dep in ctx.attrs.links],
        ),
        env = {"CARGO_FEATURE_" + f.upper().replace("-", "_"): "1" for f in ctx.attrs.features} | {
            "AR": _tool(toolchain.rust_tools, "llvm-ar"),
            "CARGO_MANIFEST_DIR": manifest_dir,
            "CC": _tool(toolchain.clang_tools, "clang"),
            "DEBUG": "false",
            "HOST": _TARGET,
            "OPT_LEVEL": "3",
            "OUT_DIR": out_dir.as_output(),
            "PATH": _PATH,
            "PROFILE": "release",
            "RUSTC": _tool(toolchain.rust_tools, "rustc"),
            "TARGET": _TARGET,
        } | ctx.attrs.env,
        category = "build_script",
        allow_cache_upload = True,
    )
    return [
        DefaultInfo(default_outputs = [out_dir, flags]),
        BuildScriptInfo(
            flags = flags,
            links = cmd_args(links, out_dir, hidden = manifest_dir),
            out_dir = out_dir,
        ),
    ]

build_script_run = rule(
    impl = _build_script_run_impl,
    attrs = {
        "archive": attrs.option(attrs.dep(providers = [DefaultInfo]), default = None),
        "build_script": attrs.exec_dep(providers = [RunInfo]),
        "env": attrs.dict(attrs.string(), attrs.arg(), default = {}),
        "features": attrs.list(attrs.string(), default = []),
        "links": attrs.list(attrs.dep(providers = [BuildScriptInfo]), default = [], doc = "Build scripts of the dependencies that name a library they link."),
        "srcs": attrs.list(attrs.source(), default = []),
        "_runner": attrs.default_only(attrs.exec_dep(providers = [RunInfo], default = "//rust:build_script")),
        "_toolchain": _TOOLCHAIN,
    },
)
