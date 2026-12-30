#!/usr/bin/env bash
# Runs a crate's test binary.
#
# Invoked as: run_test.sh <test> <out>
set -euo pipefail

"$1"
echo ok >"$2"
