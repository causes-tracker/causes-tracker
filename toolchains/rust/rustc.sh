#!/bin/sh
# Compiles a crate as cargo does: the directories its source reads from the
# environment are absolute, and what its build script printed applies.
# rustc puts its output in place by a rename, which fails on the worker, where
# declared outputs are on another mount, so it is copied there.
#
# Invoked as: rustc.sh <out> <build script's flags, or -> <rustc> <args...>
set -eu

out="$1"
flags="$2"
shift 2
scratch="$(mktemp -d)"
trap 'rm -r "$scratch"' EXIT
export CARGO_MANIFEST_DIR="$PWD/$CARGO_MANIFEST_DIR"
if [ "$flags" != - ]; then
	export OUT_DIR="$PWD/$OUT_DIR"
	sed "s|@OUT_DIR@|$OUT_DIR|g; s|@PWD@|$PWD|g" "$flags" >"$scratch/flags"
	while IFS= read -r line; do
		case "$line" in
		env:*) export "${line#env:}" ;;
		*) set -- "$@" "$line" ;;
		esac
	done <"$scratch/flags"
fi
mkdir "$scratch/out"
"$@" "--remap-path-prefix=$PWD/=" "--out-dir=$scratch/out"
cp "$scratch/out/$(basename "$out")" "$out"
