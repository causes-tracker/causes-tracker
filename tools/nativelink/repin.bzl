"""Re-pins the worker layer: builds pin.bzl and the rootfs.manifest golden
from one built layer, laid out at their source paths, and on `buck2 run`
copies that tree over the checkout.
"""

def _repin_impl(ctx: AnalysisContext) -> list[Provider]:
    layer = ctx.attrs.layer[DefaultInfo]
    py = ctx.attrs.py[RunInfo]
    manifest_out = ctx.actions.declare_output("rootfs.manifest")
    ctx.actions.run(
        cmd_args(
            py,
            ctx.attrs.manifest_script,
            "build",
            layer.default_outputs[0],
            manifest_out.as_output(),
        ),
        category = "repin_manifest",
    )
    pin_out = ctx.actions.declare_output("pin.bzl")
    ctx.actions.run(
        cmd_args(
            py,
            ctx.attrs.script,
            "pin",
            layer.sub_targets["digest"][DefaultInfo].default_outputs[0],
            ctx.attrs.pin,
            pin_out.as_output(),
        ),
        category = "repin_pin",
    )
    package = ctx.label.package + "/"
    tree = ctx.actions.copied_dir("tree", {
        package + ctx.attrs.manifest.short_path: manifest_out,
        package + ctx.attrs.pin.short_path: pin_out,
    })

    return [
        DefaultInfo(default_output = tree),
        # buck2 run keeps its caller's cwd, which is somewhere in the checkout.
        RunInfo(args = cmd_args(py, ctx.attrs.script, "apply", tree, ".")),
    ]

repin = rule(
    impl = _repin_impl,
    attrs = {
        "layer": attrs.dep(providers = [DefaultInfo], doc = "The unvalidated layer build."),
        "manifest": attrs.source(doc = "The golden the built manifest replaces."),
        "manifest_script": attrs.source(),
        "pin": attrs.source(doc = "The file whose WORKER_LAYER_DIGEST line is rewritten."),
        "py": attrs.exec_dep(providers = [RunInfo]),
        "script": attrs.source(),
    },
)
