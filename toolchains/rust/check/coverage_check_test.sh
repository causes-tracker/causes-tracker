#!/usr/bin/env bash
# Checks coverage_check.sh's verdict on each source of the covered crate, and
# on a file that is no part of it.
#
# Invoked as: coverage_check_test.sh <bash_shims> <coverage_check.sh>
#   <rust_tools> <test> <barely.rs> <lib.rs> <out>
set -euo pipefail

bash="$1/bin/bash"
check="$2"
tools="$3"
test="$4"
barely="$5"
lib="$6"
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT

# expect <pass|fail> <what the check writes> <source>...
expect() {
	local got=pass
	"$bash" "$check" "$tools" "$test" "${@:3}" "$work/out" >"$work/log" 2>&1 || got=fail
	if [ "$got" != "$1" ] || [ "$(cat "$work/out")" != "$2" ]; then
		echo >&2 "FAIL: wanted $1 with '$2', got $got with:"
		cat >&2 "$work/out" "$work/log"
		exit 1
	fi
}

expect pass "ok 3/3 $lib" "$lib"
expect fail "ok 3/3 $lib
FAIL 3/13 $barely" "$lib" "$barely"
expect fail "ok 3/3 $lib
FAIL not in report other.rs" "$lib" other.rs

echo ok >"$7"
