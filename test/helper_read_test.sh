# profiles, policies, check-dir.

test_profiles_lists_every_profile() {
	fake brig agent-ls "$FIX/brig-agent-ls.json"
	helper profiles
	assert_rc 0
	assert_eq "$OUT" "claude-code
codex
herdr
herdr-team
ubuntu"
}

test_profiles_fails_when_none() {
	printf '{"apiVersion":"brig.sh/v1alpha1","kind":"AgentList","data":[]}\n' >"$T/a"
	fake brig agent-ls "$T/a"
	helper profiles
	assert_rc 1
	assert_contains "$ERR" "no profile"
}

test_policies_marks_profile_bound() {
	fake brig policy-ls "$FIX/brig-policy-ls.txt"
	helper policies herdr
	assert_rc 0
	assert_eq "$OUT" "devwork	0
readonly	1
team-dev	0
cloud-ro	0"
}

test_policies_bound_in_a_list() {
	fake brig policy-ls "$FIX/brig-policy-ls.txt"
	helper policies herdr-team
	assert_eq "$(printf '%s\n' "$OUT" | grep team-dev)" "team-dev	1"
}

test_agent_prints_binary_and_profile_kind() {
	# The profile's kind comes after volumes that have a kind of their own.
	fake brig agent-show "$FIX/brig-agent-show-herdr.json"
	helper agent herdr
	assert_rc 0
	assert_eq "$OUT" "claude
agent"
	assert_eq "$(calls)" "brig agent show herdr --json"
}

test_agent_shell_profile() {
	printf '{\n  "name": "ubuntu",\n  "binary": "bash",\n  "kind": "shell"\n}\n' >"$T/a"
	fake brig agent-show "$T/a"
	helper agent ubuntu
	assert_rc 0
	assert_eq "$OUT" "bash
shell"
}

test_agent_refuses_odd_binary() {
	printf '{"name": "x", "binary": "claude; rm -rf /", "kind": "agent"}\n' >"$T/a"
	fake brig agent-show "$T/a"
	helper agent x
	assert_rc 1
	assert_contains "$ERR" "no program to start"
}

test_agent_fails_when_brig_does() {
	printf 'no such profile\n' >"$T/a"
	fake brig agent-show "$T/a" 1
	helper agent nosuch
	assert_rc 1
	assert_contains "$ERR" "brig agent show nosuch"
}

test_agent_rejects_bad_profile() {
	helper agent "Co dex"
	assert_rc 1
	assert_eq "$(calls)" ""
}

test_policies_rejects_bad_profile() {
	helper policies Codex
	assert_rc 1
	assert_eq "$(calls)" ""
}

refuses() {
	helper check-dir "$1"
	[ "$RC" = 1 ] || fail "check-dir $1: exit $RC, want 1"
	[ -n "$ERR" ] || fail "check-dir $1: no reason on stderr"
}

test_check_dir_refuses_root_and_home() {
	refuses /
	refuses "$HOME"
	refuses "$T"
}

test_check_dir_refuses_home_dot_dirs_and_library() {
	mkdir -p "$HOME/.ssh" "$HOME/.config/x" "$HOME/Library/x"
	refuses "$HOME/.ssh"
	refuses "$HOME/.config/x"
	refuses "$HOME/Library/x"
}

test_check_dir_refuses_system_dirs() {
	refuses /usr/local
	refuses /etc
}

test_check_dir_refuses_path_dirs() {
	mkdir -p "$T/tools/bin" "$T/p"
	PATH="$T/tools/bin:$PATH" helper check-dir "$T/tools/bin"
	assert_rc 1
	PATH="$T/tools/bin:$PATH" helper check-dir "$T/tools"
	assert_rc 1
}

test_check_dir_refuses_missing() {
	refuses "$T/nope"
}

test_check_dir_accepts_project() {
	mkdir -p "$T/code/api"
	helper check-dir "$T/code/api"
	assert_rc 0
	assert_eq "$OUT" "$T/code/api"
}

test_check_dir_resolves_symlink() {
	mkdir -p "$T/code/api"; ln -s "$T/code/api" "$T/link"
	helper check-dir "$T/link"
	assert_eq "$OUT" "$T/code/api"
}

test_check_dir_notes_worktree() {
	mkdir -p "$T/code/wt"; echo "gitdir: /elsewhere" >"$T/code/wt/.git"
	helper check-dir "$T/code/wt"
	assert_rc 0
	assert_eq "$OUT" "$T/code/wt
worktree"
}

test_check_dir_notes_git_checkout() {
	mkdir -p "$T/code/repo/.git"
	helper check-dir "$T/code/repo"
	assert_rc 0
	assert_eq "$OUT" "$T/code/repo
git"
}

test_check_dir_plain_folder_has_no_note() {
	mkdir -p "$T/code/plain"
	helper check-dir "$T/code/plain"
	assert_rc 0
	assert_eq "$OUT" "$T/code/plain"
}

test_check_dir_handles_spaces() {
	mkdir -p "$T/code/my app"
	helper check-dir "$T/code/my app"
	assert_rc 0
	assert_eq "$OUT" "$T/code/my app"
}

test_unknown_subcommand_is_usage() {
	helper frobnicate
	assert_rc 2
	assert_contains "$ERR" "usage"
}

test_check_dir_refuses_linked_mod_checkouts() {
	# A mod linked into the app from a checkout runs from that checkout: a
	# guest that can write it gets code the app reloads on the host.
	mkdir -p "$T/code/othermod/mods/x" "$HOME/.config/herdr-app/mods"
	ln -s "$T/code/othermod/mods/x" "$HOME/.config/herdr-app/mods/x"
	refuses "$T/code/othermod"
	refuses "$T/code/othermod/mods/x"
	refuses "$T/code"
	assert_contains "$ERR" "runs mod code from"
	assert_contains "$ERR" "othermod/mods/x"
}

test_check_dir_refuses_app_home_override() {
	mkdir -p "$T/apphome/mods/y" "$T/code/p"
	HERDR_APP_HOME="$T/apphome" helper check-dir "$T/apphome/mods/y"
	assert_rc 1
}

test_check_dir_refuses_own_folder() {
	refuses "$ROOT/mods/brig-new"
	refuses "$ROOT"
}

test_check_dir_refuses_file_linked_into_a_mod() {
	mkdir -p "$T/code/x/src" "$HOME/.config/herdr-app/mods/m/lib"
	: >"$T/code/x/src/main.js"
	ln -s "$T/code/x/src/main.js" "$HOME/.config/herdr-app/mods/m/lib/main.js"
	refuses "$T/code/x/src"
	refuses "$T/code/x"
}

test_check_dir_refuses_dangling_mod_link_target() {
	mkdir -p "$HOME/.config/herdr-app/mods" "$T/code/later"
	ln -s "$T/code/later/mod" "$HOME/.config/herdr-app/mods/later"
	refuses "$T/code/later"
}

test_check_dir_refuses_dot_named_mod() {
	mkdir -p "$T/code/hidden/m" "$HOME/.config/herdr-app/mods"
	ln -s "$T/code/hidden/m" "$HOME/.config/herdr-app/mods/.m"
	refuses "$T/code/hidden"
}

test_check_dir_still_accepts_unrelated_project() {
	mkdir -p "$T/code/x/src" "$T/code/y" "$HOME/.config/herdr-app/mods/m"
	ln -s "$T/code/x/src/main.js" "$HOME/.config/herdr-app/mods/m/main.js"
	helper check-dir "$T/code/y"
	assert_rc 0
}

test_check_dir_follows_linked_folders_in_mods() {
	mkdir -p "$T/code/m" "$T/code/deep/lib" "$HOME/.config/herdr-app/mods"
	ln -s "$T/code/m" "$HOME/.config/herdr-app/mods/m"
	ln -s "$T/code/deep/lib" "$T/code/m/lib"           # a linked folder inside the mod
	mkdir -p "$T/code/far"; : >"$T/code/far/x.js"
	ln -s "$T/code/far/x.js" "$T/code/deep/lib/x.js"   # a link inside that folder
	refuses "$T/code/far"
}

test_check_dir_ends_link_loops() {
	mkdir -p "$T/code/a" "$T/code/ok" "$HOME/.config/herdr-app/mods"
	ln -s "$T/code/a" "$HOME/.config/herdr-app/mods/a"
	ln -s "$T/code/a" "$T/code/a/self"
	helper check-dir "$T/code/ok"
	assert_rc 0
	refuses "$T/code/a"
}

test_check_dir_fails_closed_past_link_depth() {
	local i
	mkdir -p "$T/code/ok" "$HOME/.config/herdr-app/mods"
	for i in 0 1 2 3 4 5 6 7 8 9 10; do mkdir -p "$T/chain/$i"; done
	for i in 0 1 2 3 4 5 6 7 8 9; do ln -s "$T/chain/$((i + 1))" "$T/chain/$i/next"; done
	ln -s "$T/chain/0" "$HOME/.config/herdr-app/mods/chain"
	refuses "$T/code/ok"
	assert_contains "$ERR" "symlink"
}

test_check_dir_fails_closed_on_newline_link_name() {
	mkdir -p "$T/code/far" "$HOME/.config/herdr-app/mods/m"
	ln -s "$T/code/far" "$HOME/.config/herdr-app/mods/m/a
b"
	refuses "$T/code/far"
}

upper() { printf '%s' "$1" | tr '[:lower:]' '[:upper:]'; }

test_check_dir_refuses_other_case() {
	# APFS and HFS+ are case-insensitive by default: /USERS/YOU/.SSH is ~/.ssh.
	mkdir -p "$HOME/.ssh"
	[ -d "$(upper "$HOME/.ssh")" ] || { echo "case-sensitive disk; skipped" >&2; return 0; }
	refuses "$(upper "$HOME/.ssh")"
	refuses "$(upper "$HOME")"
	refuses "$(upper "$ROOT/mods/brig-new")"
}

test_check_dir_prints_canonical_case() {
	mkdir -p "$T/code/Api"
	[ -d "$T/code/API" ] || { echo "case-sensitive disk; skipped" >&2; return 0; }
	helper check-dir "$T/code/API"
	assert_rc 0
	assert_eq "$OUT" "$T/code/Api"
}

test_check_dir_refuses_newline_in_path() {
	mkdir -p "$T/code/a
b" "$T/code/a"
	refuses "$T/code/a
b"
}

test_check_dir_fails_closed_on_unresolvable_relative_link() {
	mkdir -p "$T/code/ok" "$HOME/.config/herdr-app/mods"
	ln -s "../../nowhere/at/all/mod" "$HOME/.config/herdr-app/mods/gone"
	refuses "$T/code/ok"
}

test_check_dir_refuses_app_home_from_own_path() {
	# The helper runs as <app home>/mods/<self>/brig-sandbox: that app home
	# counts even when HERDR_APP_HOME names another.
	mkdir -p "$T/app/mods/self" "$T/app/mods/other" "$T/elsewhere"
	cp "$HELPER" "$T/app/mods/self/brig-sandbox"
	OUT=$(HERDR_APP_HOME="$T/elsewhere" /bin/bash "$T/app/mods/self/brig-sandbox" check-dir "$T/app/mods/other" 2>/dev/null) && RC=0 || RC=$?
	assert_rc 1
}

test_check_dir_follows_file_link_chains() {
	mkdir -p "$T/code/hop" "$T/code/final" "$HOME/.config/herdr-app/mods/m"
	: >"$T/code/final/main.js"
	ln -s "$T/code/final/main.js" "$T/code/hop/main.js"
	ln -s "$T/code/hop/main.js" "$HOME/.config/herdr-app/mods/m/main.js"
	refuses "$T/code/final"
	refuses "$T/code/hop"
}

test_check_dir_fails_closed_on_endless_file_link_chain() {
	mkdir -p "$T/code/ok" "$T/code/l" "$HOME/.config/herdr-app/mods/m"
	ln -s "$T/code/l/b" "$T/code/l/a"
	ln -s "$T/code/l/a" "$T/code/l/b"
	ln -s "$T/code/l/a" "$HOME/.config/herdr-app/mods/m/main.js"
	refuses "$T/code/ok"
}

test_check_dir_follows_folder_link_chains() {
	mkdir -p "$T/a" "$T/real" "$HOME/.config/herdr-app/mods"
	ln -s "$T/real" "$T/a/dirlink"
	ln -s "$T/a/dirlink" "$HOME/.config/herdr-app/mods/m"
	refuses "$T/real"
	refuses "$T/a"   # holds a link the mod goes through
}

test_check_dir_records_links_inside_a_path() {
	mkdir -p "$T/x" "$T/z" "$HOME/.config/herdr-app/mods/m"
	: >"$T/z/main.js"
	ln -s "$T/z" "$T/x/y"                       # a folder link in the middle
	ln -s "$T/x/y/main.js" "$HOME/.config/herdr-app/mods/m/main.js"
	refuses "$T/z"
	refuses "$T/x"
}
