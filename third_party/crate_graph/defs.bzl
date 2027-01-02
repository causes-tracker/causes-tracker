"""The third-party crate graph, generated from the cargo workspace."""

# Building this runs the generator on the worker; running it copies the
# result over the committed files, placed from the path of `overrides`.
def _crate_graph_impl(ctx: AnalysisContext) -> list[Provider]:
    out = ctx.actions.declare_output("crates", dir = True)
    ctx.actions.run(
        cmd_args(
            "/bin/sh",
            ctx.attrs._script,
            ctx.attrs._rust_tools[DefaultInfo].default_outputs[0],
            ctx.attrs.manifest,
            ctx.attrs.lockfile,
            ctx.attrs.overrides,
            out.as_output(),
            ctx.attrs.members,
            "--",
            ctx.attrs._python[RunInfo],
            ctx.attrs._generator,
        ),
        category = "crate_graph",
        allow_cache_upload = True,
    )
    return [
        DefaultInfo(default_output = out),
        RunInfo(args = cmd_args(
            "/bin/sh",
            "-c",
            'cp "$1"/* "$(dirname "$2")/crates/"',
            "crate_graph",
            out,
            ctx.attrs.overrides,
        )),
    ]

crate_graph = rule(
    impl = _crate_graph_impl,
    attrs = {
        "lockfile": attrs.source(),
        "manifest": attrs.source(doc = "The workspace's Cargo.toml."),
        "members": attrs.list(attrs.source(), doc = "Every workspace member's Cargo.toml, exported in reference mode: its path places it in the copy of the workspace cargo reads."),
        "overrides": attrs.source(doc = "third_party/crate_overrides.toml."),
        "_generator": attrs.source(default = "//third_party/crate_graph:generate.py"),
        "_python": attrs.exec_dep(default = "//third_party/python:py"),
        "_rust_tools": attrs.exec_dep(default = "toolchains//rust:rust_tools"),
        "_script": attrs.source(default = "//third_party/crate_graph:generate.sh"),
    },
)
