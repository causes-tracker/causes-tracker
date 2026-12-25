"""A `buck2 run` target that regenerates the rootfs.manifest golden in the
source tree after a re-pin.
"""

def _rootfs_manifest_update_impl(ctx: AnalysisContext) -> list[Provider]:
    # buck2 run passes a source file as its absolute path in the checkout, so
    # the write lands on `dest` from any cwd.
    return [
        DefaultInfo(),
        RunInfo(args = cmd_args(
            ctx.attrs.py[RunInfo],
            ctx.attrs.script,
            "build",
            ctx.attrs.tar[DefaultInfo].default_outputs[0],
            ctx.attrs.dest,
        )),
    ]

rootfs_manifest_update = rule(
    impl = _rootfs_manifest_update_impl,
    attrs = {
        "dest": attrs.source(doc = "The committed manifest, overwritten in place."),
        "py": attrs.exec_dep(providers = [RunInfo]),
        "script": attrs.source(),
        "tar": attrs.dep(providers = [DefaultInfo]),
    },
)
