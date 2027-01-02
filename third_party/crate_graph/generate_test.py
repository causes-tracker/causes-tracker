"""Checks which targets generate.py makes of cargo's trees.

argv[1] is generate.py, argv[2] the output to write on success.
"""

import importlib.util
import sys

spec = importlib.util.spec_from_file_location("generate", sys.argv[1])
generate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generate)

# `shared` is built for the target and, under the build dependency `codegen`,
# for the host, with the same features over different builds of `leaf`.
TREE = """\
app v0.1.0 (/ws/app)|
├── shared v1.0.0|std
│   └── leaf v0.3.1|
├── derive v2.0.0 (proc-macro)|
│   └── leaf v0.3.1|extra
└── leaf v0.3.1|
[build-dependencies]
└── codegen v1.2.0|
    ├── derive v2.0.0 (proc-macro)| (*)
    └── shared v1.0.0|std
        └── leaf v0.3.1|extra

tool v0.1.0 (/ws/tool)|
├── app v0.1.0 (/ws/app)| (*)
├── outer v4.0.0|
│   [build-dependencies]
│   └── leaf v0.3.1|extra
└── leaf v0.3.1|
"""

# The dev-dependency `mock` turns on a feature of `shared`.
DEV_TREE = """\
app v0.1.0 (/ws/app)|
├── shared v1.0.0|std,testing
│   └── leaf v0.3.1|
├── derive v2.0.0 (proc-macro)|
│   └── leaf v0.3.1|extra
└── leaf v0.3.1|
[build-dependencies]
└── codegen v1.2.0|
    ├── derive v2.0.0 (proc-macro)| (*)
    └── shared v1.0.0|std
        └── leaf v0.3.1|extra
[dev-dependencies]
└── mock v0.5.0|
    └── shared v1.0.0|std,testing (*)

tool v0.1.0 (/ws/tool)|
├── app v0.1.0 (/ws/app)| (*)
├── outer v4.0.0|
│   [build-dependencies]
│   └── leaf v0.3.1|extra
└── leaf v0.3.1|
"""

targets, aliases = generate.resolve([TREE, DEV_TREE], {"app", "tool"})

built = {label: (target.features, target.deps) for label, target in targets.items()}
assert built == {
    "leaf-0.3": ((), ()),
    "leaf-0.3_host": (("extra",), ()),
    "shared-1": (("std",), (("normal", "leaf-0.3"),)),
    "shared-1_host": (("std",), (("normal", "leaf-0.3_host"),)),
    "shared-1_dev": (("std", "testing"), (("normal", "leaf-0.3"),)),
    "derive-2_host": ((), (("normal", "leaf-0.3_host"),)),
    "codegen-1_host": ((), (("normal", "derive-2_host"), ("normal", "shared-1_host"))),
    "mock-0.5_dev": ((), (("normal", "shared-1_dev"),)),
    "outer-4": ((), (("build", "leaf-0.3_host"),)),
}, built

assert aliases == {
    "shared": "shared-1",
    "shared_dev": "shared-1_dev",
    "leaf": "leaf-0.3",
    "leaf_dev": "leaf-0.3",
    "derive": "derive-2_host",
    "derive_dev": "derive-2_host",
    "codegen": "codegen-1_host",
    "codegen_dev": "codegen-1_host",
    "mock_dev": "mock-0.5_dev",
    "outer": "outer-4",
    "outer_dev": "outer-4",
}, aliases


def refused(trees):
    try:
        generate.resolve(trees, {"app", "tool"})
    except SystemExit as e:
        return str(e)
    return None


assert "not understood" in refused([TREE + "leaf 0.3.1\n", DEV_TREE])
# A node whose dependencies cargo left out, and listed nowhere.
assert "never listed" in refused(
    [TREE.replace("    ├── derive", "    ├── other v1.0.0| (*)\n    ├── derive"), DEV_TREE]
)
# Dependencies under a node whose dependencies cargo has already listed.
assert "a second time" in refused(
    [TREE.replace("| (*)\n├── outer", "|\n│   └── leaf v0.3.1|\n├── outer"), DEV_TREE]
)
# A member that another member's build depends on.
assert "built for the host" in refused(
    [TREE.replace("└── codegen", "├── tool v0.1.0 (/ws/tool)|\n└── codegen"), DEV_TREE]
)
# cargo builds a package one way for the target; a tree that shows two is not
# one this understands.
assert "two ways" in refused(
    [TREE.replace("└── leaf v0.3.1|\n", "└── leaf v0.3.1|more\n", 1), DEV_TREE]
)


def package(name, manifest, kind="lib"):
    unset = ("description", "homepage", "readme", "repository", "rust_version")
    return {
        "id": name,
        "name": name,
        "version": "1.2.3",
        "authors": [],
        "edition": "2024",
        "manifest_path": manifest,
        "targets": [
            {"name": name.replace("-", "_"), "kind": [kind]},
            {"name": f"{name}-bin", "kind": ["bin"]},
        ],
    } | dict.fromkeys(unset)


def depends(name, *kinds, called=None):
    return {
        "pkg": name,
        "name": called or name.replace("-", "_"),
        "dep_kinds": [{"kind": kind, "target": None} for kind in kinds],
    }


def members(*app_deps, app_features=(), app_targets=(), macro="lib"):
    app = package("app", "/ws/services/app/Cargo.toml")
    app["targets"] += app_targets
    return generate.members_of(
        {
            "workspace_root": "/ws",
            "workspace_members": ["app", "my-lib"],
            "packages": [
                app,
                package("my-lib", "/ws/lib/my-lib/Cargo.toml"),
                package("dash-ed", "/registry/dash-ed-1.2.3/Cargo.toml", macro),
            ],
            "resolve": {
                "nodes": [
                    {"id": "app", "features": list(app_features), "deps": list(app_deps)},
                    {"id": "my-lib", "features": [], "deps": []},
                ]
            },
        }
    )


# Another member is named by its directory and library, a third-party crate by
# its package.
app = members(depends("dash-ed", "dev"), depends("my-lib", None))["services/app"]
assert app["deps"] == ["//lib/my-lib:my_lib"], app
assert app["dev_deps"] == ["crates//:dash-ed"], app
# What is both kinds of dependency is linked once.
app = members(depends("dash-ed", "dev", None))["services/app"]
assert (app["deps"], app["dev_deps"]) == (["crates//:dash-ed"], []), app


def unsupported(*args, **kwargs):
    try:
        members(*args, **kwargs)
    except SystemExit as e:
        return "cargo_package" in str(e)
    return False


assert unsupported(depends("dash-ed", "build"))
assert unsupported(depends("dash-ed", None, called="renamed"))
assert unsupported(depends("dash-ed", None), macro="proc-macro")
assert unsupported(app_features=["extra"])
assert unsupported(app_targets=[{"name": "second", "kind": ["bin"]}])

open(sys.argv[2], "w", encoding="utf-8").write("ok")
