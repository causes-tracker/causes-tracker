# The targets of a cargo workspace member.

load("@crates//:members.bzl", "MEMBERS")
load("@toolchains//rust:defs.bzl", "rust_binary", "rust_library")
load(":defs.bzl", "cached_check")

def _dev(labels: list[str]) -> list[str]:
    return [label + "_dev" for label in labels]

# Takes the package's dependencies from its Cargo.toml, through the generated
# MEMBERS.
#
# A library `x` is two targets: `x`, and `x_dev` for tests to link, whose
# dependencies have the features that dev-dependencies turn on.
# A binary is one, of its own name.
# `<name>_test` runs the unit tests of either.
#
# data: what the source reads as it compiles.
# test_script: the script that runs the unit tests, and its arguments before
# the test binary and the output.
def cargo_package(
        data: list[str] = [],
        env: dict[str, str] = {},
        test_script: list[str] = ["toolchains//rust:run_test.sh"]):
    native.export_file(
        name = "Cargo.toml",
        mode = "reference",
        visibility = ["//:"],
    )

    # The generator reads a new member's Cargo.toml before MEMBERS lists it;
    # until it has, //third_party/crate_graph:stale_test fails.
    member = MEMBERS.get(native.package_name())
    if member == None:
        return

    # Integration tests, examples, build scripts and further binaries.
    unbuilt = native.glob(["**/*.rs"], exclude = ["src/**"]) + native.glob(["src/bin/**"])
    if unbuilt:
        fail("cargo_package does not build {}".format(unbuilt))

    srcs = native.glob(["src/**/*.rs"]) + data
    library = "src/lib.rs" in srcs
    if library == ("src/main.rs" in srcs):
        fail("expected one of src/lib.rs and src/main.rs")
    name = member["lib"] if library else member["bin"]
    crate = name.replace("-", "_")
    common = {
        "crate": crate,
        "crate_root": "src/lib.rs" if library else "src/main.rs",
        "edition": member["edition"],
        "env": member["env"] | {"CARGO_CRATE_NAME": crate} | env,
        "srcs": srcs,
    }

    if library:
        rust_library(
            name = name,
            visibility = ["PUBLIC"],
            deps = member["deps"],
            **common
        )
        rust_library(
            name = name + "_dev",
            lint = False,
            opt_level = 0,
            visibility = ["PUBLIC"],
            deps = _dev(member["deps"]),
            **common
        )
    else:
        rust_binary(
            name = name,
            deps = member["deps"],
            **common
        )

    rust_binary(
        name = name + "_unit",
        opt_level = 0,
        test = True,
        deps = _dev(member["deps"] + member["dev_deps"]),
        **common
    )
    cached_check(
        name = name + "_test",
        exe = "//tools:bash",
        srcs = test_script + [":{}_unit".format(name)],
    )
