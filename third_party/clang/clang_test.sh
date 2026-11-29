#!/usr/bin/env bash
# Compiles C that needs the staged C library's, kernel's and compiler's
# headers.
#
# Invoked as: clang_test.sh <clang_tools> <tree> <out>
set -euo pipefail

tools="$1"
tree="$2"

"$tools/bin/clang" --target=x86_64-unknown-linux-musl --sysroot="$tree" \
	-resource-dir="$tree/usr/lib/clang/17" -c -x c - -o /dev/null <<'C'
#include <linux/limits.h>
#include <emmintrin.h>
#include <stdio.h>

int hello(void) { return printf("%d\n", PATH_MAX); }
C
echo ok >"$3"
