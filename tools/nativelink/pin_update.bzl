"""A `buck2 run` target that writes the built layer's digest over pin.bzl's
WORKER_LAYER_DIGEST in the source tree.
"""

def _pin_update_impl(ctx: AnalysisContext) -> list[Provider]:
    # buck2 run passes a source file as its absolute path in the checkout, so
    # the write lands on `pin` from any cwd.
    return [
        DefaultInfo(),
        RunInfo(args = cmd_args(
            ctx.attrs.py[RunInfo],
            ctx.attrs.script,
            ctx.attrs.digest[DefaultInfo].default_outputs[0],
            ctx.attrs.pin,
        )),
    ]

pin_update = rule(
    impl = _pin_update_impl,
    attrs = {
        "digest": attrs.dep(providers = [DefaultInfo], doc = "The built layer's digest file."),
        "pin": attrs.source(doc = "The committed pin.bzl, rewritten in place."),
        "py": attrs.exec_dep(providers = [RunInfo]),
        "script": attrs.source(),
    },
)
