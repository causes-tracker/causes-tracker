# Generated files that are committed too.

def _update_impl(ctx: AnalysisContext) -> list[Provider]:
    return [
        DefaultInfo(),
        RunInfo(args = cmd_args(
            "/bin/sh",
            "-c",
            'set -eu; dir="$(dirname "$2")/$3"; rm -rf "$dir"; mkdir -p "$dir"; install -m 644 "$1"/* "$dir"',
            "update",
            ctx.attrs.generated,
            ctx.attrs.build_file,
            ctx.attrs.dir,
        )),
    ]

_update = rule(
    impl = _update_impl,
    attrs = {
        "build_file": attrs.source(doc = "Places the package in the working copy."),
        "dir": attrs.string(),
        "generated": attrs.source(),
    },
)

def _stale_test_impl(ctx: AnalysisContext) -> list[Provider]:
    out = ctx.actions.declare_output("ok")
    ctx.actions.run(
        cmd_args(
            ctx.attrs._bash[RunInfo],
            ctx.attrs._script,
            ctx.attrs.generated,
            ctx.attrs.committed_dir,
            ctx.attrs.update,
            out.as_output(),
            hidden = ctx.attrs.committed,
        ),
        category = "stale_test",
        allow_cache_upload = True,
    )
    return [DefaultInfo(default_output = out)]

_stale_test = rule(
    impl = _stale_test_impl,
    attrs = {
        "committed": attrs.list(attrs.source()),
        "committed_dir": attrs.string(),
        "generated": attrs.source(),
        "update": attrs.string(),
        "_bash": attrs.exec_dep(default = "//tools:bash"),
        "_script": attrs.source(default = "//tools:stale_test.sh"),
    },
)

# `buck2 run` of <name> replaces the directory `dir` of this package with the
# files in `generated`; <name>_stale_test fails while the two differ.
#
# committed: what is in `dir` now, each file at its source path.
def committed_copy(name: str, generated: str, dir: str, committed: list[str]):
    _update(
        name = name,
        build_file = "BUCK",
        dir = dir,
        generated = generated,
    )
    package = native.package_name()
    _stale_test(
        name = name + "_stale_test",
        committed = committed,
        committed_dir = package + "/" + dir if package else dir,
        generated = generated,
        update = "//{}:{}".format(package, name),
    )
