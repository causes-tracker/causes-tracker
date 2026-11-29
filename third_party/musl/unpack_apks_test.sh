#!/usr/bin/env bash
# Unpacks stand-in packages: distinct paths land together, and a path two
# packages ship is refused.
#
# Invoked as: unpack_apks_test.sh <unpack_apks.sh> <out>
set -euo pipefail

unpack="$1"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# package NAME FILE: a gzip tar holding usr/FILE and the metadata every apk
# carries.
package() {
	mkdir -p "$work/$1/usr"
	echo "$1" >"$work/$1/usr/$2"
	echo "$1" >"$work/$1/.PKGINFO"
	tar -c -z -f "$work/$1.apk" -C "$work/$1" .PKGINFO usr
}
package one a
package two b
package three a

sh "$unpack" "$work/tree" "$work/one.apk" "$work/two.apk"
[ "$(cat "$work/tree/usr/a")" = one ] && [ "$(cat "$work/tree/usr/b")" = two ] || {
	echo >&2 "FAIL: tree holds: $(find "$work/tree")"
	exit 1
}
[ ! -e "$work/tree/.PKGINFO" ] || {
	echo >&2 "FAIL: package metadata left in the tree"
	exit 1
}

if err="$(sh "$unpack" "$work/clash" "$work/one.apk" "$work/three.apk" 2>&1)"; then
	echo >&2 "FAIL: a shared path was accepted"
	exit 1
fi
[[ "$err" == *"usr/a"* ]] || {
	echo >&2 "FAIL: the refusal does not name the path: $err"
	exit 1
}
echo ok >"$2"
