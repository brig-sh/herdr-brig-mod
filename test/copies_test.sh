# Each mod is self-contained: an installer may rename or clone either one.

test_helper_copies_match() {
	cmp "$ROOT/mods/brig-new/brig-sandbox" "$ROOT/mods/brig-remove/brig-sandbox" ||
		fail "the two brig-sandbox copies differ; run script/sync-helper"
}

test_remove_mod_uses_its_own_folder() {
	[ -f "$ROOT/mods/brig-remove/main.js" ] || fail "mods/brig-remove/main.js is missing"
	! grep -n 'mods/brig-new' "$ROOT"/mods/brig-remove/*.js || fail "brig-remove names brig-new's folder"
	grep -q '"mods/brig-remove"' "$ROOT/mods/brig-remove/main.js" || fail "brig-remove does not name its own folder"
}
