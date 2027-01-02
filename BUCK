load("//third_party/crate_graph:defs.bzl", "crate_graph")
load("//tools:committed.bzl", "committed_copy")
load("//tools:defs.bzl", "shellcheck_package")

export_file(
    name = "renovate_json",
    src = "renovate.json",
    visibility = ["//tools/renovate:"],
)

export_file(
    name = "shellcheckrc",
    # Reference mode keeps the source path, so shellcheck's ancestor walk
    # finds `.shellcheckrc` by name at the action root.
    mode = "reference",
    src = ".shellcheckrc",
    visibility = ["PUBLIC"],
)

export_file(
    name = "clippy_toml",
    # Reference mode keeps the source path, which clippy searches for it.
    mode = "reference",
    src = ".clippy.toml",
    visibility = ["@toolchains//rust:"],
)

export_file(
    name = "rustfmt_toml",
    src = "rustfmt.toml",
    visibility = [
        "//tools/proto-gen:",
        "@toolchains//rust:",
    ],
)

# `buck2 run //:crate_graph` rewrites third_party/crates from the cargo
# workspace.
committed_copy(
    name = "crate_graph",
    committed = [
        "crates//:BUCK",
        "crates//:members.bzl",
    ],
    dir = "third_party/crates",
    generated = ":crate_graph_files",
)

# `members` is Cargo.toml's.
crate_graph(
    name = "crate_graph_files",
    lockfile = "Cargo.lock",
    manifest = "Cargo.toml",
    members = [
        "//lib/rust/api_db:Cargo.toml",
        "//lib/rust/causes_crypto:Cargo.toml",
        "//lib/rust/causes_mcp:Cargo.toml",
        "//lib/rust/causes_proto:Cargo.toml",
        "//lib/rust/causes_session:Cargo.toml",
        "//lib/rust/db_aws:Cargo.toml",
        "//lib/rust/db_connect:Cargo.toml",
        "//lib/rust/db_pool:Cargo.toml",
        "//lib/rust/proto_ext:Cargo.toml",
        "//services/causes_api:Cargo.toml",
        "//services/causes_cli:Cargo.toml",
        "//tools/ci_health:Cargo.toml",
        "//tools/proto-gen:Cargo.toml",
        "//tools/sqlx-cli:Cargo.toml",
    ],
    overrides = "third_party/crate_overrides.toml",
)

shellcheck_package()
