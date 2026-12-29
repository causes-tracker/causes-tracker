#!/usr/bin/env bash
# Checks the committed crate graph is what the generator writes now.
#
# Invoked as: stale_test.sh <generated BUCK> <committed BUCK> <out>
set -euo pipefail

if ! diff -u "$2" "$1" >&2; then
	echo >&2 "FAIL: third_party/crates/BUCK is stale; run: buck2 run //:crate_graph"
	exit 1
fi
echo ok >"$3"
