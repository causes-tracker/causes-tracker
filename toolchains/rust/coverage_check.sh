#!/usr/bin/env bash
# Runs a crate's test, built with coverage instrumentation, and writes how many
# of each source's lines it ran.
# Fails if the test does, if it ran under MIN_PCT percent of a source, or if a
# source is not in its report.
#
# Invoked as: coverage_check.sh <rust_tools> <test> <source>... <out>
set -euo pipefail

MIN_PCT=25

tools="$1/bin"
test="$2"
sources=("${@:3:$#-3}")
out="${!#}"

work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
LLVM_PROFILE_FILE="$work/profraw" "$test"
"$tools/llvm-profdata" merge -sparse "$work/profraw" -o "$work/profdata"
"$tools/llvm-cov" export --format=lcov --instr-profile="$work/profdata" "$test" >"$work/lcov"

{
	cat "$work/lcov"
	printf 'source %s\n' "${sources[@]}"
} | awk -v min_pct="$MIN_PCT" '
/^SF:/ { file = substr($0, 4) }
/^LF:/ { found[file] = substr($0, 4) }
/^LH:/ { hit[file] = substr($0, 4) }
/^source / {
	file = substr($0, 8)
	if (!(file in found)) { print "FAIL not in report " file; failed = 1; next }
	ok = hit[file] * 100 >= min_pct * found[file]
	if (!ok) failed = 1
	print (ok ? "ok" : "FAIL") " " hit[file] "/" found[file] " " file
}
END { exit failed }
' >"$out" || {
	echo >&2 "FAIL: the test has to run $MIN_PCT% of each source's lines; it ran:"
	cat >&2 "$out"
	exit 1
}
