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
    name = "Cargo.toml",
    visibility = ["//third_party/reindeer:"],
)

export_file(
    name = "Cargo.lock",
    visibility = ["//third_party/reindeer:"],
)

shellcheck_package()
