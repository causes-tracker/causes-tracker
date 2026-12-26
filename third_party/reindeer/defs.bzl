"""The third-party crate graph, generated from the cargo workspace by reindeer."""

# Building this runs reindeer on the worker; running it copies the result
# over the committed file.
# buck2 passes `config` to a run as its path in the checkout, which places
# `output`.
def _reindeer_buckify_impl(ctx: AnalysisContext) -> list[Provider]:
    out = ctx.actions.declare_output("BUCK")
    ctx.actions.run(
        cmd_args(
            "/bin/sh",
            ctx.attrs.script,
            ctx.attrs._reindeer[DefaultInfo].default_outputs[0],
            ctx.attrs._rust_tools[DefaultInfo].default_outputs[0],
            ctx.attrs.manifest,
            ctx.attrs.lockfile,
            ctx.attrs.config,
            out.as_output(),
            ctx.attrs.members,
            hidden = ctx.attrs.fixups,
        ),
        category = "reindeer_buckify",
        allow_cache_upload = True,
    )
    return [
        DefaultInfo(default_output = out),
        RunInfo(args = cmd_args(
            "/bin/sh",
            "-c",
            'cp "$1" "$(dirname "$2")/$3"',
            "buckify",
            out,
            ctx.attrs.config,
            ctx.attrs.output,
        )),
    ]

reindeer_buckify = rule(
    impl = _reindeer_buckify_impl,
    attrs = {
        "config": attrs.source(doc = "reindeer.toml."),
        "fixups": attrs.list(attrs.source()),
        "lockfile": attrs.source(),
        "manifest": attrs.source(doc = "The workspace's Cargo.toml."),
        "members": attrs.list(attrs.source(), doc = "Every workspace member's Cargo.toml, exported in reference mode: its path places it in the copy of the workspace cargo reads."),
        "output": attrs.string(doc = "The committed file a run rewrites, relative to the config's directory."),
        "script": attrs.source(doc = "buckify.sh."),
        "_reindeer": attrs.exec_dep(default = "//tools/reindeer:reindeer"),
        "_rust_tools": attrs.exec_dep(default = "toolchains//rust:rust_tools"),
    },
)
