#!/usr/bin/env bash
# Runs every test/*_test.sh. Each file defines test_* functions; each runs in a
# subshell with a fresh temp HOME and fake brig/hc/pgrep first on PATH.
# Exits nonzero if any test fails. Works under macOS /bin/bash (3.2).
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
export ORIG_PATH="$PATH"
pass=0 fail=0
for f in "$ROOT"/test/*_test.sh; do
	for t in $(bash -c ". '$ROOT/test/lib.sh'; . '$f'; declare -F" | awk '$3 ~ /^test_/ { print $3 }'); do
		out=$( ( . "$ROOT/test/lib.sh"; setup; . "$f"; "$t" ) 2>&1 )
		if [ $? -eq 0 ]; then
			pass=$((pass + 1)); printf 'ok   %s %s\n' "$(basename "$f")" "$t"
		else
			fail=$((fail + 1)); printf 'FAIL %s %s\n%s\n' "$(basename "$f")" "$t" "$out" | sed '3,$s/^/     /'
		fi
	done
done
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
