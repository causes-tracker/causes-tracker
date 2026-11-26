"""Writes third_party/crates/BUCK from cargo's own account of the workspace.

Invoked as:
  generate.py <metadata.json> <tree> <dev tree> <Cargo.lock> <crate_overrides.toml> <out>

metadata.json is `cargo metadata`: every package, its targets, and the name
each package's source gives each dependency.
The trees are `cargo tree --prefix indent --format '{p}|{f}'` over the
workspace, without and with dev-dependencies: the dependencies and features
cargo enables.
"""

from collections import namedtuple
import json
from pathlib import Path
import re
import sys
import tomllib

# One line of a tree: a package as cargo builds it in one place.
# host: built for build scripts and proc macros to run, not for the target.
# tree: 0 without dev-dependencies, 1 with them.
Node = namedtuple("Node", "name version features host tree")

# What a build can observe of a node: its features and what it links.
Variant = namedtuple("Variant", "name version features deps")

# The first place a variant is needed names it.
SUFFIX = {(0, False): "", (0, True): "_host", (1, False): "_dev", (1, True): "_dev_host"}

LINE = re.compile(
    r"^(?P<indent>[│ ]*)(?P<branch>[├└]── )?"
    r"(?:\[(?P<section>build|dev)-dependencies\]"
    r"|(?P<name>\S+) v(?P<version>\S+)(?P<notes>[^|]*)\|(?P<features>\S*)(?P<repeat> \(\*\))?)$"
)


def parse_tree(text, tree):
    """The workspace members and each node's dependencies, as (kind, node)."""
    roots, deps, repeats = [], {}, set()
    stack = []  # (depth, node, whether this line lists the node's dependencies)
    section = {}  # depth of a node -> kind of the dependencies that follow
    for line in text.splitlines():
        if not line:
            continue
        m = LINE.match(line)
        if not m:
            raise SystemExit(f"cargo tree line not understood: {line!r}")
        if m["section"]:
            section[len(m["indent"]) // 4] = m["section"]
            continue
        depth = len(m["indent"]) // 4 + (1 if m["branch"] else 0)
        while stack and stack[-1][0] >= depth:
            stack.pop()
        for d in [d for d in section if d >= depth]:
            del section[d]
        features = tuple(sorted(f for f in m["features"].split(",") if f))
        if depth == 0:
            node = Node(m["name"], m["version"], features, False, tree)
            roots.append(node)
        else:
            _, parent, listing = stack[-1]
            kind = section.get(depth - 1, "normal")
            # Build dependencies and proc macros are built for the host, and
            # so is everything beneath them.
            host = parent.host or kind == "build" or "(proc-macro)" in m["notes"]
            node = Node(m["name"], m["version"], features, host, tree)
            if not listing:
                raise SystemExit(f"cargo tree lists {parent} a second time: {line!r}")
            deps[parent].append((kind, node))
        # cargo lists a node's dependencies the first time it prints the node.
        listing = not m["repeat"] and node not in deps
        if listing:
            deps[node] = []
        elif m["repeat"]:
            repeats.add(node)
        stack.append((depth, node, listing))
    lost = sorted(repeats - set(deps))
    if lost:
        raise SystemExit(f"cargo tree repeats nodes it never listed: {lost}")
    return roots, deps


def compatible(version):
    major, minor, patch = re.match(r"(\d+)\.(\d+)\.(\d+)", version).groups()
    if major != "0":
        return major
    return f"0.{minor}" if minor != "0" else f"0.0.{patch}"


def resolve(trees, members):
    """The targets to write, and the names first-party code reaches them by.

    trees: the text of the tree without dev-dependencies, then with them.
    members: the names of the workspace's own packages.
    Returns {label: variant with dependencies as (kind, label)} and
    {alias: label}.
    """
    roots, deps = [], {}
    for tree, text in enumerate(trees):
        tree_roots, tree_deps = parse_tree(text, tree)
        roots += tree_roots
        deps |= tree_deps
    # Only what a member needs built for the target is followed.
    for below in deps.values():
        for _, dep in below:
            if dep.host and dep.name in members:
                raise SystemExit(f"workspace member {dep.name} is built for the host")

    variant_of = {}

    def variant(node):
        if node not in variant_of:
            below = tuple(
                sorted(
                    {(kind, variant(dep)) for kind, dep in deps[node] if dep.name not in members}
                )
            )
            variant_of[node] = Variant(node.name, node.version, node.features, below)
        return variant_of[node]

    for root in roots:
        variant(root)

    place = {}  # variant -> the first (tree, host) that needs it
    built = {}  # (package, tree, host) -> variant
    for node, v in variant_of.items():
        if node.name in members:
            continue
        where = (node.name, node.version, node.tree, node.host)
        if built.setdefault(where, v) != v:
            raise SystemExit(
                f"cargo builds {node.name} {node.version} two ways in one place: {where}"
            )
        place[v] = min(place.get(v, (node.tree, node.host)), (node.tree, node.host))

    label = {}
    for v, where in place.items():
        name = f"{v.name}-{compatible(v.version)}{SUFFIX[where]}"
        if name in label.values():
            raise SystemExit(f"two crates would be named {name}")
        label[v] = name
    targets = {
        label[v]: v._replace(deps=tuple((kind, label[dep]) for kind, dep in v.deps)) for v in label
    }

    aliases = {}
    for root in roots:
        for _, dep in deps[root]:
            if dep.name in members:
                continue
            alias = dep.name + ("_dev" if root.tree else "")
            if aliases.setdefault(alias, label[variant_of[dep]]) != label[variant_of[dep]]:
                raise SystemExit(f"workspace members ask for {dep.name} built two ways")
    return targets, aliases


def quote(value):
    return json.dumps(value, ensure_ascii=False)


def attr(name, value):
    if not value:
        return []
    if isinstance(value, dict):
        return [
            f"    {name} = {{",
            *(f"        {quote(k)}: {quote(v)}," for k, v in sorted(value.items())),
            "    },",
        ]
    if len(value) == 1:
        return [f"    {name} = [{quote(value[0])}],"]
    return [f"    {name} = [", *(f"        {quote(v)}," for v in value), "    ],"]


def package_env(package):
    major, minor, patch, pre = re.match(
        r"(\d+)\.(\d+)\.(\d+)(?:-([^+]*))?", package["version"]
    ).groups()
    return {
        "CARGO_PKG_AUTHORS": ":".join(package["authors"]),
        "CARGO_PKG_DESCRIPTION": package["description"] or "",
        "CARGO_PKG_HOMEPAGE": package["homepage"] or "",
        "CARGO_PKG_NAME": package["name"],
        "CARGO_PKG_README": package["readme"] or "",
        "CARGO_PKG_REPOSITORY": package["repository"] or "",
        "CARGO_PKG_RUST_VERSION": package["rust_version"] or "",
        "CARGO_PKG_VERSION": package["version"],
        "CARGO_PKG_VERSION_MAJOR": major,
        "CARGO_PKG_VERSION_MINOR": minor,
        "CARGO_PKG_VERSION_PATCH": patch,
        "CARGO_PKG_VERSION_PRE": pre or "",
    }


def library(package):
    return next(t for t in package["targets"] if {"lib", "proc-macro", "rlib"} & set(t["kind"]))


def crate_name(target):
    return target["name"].replace("-", "_")


def render(targets, aliases, metadata, checksums, overrides):
    packages = {(p["name"], p["version"]): p for p in metadata["packages"]}
    # (package id, dependency's package id) -> the name the source uses.
    extern = {
        (n["id"], d["pkg"]): d["name"] for n in metadata["resolve"]["nodes"] for d in n["deps"]
    }

    def linked(package, target, kind):
        deps, named = [], {}
        for dep_kind, dep_label in target.deps:
            if dep_kind != kind:
                continue
            dep = packages[(targets[dep_label].name, targets[dep_label].version)]
            name = extern[(package["id"], dep["id"])]
            if name == crate_name(library(dep)):
                deps.append(":" + dep_label)
            else:
                named[name] = ":" + dep_label
        return [*attr("named_deps", named), "    visibility = [],", *attr("deps", sorted(deps))]

    out = [
        "# @generated by `buck2 run //:crate_graph`",
        "",
        'load("@prelude//rust:cargo_package.bzl", "cargo")',
        'load("@root//tools:defs.bzl", "cached_http_archive")',
        'load("@toolchains//rust:defs.bzl", "buildscript_run")',
        "",
        "# What the generator's check compares its output with.",
        "export_file(",
        '    name = "BUCK",',
        '    visibility = ["root//third_party/crate_graph:"],',
        ")",
        "",
    ]
    for alias, label in sorted(aliases.items()):
        out += [
            "alias(",
            f"    name = {quote(alias)},",
            f"    actual = {quote(':' + label)},",
            '    visibility = ["PUBLIC"],',
            ")",
            "",
        ]

    archived = set()
    for label, target in sorted(targets.items()):
        package = packages[(target.name, target.version)]
        archive = f"{target.name}-{target.version}.crate"
        root = Path(package["manifest_path"]).parent
        if archive not in archived:
            archived.add(archive)
            # cargo keeps each crate it fetched beside the sources it unpacked.
            fetched = root.parent.parent.parent / "cache" / root.parent.name / archive
            out += [
                "cached_http_archive(",
                f"    name = {quote(archive)},",
                f"    sha256 = {quote(checksums[(target.name, target.version)])},",
                f"    size_bytes = {fetched.stat().st_size},",
                "    strip_components = 1,",
                f"    urls = [{quote(f'https://static.crates.io/crates/{target.name}/{target.version}/download')}],",
                "    visibility = [],",
                ")",
                "",
            ]
        lib = library(package)
        script = next((t for t in package["targets"] if "custom-build" in t["kind"]), None)
        override = overrides.get(target.name, {})
        if not override.get("run", True):
            script = None
        run = f"{label}-build-script-run"
        env = {"CARGO_CRATE_NAME": crate_name(lib), "CARGO_MANIFEST_DIR": "out"} | package_env(
            package
        )
        if script:
            env["OUT_DIR"] = f"$(location :{run}[out_dir])"
        out += [
            "cargo.rust_library(",
            f"    name = {quote(label)},",
            f"    srcs = [{quote(':' + archive)}],",
            f"    crate = {quote(crate_name(lib))},",
            f"    crate_root = {quote(f'out/{Path(lib["src_path"]).relative_to(root)}')},",
            f"    edition = {quote(lib['edition'])},",
            *attr("env", env),
            *attr("features", target.features),
            *(["    proc_macro = True,"] if "proc-macro" in lib["kind"] else []),
            *(
                [f"    rustc_flags = [{quote(f'@$(location :{run}[rustc_flags])')}],"]
                if script
                else []
            ),
            *linked(package, target, "normal"),
            ")",
            "",
        ]
        if not script:
            continue
        build = f"{label}-{script['name']}"
        out += [
            "cargo.rust_binary(",
            f"    name = {quote(build)},",
            f"    srcs = [{quote(':' + archive)}],",
            f"    crate = {quote(crate_name(script))},",
            f"    crate_root = {quote(f'out/{Path(script["src_path"]).relative_to(root)}')},",
            f"    edition = {quote(script['edition'])},",
            *attr(
                "env",
                {"CARGO_CRATE_NAME": crate_name(script), "CARGO_MANIFEST_DIR": "out"}
                | package_env(package),
            ),
            *attr("features", target.features),
            *linked(package, target, "build"),
            ")",
            "",
            "buildscript_run(",
            f"    name = {quote(run)},",
            f"    package_name = {quote(target.name)},",
            f"    buildscript_rule = {quote(':' + build)},",
            # The prelude sets the package's name and version from the two
            # attributes that carry them.
            *attr(
                "env",
                {
                    k: v
                    for k, v in package_env(package).items()
                    if k not in ("CARGO_PKG_NAME", "CARGO_PKG_VERSION")
                }
                | ({"CARGO_MANIFEST_LINKS": package["links"]} if package["links"] else {})
                | override.get("env", {}),
            ),
            *attr("features", target.features),
            "    rustc_link_lib = True,",
            "    rustc_link_search = True,",
            f"    version = {quote(target.version)},",
            ")",
            "",
        ]
    return "\n".join(out)


def main(metadata_path, tree_path, dev_tree_path, lock_path, overrides_path, out_path):
    metadata = json.loads(Path(metadata_path).read_text())
    workspace = [p for p in metadata["packages"] if p["id"] in metadata["workspace_members"]]
    members = {p["name"] for p in workspace}
    # cargo fails on a member with no manifest, and overlooks a manifest that
    # is no member's.
    root = Path(metadata["workspace_root"])
    given = {str(p.parent.relative_to(root)) for p in root.glob("*/**/Cargo.toml")}
    spare = sorted(
        given - {str(Path(p["manifest_path"]).parent.relative_to(root)) for p in workspace}
    )
    if spare:
        raise SystemExit(f"not members of the cargo workspace: {spare}")
    targets, aliases = resolve(
        [Path(tree_path).read_text(), Path(dev_tree_path).read_text()], members
    )
    lock = tomllib.loads(Path(lock_path).read_text())
    checksums = {
        (p["name"], p["version"]): p["checksum"] for p in lock["package"] if "checksum" in p
    }
    overrides = tomllib.loads(Path(overrides_path).read_text())["build_script"]
    Path(out_path).write_text(render(targets, aliases, metadata, checksums, overrides))


if __name__ == "__main__":
    main(*sys.argv[1:])
