# The brig-new dialog's pure functions, checked with node from the caller's
# PATH (the tests' own PATH holds only fakes and the system).

test_names_js() {
	local node
	node=$(PATH="$ORIG_PATH" command -v node) || { echo "node not found; skipped" >&2; return 0; }
	"$node" "$ROOT/test/names.test.mjs"
}
