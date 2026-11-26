#!/bin/sh
# Writes third_party/crates/BUCK for the cargo workspace.
#
# Invoked from the cell root as:
#   generate.sh <rust_tools> <Cargo.toml> <Cargo.lock> <crate_overrides.toml> \
#     <out> <member Cargo.toml>... -- <python> <generate.py>
#
# The toolchain's cargo reads a copy of the workspace holding the manifests
# alone, each member given empty entry points, so editing a member's sources
# does not rerun this.
set -eu

tools="$PWD/$1"
manifest="$2"
lock="$3"
overrides="$4"
out="$5"
shift 5

scratch="$(mktemp -d "$PWD/generate.XXXXXX")"
ws="$scratch/workspace"
mkdir "$ws"
cp "$manifest" "$ws/Cargo.toml"
cp "$lock" "$ws/Cargo.lock"
while [ "$1" != -- ]; do
	dir="$ws/$(dirname "$1")"
	mkdir -p "$dir/src"
	cp "$1" "$dir/Cargo.toml"
	: >"$dir/src/lib.rs"
	: >"$dir/src/main.rs"
	shift
done
shift

# The crates are fetched from the registry, into a cache under this home.
export HOME="$scratch/home"
mkdir "$HOME"
export RUSTC="$tools/bin/rustc"
host="$("$RUSTC" -vV | sed -n 's/^host: //p')"

# --locked fails where Cargo.lock does not satisfy the manifests.
workspace() {
	"$tools/bin/cargo" "$@" --locked --manifest-path "$ws/Cargo.toml"
}
tree() {
	workspace tree --workspace --target "$host" --edges "$1" --prefix indent --format '{p}|{f}'
}

workspace metadata --format-version 1 >"$scratch/metadata.json"
tree normal,build >"$scratch/tree"
tree normal,build,dev >"$scratch/dev_tree"

"$@" "$scratch/metadata.json" "$scratch/tree" "$scratch/dev_tree" "$lock" "$overrides" "$out"
