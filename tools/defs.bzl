# Check target that runs an executable and caches the result remotely.
# The executable receives `srcs` then `args`, then the output path as its
# final argument, and must write the output file on success.
# `allow_cache_upload` opts the action into action-cache writes; the
# OSS prelude's genrule hard-codes uploads off, so genrules cannot be used
# for cache-exercising checks.
def _cached_check_impl(ctx: AnalysisContext) -> list[Provider]:
    out = ctx.actions.declare_output("out.txt")
    ctx.actions.run(
        cmd_args(ctx.attrs.exe[RunInfo], ctx.attrs.srcs, ctx.attrs.args, out.as_output()),
        category = "cached_check",
        allow_cache_upload = True,
    )
    return [DefaultInfo(default_output = out)]

cached_check = rule(
    impl = _cached_check_impl,
    attrs = {
        "args": attrs.list(attrs.string(), default = []),
        "exe": attrs.exec_dep(providers = [RunInfo]),
        "srcs": attrs.list(attrs.source(), default = []),
    },
)

# Shellchecks srcs on the worker; the empty stamp is the cached result.
def _shellcheck_check_impl(ctx: AnalysisContext) -> list[Provider]:
    out = ctx.actions.declare_output("out.txt")
    ctx.actions.run(
        cmd_args(
            "/bin/sh",
            ctx.attrs.driver,
            ctx.attrs.shellcheck[RunInfo],
            out.as_output(),
            ctx.attrs.srcs,
            hidden = [ctx.attrs.rcfile] + ctx.attrs.sourced,
        ),
        category = "shellcheck",
        allow_cache_upload = True,
    )
    return [DefaultInfo(default_output = out)]

shellcheck_check = rule(
    impl = _shellcheck_check_impl,
    attrs = {
        "driver": attrs.source(default = "//tools:shellcheck_check.sh"),
        # shellcheck finds .shellcheckrc by walking up from each script's
        # directory, so it only needs to be staged at the root.
        "rcfile": attrs.source(default = "//:shellcheckrc"),
        "shellcheck": attrs.exec_dep(providers = [RunInfo], default = "//tools:shellcheck"),
        # Staged so shellcheck can follow `source` into them; linted by their
        # own package.
        "sourced": attrs.list(attrs.source(), default = []),
        "srcs": attrs.list(attrs.source()),
    },
)

# `**` skips dot-directories, so a second pattern reaches scripts under them.
_SHELL_SRCS = [".*/**/*.bash", ".*/**/*.sh", ".*/**/*.shlib", "**/*.bash", "**/*.sh", "**/*.shlib"]

# One shellcheck_test per package: every shell script under it that no
# subpackage owns.
def shellcheck_package(sourced = []):
    shellcheck_check(
        name = "shellcheck_test",
        sourced = sourced,
        srcs = glob(_SHELL_SRCS),
    )

# Tool at a path inside a directory artifact.
# Projecting a path declares only that subtree as an action input, so a
# tool that reads sibling files at runtime (python3 finds its stdlib
# relative to the binary) breaks under input staging; the whole tree
# rides along as a hidden input instead.
def _tree_tool_impl(ctx: AnalysisContext) -> list[Provider]:
    tree = ctx.attrs.tree[DefaultInfo].default_outputs[0]
    exe = tree.project(ctx.attrs.path)
    return [DefaultInfo(), RunInfo(args = cmd_args(exe, hidden = tree))]

tree_tool = rule(
    impl = _tree_tool_impl,
    attrs = {
        "path": attrs.string(),
        "tree": attrs.dep(providers = [DefaultInfo]),
    },
)

# A single sha256-pinned executable, runnable as an exec_dep.
def _downloaded_tool_impl(ctx: AnalysisContext) -> list[Provider]:
    out = ctx.actions.declare_output(ctx.attrs.out)
    if ctx.attrs.decompressor:
        compressed = ctx.actions.declare_output("compressed")
        ctx.actions.download_file(compressed.as_output(), ctx.attrs.url, sha256 = ctx.attrs.sha256, size_bytes = ctx.attrs.size_bytes)
        ctx.actions.run(
            cmd_args("/bin/sh", "-c", 'set -eu; in="$1"; out="$2"; shift 2; "$@" -dc "$in" >"$out"; chmod +x "$out"', "decompress", compressed, out.as_output(), ctx.attrs.decompressor[RunInfo]),
            category = "downloaded_tool",
            allow_cache_upload = True,
        )
    else:
        ctx.actions.download_file(out.as_output(), ctx.attrs.url, sha256 = ctx.attrs.sha256, size_bytes = ctx.attrs.size_bytes, is_executable = True)
    return [DefaultInfo(default_output = out), RunInfo(args = cmd_args(out))]

downloaded_tool = rule(
    impl = _downloaded_tool_impl,
    attrs = {
        # Set when the release asset is the executable compressed.
        "decompressor": attrs.option(attrs.exec_dep(providers = [RunInfo]), default = None),
        "out": attrs.string(),
        "sha256": attrs.string(),
        # The byte size lets buck2 form the CAS digest (sha256:size) without a
        # HEAD to the origin, so a cached blob is served without contacting it.
        "size_bytes": attrs.int(),
        "url": attrs.string(),
    },
)

# A single sha256-pinned file.
def _pinned_file_impl(ctx: AnalysisContext) -> list[Provider]:
    out = ctx.actions.declare_output(ctx.attrs.name)
    ctx.actions.download_file(out.as_output(), ctx.attrs.url, sha256 = ctx.attrs.sha256, size_bytes = ctx.attrs.size_bytes)
    return [DefaultInfo(default_output = out)]

pinned_file = rule(
    impl = _pinned_file_impl,
    attrs = {
        "sha256": attrs.string(),
        "size_bytes": attrs.int(),
        "url": attrs.string(),
    },
)

# http_archive whose unpacked tree is remotely cached.
# The prelude's http_archive never sets `allow_cache_upload` on its unpack
# action, so its output can be read from the cache but never repopulates it.
# The tree is a pure function of the sha256-pinned archive, so publishing it
# is safe, and a warm cache serves the tree without contacting the origin.
# The tree carries the target's name, as the prelude's http_archive's does;
# the crate_root paths reindeer writes start with it.
def _cached_http_archive_impl(ctx: AnalysisContext) -> list[Provider]:
    archive = ctx.actions.declare_output("archive")
    ctx.actions.download_file(
        archive.as_output(),
        ctx.attrs.urls[0],
        sha256 = ctx.attrs.sha256,
        size_bytes = ctx.attrs.size_bytes,
    )
    out = ctx.actions.declare_output(ctx.label.name, dir = True)
    if ctx.attrs.decompressor:
        # The worker's tar has no zstd support and its xz decoder caps the
        # dictionary at 64 MiB; such archives decompress through the pinned
        # tool first, to a temp file (its own statement) so set -e catches a
        # decompression failure.
        # The tool may be several words (a loader and its arguments), so it
        # arrives shell-quoted in one argument and is run through eval.
        extract = 'eval "$decompress" -dc \'"$archive"\' >"$plain"; tar -x -f "$plain" -C "{dest}"'
        tool_args = [cmd_args(ctx.attrs.decompressor[RunInfo], quote = "shell", delimiter = " ")]
        arg_prefix = 'set -eu; decompress="$1"; archive="$2"; out="$3"; shift 3; plain="$(mktemp)"'
    else:
        extract = 'tar -x -f "$archive" -C "{dest}"'
        tool_args = []
        arg_prefix = 'set -eu; archive="$1"; out="$2"; shift 2'

    paths = ctx.attrs.paths + ([ctx.attrs.strip_prefix] if ctx.attrs.strip_prefix else [])
    if paths:
        # tar's own path-selection argument is broken for directory
        # entries on the platforms this runs on: it extracts them fine but
        # still reports "not found" and exits nonzero. Extract everything
        # to a scratch dir and move the wanted (already
        # `strip_components`-deep) subtrees' entries out by hand instead.
        # paths must be disjoint (no path nested under another), since
        # entries from each land directly in the shared "$out".
        # The scratch dir sits next to "$out", on the same filesystem, so the
        # moves below are renames that keep hardlinks; a scratch under a tmpfs
        # $TMPDIR would make them cross-fs copies and break the links.
        script = arg_prefix + '; mkdir -p "$out"; tmp="$(mktemp -d "$out.XXXXXX")"; ' + \
                 extract.format(dest = "$tmp") + \
                 '; for p in "$@"; do for e in "$tmp/$p"/* "$tmp/$p"/.[!.]* "$tmp/$p"/..?*; do ' + \
                 'if [ -e "$e" ]; then mv "$e" "$out/"; fi; done; done'
    else:
        script = arg_prefix + '; mkdir -p "$out"; ' + \
                 extract.format(dest = "$out") + \
                 ' --strip-components={} "$@"'.format(ctx.attrs.strip_components)

    cmd = cmd_args(*(["/bin/sh", "-c", script, "unpack"] + tool_args + [archive, out.as_output()] + paths))
    ctx.actions.run(
        cmd,
        category = "cached_http_archive",
        allow_cache_upload = True,
    )
    sub_targets = {
        path: [DefaultInfo(default_output = out.project(path))]
        for path in ctx.attrs.sub_targets
    }
    return [DefaultInfo(default_output = out, sub_targets = sub_targets)]

cached_http_archive = rule(
    impl = _cached_http_archive_impl,
    attrs = {
        # Set when tar cannot decompress the archive itself.
        "decompressor": attrs.option(attrs.exec_dep(providers = [RunInfo]), default = None),
        # Top-level archive paths to extract; empty extracts everything.
        "paths": attrs.list(attrs.string(), default = []),
        "sha256": attrs.string(),
        # The byte size lets buck2 form the CAS digest (sha256:size) without a
        # HEAD to the origin, so a cached blob is served without contacting it.
        "size_bytes": attrs.int(),
        "strip_components": attrs.int(default = 0),
        # The prelude http_archive's spelling of a single path, as reindeer
        # writes it.
        "strip_prefix": attrs.option(attrs.string(), default = None),
        "sub_targets": attrs.list(attrs.string(), default = []),
        "urls": attrs.list(attrs.string()),
    },
)
