#!/usr/bin/env bash
# Checks a committed directory holds what its generator writes now.
#
# Invoked as: stale_test.sh <generated> <committed> <target that updates it> <out>
set -euo pipefail

if ! diff -ru "$2" "$1" >&2; then
	echo >&2 "FAIL: $2 is stale; run: buck2 run $3"
	exit 1
fi
echo ok >"$4"
