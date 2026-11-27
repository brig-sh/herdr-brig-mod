# Shared test helpers. setup() gives each test a temp HOME, a FAKE_DIR the
# fakes read from, and PATH with the fakes first.
ROOT=${ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}
HELPER="$ROOT/mods/brig-new/brig-sandbox"
FIX="$ROOT/test/fixtures"

setup() {
	T=$(cd "$(mktemp -d)" && pwd -P)
	export HOME="$T/home" FAKE_DIR="$T/fake" XDG_STATE_HOME="$T/state"
	mkdir -p "$HOME" "$FAKE_DIR"
	export PATH="$ROOT/test/fakes:/usr/bin:/bin:/usr/sbin:/sbin"
	trap 'rm -rf "$T"' EXIT
}

# fake <cmd> <first-arg> <stdout-file> [rc]
fake() {
	cp "$3" "$FAKE_DIR/$1-$2.out"
	[ -z "${4:-}" ] || echo "$4" >"$FAKE_DIR/$1-$2.rc"
}

# Runs the helper; sets OUT, ERR, RC.
helper() {
	OUT=$(/bin/bash "$HELPER" "$@" 2>"$T/err") && RC=0 || RC=$?
	ERR=$(cat "$T/err")
}

calls() { cat "$FAKE_DIR/calls.log" 2>/dev/null || true; }

fail() { echo "  $*" >&2; exit 1; }
assert_eq() { [ "$1" = "$2" ] || fail "expected [$2]
  got      [$1]"; }
assert_rc() { [ "$RC" = "$1" ] || fail "exit $RC, want $1 (stderr: $ERR)"; }
assert_contains() { case "$1" in *"$2"*) ;; *) fail "[$1] does not contain [$2]" ;; esac; }
assert_not_contains() { case "$1" in *"$2"*) fail "[$1] contains [$2]" ;; esac; }
