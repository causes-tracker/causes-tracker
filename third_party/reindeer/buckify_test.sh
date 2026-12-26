#!/usr/bin/env bash
# Checks the committed crate graph is what reindeer generates now.
#
# Invoked as: buckify_test.sh <generated BUCK> <committed BUCK> <out>
set -euo pipefail

diff -u "$2" "$1" >&2 || {
	echo >&2 "FAIL: third_party/crates/BUCK is stale; run: buck2 run //third_party/reindeer:buckify"
	exit 1
}
echo ok >"$3"
