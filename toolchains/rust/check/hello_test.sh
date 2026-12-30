#!/usr/bin/env bash
# Runs hello as each toolchain built it and checks the library's greeting and
# the proc macro's expansion came through, and that only the development build
# has debug assertions, which rustc turns on when it does not optimise.
#
# Invoked as: hello_test.sh <hello> <hello_dev> <out>
set -euo pipefail

expect() {
	local got
	got="$("$1")"
	[ "$got" = "$2" ] || {
		echo >&2 "FAIL: $1 printed: $got"
		exit 1
	}
}

expect "$1" "hello from rustc 42 debug_assertions=false"
expect "$2" "hello from rustc 42 debug_assertions=true"
echo ok >"$3"
