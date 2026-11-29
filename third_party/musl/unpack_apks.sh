#!/bin/sh
# Unpacks Alpine apk packages into one directory, keeping each file's packaged
# path; a path two packages both ship fails the build.
# An apk is a concatenation of gzip tars, read the way stage_runtime.sh reads
# them.
# Usage: unpack_apks.sh <out> <apk>...
set -eu

out="$1"
shift

mkdir -p "$out"
scratch="$(mktemp -d "$out.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
: >"$scratch/paths"
for pkg in "$@"; do
	gzip -dc "$pkg" >"$scratch/payload.tar"
	# Directories and each package's own metadata recur across packages.
	tar -tf "$scratch/payload.tar" | grep -v -e '/$' -e '^\.[A-Za-z]' >>"$scratch/paths"
	tar -xf "$scratch/payload.tar" -C "$out"
done
rm -f "$out"/.PKGINFO "$out"/.SIGN.* "$out"/.pre-* "$out"/.post-* "$out"/.trigger
sort "$scratch/paths" | uniq -d >"$scratch/shared"
if [ -s "$scratch/shared" ]; then
	echo "error: shipped by more than one package:" >&2
	cat "$scratch/shared" >&2
	exit 1
fi
