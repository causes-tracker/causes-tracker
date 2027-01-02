# The Rust code of `protos`, formatted.
def _proto_rust_impl(ctx: AnalysisContext) -> list[Provider]:
    out = ctx.actions.declare_output("generated", dir = True)
    protoc = ctx.attrs._protoc[DefaultInfo].default_outputs[0]
    ctx.actions.run(
        cmd_args(
            "/bin/sh",
            "-c",
            'set -eu; "$1"; "$2"/bin/rustfmt --config-path "$3" "$PROTO_GEN_OUT_DIR"/*.rs',
            "proto_rust",
            ctx.attrs._proto_gen[RunInfo],
            ctx.attrs._rust_tools[DefaultInfo].default_outputs[0],
            ctx.attrs._rustfmt_toml,
        ),
        env = {
            "PROTOC": protoc.project("bin/protoc"),
            "PROTO_GEN_OUT_DIR": out.as_output(),
            "PROTO_GEN_PROTO_DIR": ctx.attrs.protos,
            "PROTO_GEN_WKT_DIR": protoc.project("include"),
        },
        category = "proto_rust",
        allow_cache_upload = True,
    )
    return [DefaultInfo(default_output = out)]

proto_rust = rule(
    impl = _proto_rust_impl,
    attrs = {
        "protos": attrs.source(),
        "_proto_gen": attrs.exec_dep(providers = [RunInfo], default = "//tools/proto-gen:proto-gen"),
        "_protoc": attrs.exec_dep(default = "//third_party/protoc:protoc"),
        "_rust_tools": attrs.exec_dep(default = "toolchains//rust:rust_tools"),
        "_rustfmt_toml": attrs.source(default = "//:rustfmt_toml"),
    },
)
