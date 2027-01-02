#!/usr/bin/env bash
# Checks the committed crate graph is what the generator writes now.
#
# Invoked as: stale_test.sh <generated directory> <committed file>... <out>
set -euo pipefail

generated="$1"
shift
while [ $# -gt 1 ]; do
	if ! diff -u "$1" "$generated/$(basename "$1")" >&2; then
		echo >&2 "FAIL: $(basename "$1") is stale; run: buck2 run //:crate_graph"
		exit 1
	fi
	shift
done
echo ok >"$1"
