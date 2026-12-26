#!/bin/sh
# Writes the BUCK file reindeer generates for the cargo workspace.
#
# Invoked from the cell root as:
#   buckify.sh <reindeer> <rust_tools> <Cargo.toml> <Cargo.lock> \
#     <reindeer.toml> <out> <member Cargo.toml>...
#
# cargo reads a copy of the workspace holding the manifests alone, each
# member given empty entry points, so editing a member's sources does not
# rerun this.
set -eu

reindeer="$PWD/$1"
tools="$PWD/$2"
manifest="$3"
lock="$4"
config="$5"
out="$6"
shift 6

ws="$(mktemp -d "$PWD/buckify.XXXXXX")"
cp "$manifest" "$ws/Cargo.toml"
cp "$lock" "$ws/Cargo.lock"
chmod u+w "$ws/Cargo.lock"
for member in "$@"; do
	dir="$ws/$(dirname "$member")"
	mkdir -p "$dir/src"
	cp "$member" "$dir/Cargo.toml"
	: >"$dir/src/lib.rs"
	: >"$dir/src/main.rs"
done

# cargo fetches the crates from the registry, into a cache under its home.
export HOME="$ws/home"
mkdir -p "$HOME"

"$reindeer" \
	--third-party-dir "$(dirname "$config")" \
	--manifest-path "$ws/Cargo.toml" \
	--cargo-path "$tools/bin/cargo" \
	--rustc-path "$tools/bin/rustc" \
	-c "$config" \
	buckify --stdout >"$out"

# cargo rewrites a lock file that does not satisfy the manifests, resolving
# against the registry as it is today.
cmp -s "$lock" "$ws/Cargo.lock" || {
	echo >&2 "FAIL: Cargo.lock is out of date with the Cargo.toml files"
	exit 1
}
