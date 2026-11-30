# targets, target-plan, start create-target, the target jobs, and list and
# remove for a session of a Brigfile target.

DIGEST=sha256:2222222222222222222222222222222222222222222222222222222222222222

STATE() { echo "$XDG_STATE_HOME/brig-sandbox/$1.status"; }

wait_job() {
	local f i line
	f=$(STATE "$1")
	for i in $(seq 1 40); do
		line=$(tail -n 1 "$f" 2>/dev/null || true)
		case "$line" in done* | removed* | error*) printf '%s' "$line"; return 0 ;; esac
		sleep 0.2
	done
	fail "job $1 did not finish; file: $(cat "$f" 2>/dev/null)"
}

# A project with a Brigfile and a file: profile; prints its path.
brig_project() {
	local d="$T/code/${1:-api}"
	mkdir -p "$d/.brig"
	printf 'apiVersion: brig.sh/v1alpha1\n' >"$d/Brigfile"
	printf 'name: demo-tool\nkind: agent\nbinary: "bash"   # the entry point\n' >"$d/.brig/tool.yaml"
	printf '%s' "$d"
}

# A brig that can reach a session of a target, and the brig output a plan
# of session api of target dev in <dir> gives.
new_brig() {
	printf '  brig sh --target NAME [--session NAME] [-f PATH] [-- command...]\n' >"$FAKE_DIR/brig-sh.out"
	fake brig target-ls "$FIX/brig-target-ls.json"
	[ -n "${1:-}" ] || return 0
	sed "s|ROOT|$1|g" "$FIX/brig-plan-target.json" >"$FAKE_DIR/brig-plan.out"
	printf '{"apiVersion":"brig.sh/v1alpha1","kind":"SandboxList","data":{"sandboxes":[]}}\n' >"$FAKE_DIR/brig-ls.out"
}

unapproved_run() {
	fake brig run "$FIX/brig-run-target-unapproved.json" 8
	sed "s|ROOT|$1|g" "$FIX/brig-run-target-plan.txt" >"$FAKE_DIR/brig-run.err"
}

test_targets_none_without_a_brigfile() {
	mkdir -p "$T/code/plain"
	new_brig
	helper targets "$T/code/plain"
	assert_rc 0
	assert_eq "$OUT" ""
	assert_not_contains "$(calls)" "target ls"
}

test_targets_lists_the_default_first() {
	local d; d=$(brig_project)
	new_brig
	helper targets "$d"
	assert_rc 0
	assert_eq "$OUT" "dev	1
ci	0"
	assert_contains "$(calls)" "brig target ls -f $d/Brigfile --json"
}

test_targets_needs_a_brig_that_reaches_them() {
	local d; d=$(brig_project)
	fake brig target-ls "$FIX/brig-target-ls.json"
	helper targets "$d"
	assert_rc 1
	assert_contains "$ERR" "update Brig"
	assert_not_contains "$(calls)" "target ls"
}

test_targets_refuse_a_path_hc_cannot_run() {
	local d="$T/code/my project"
	mkdir -p "$d"; : >"$d/Brigfile"
	new_brig
	helper targets "$d"
	assert_rc 1
	assert_contains "$ERR" "special characters"
}

test_targets_refuse_an_unmountable_folder() {
	: >"$HOME/Brigfile"
	new_brig
	helper targets "$HOME"
	assert_rc 1
	assert_contains "$ERR" "Can't mount"
}

test_target_plan_boots_nothing_and_prints_the_approval() {
	local d; d=$(brig_project)
	new_brig "$d"
	unapproved_run "$d"
	helper target-plan "$d" dev api
	assert_rc 0
	assert_eq "$(printf '%s\n' "$OUT" | sed -n 1,4p)" "$DIGEST
brig--dev.api-0123456789abcdef0123
bash
agent"
	assert_contains "$(printf '%s\n' "$OUT" | sed -n 5p)" '"args": [        "scripts/dev.sh",        "--with \"db\""      ]'
	assert_contains "$OUT" "APPROVAL     $DIGEST"
	assert_not_contains "$OUT" "is not the approval"
	assert_contains "$(calls)" "brig run -d --target dev --session api -f $d/Brigfile --json --approve sha256:0000000000000000000000000000000000000000000000000000000000000000"
}

test_target_plan_reads_a_builtin_profile() {
	local d; d=$(brig_project)
	new_brig "$d"
	sed -i.bak 's|"file:.brig/tool.yaml"|"builtin:claude-code"|' "$FAKE_DIR/brig-plan.out"
	fake brig agent-show "$FIX/brig-agent-show-herdr.json"
	unapproved_run "$d"
	helper target-plan "$d" dev api
	assert_rc 0
	assert_eq "$(printf '%s\n' "$OUT" | sed -n 3,4p)" "claude
agent"
	assert_contains "$(calls)" "brig agent show claude-code --json"
}

test_target_plan_leaves_the_program_out_when_unreadable() {
	local d; d=$(brig_project)
	printf 'binary: $(touch /tmp/x)\n' >"$d/.brig/tool.yaml"
	new_brig "$d"
	unapproved_run "$d"
	helper target-plan "$d" dev api
	assert_rc 0
	assert_eq "$(printf '%s\n' "$OUT" | sed -n 3,4p | tr -d '\n')" ""
	assert_contains "$(printf '%s\n' "$OUT" | sed -n 5p)" '"kind": "Plan"'
}

test_target_plan_refuses_a_session_that_exists() {
	local d; d=$(brig_project)
	new_brig "$d"
	printf '{"data":{"sandboxes":[{"sandbox": "brig--dev.api-0123456789abcdef0123","state":"stopped"}]}}\n' >"$FAKE_DIR/brig-ls.out"
	helper target-plan "$d" dev api
	assert_rc 1
	assert_contains "$ERR" "already has session api of target dev"
	assert_not_contains "$(calls)" "brig run"
}

test_target_plan_says_why_brig_refused() {
	local d; d=$(brig_project)
	new_brig "$d"
	printf '{"data":{"exit":1,"error":"the sandbox of session api of target dev was booted with \\"another\\" configuration"}}\n' >"$FAKE_DIR/brig-run.out"
	echo 1 >"$FAKE_DIR/brig-run.rc"
	helper target-plan "$d" dev api
	assert_rc 1
	assert_eq "$ERR" 'the sandbox of session api of target dev was booted with "another" configuration'
}

test_target_plan_rejects_bad_input() {
	local d; d=$(brig_project)
	new_brig "$d"
	helper target-plan "$d" 'dev;x' api
	assert_rc 1
	helper target-plan "$d" dev 'API'
	assert_rc 1
	assert_eq "$(calls | grep -c 'brig run' || true)" "0"
}

test_create_target_happy_path() {
	local d; d=$(brig_project)
	new_brig "$d"
	helper start create-target "$d" dev api "$DIGEST" '["bash","scripts/dev.sh"]'
	assert_rc 0
	assert_eq "$OUT" "+target@api"
	assert_eq "$(wait_job +target@api)" 'done	api	/work/api	["bash","scripts/dev.sh"]'
	local c; c=$(calls | grep -e '^brig run' -e '^hc machine add')
	assert_eq "$c" "brig run -d --target dev --session api -f $d/Brigfile --json --approve $DIGEST
hc machine add --via brig -q exec --target dev --session api -f $d/Brigfile -- sh -c --name api --install --json"
}

test_create_target_for_a_shell() {
	local d; d=$(brig_project)
	new_brig "$d"
	helper start create-target "$d" dev api "$DIGEST" -
	assert_rc 0
	assert_eq "$(wait_job +target@api)" "done	api	/work/api	-"
}

test_create_target_refuses_a_changed_plan() {
	local d; d=$(brig_project)
	new_brig "$d"
	helper start create-target "$d" dev api "$DIGEST" -
	assert_rc 0
	fake brig run "$FIX/brig-run-target-unapproved.json" 8
	local last; last=$(wait_job +target@api)
	assert_contains "$last" "error	The Brigfile or a file it names changed"
	assert_not_contains "$(calls)" "brig rm"
	assert_not_contains "$(calls)" "machine add"
}

test_create_target_undoes_on_machine_add_failure() {
	local d; d=$(brig_project)
	new_brig "$d"
	echo 1 >"$FAKE_DIR/hc-machine-add.rc"
	helper start create-target "$d" dev api "$DIGEST" -
	assert_rc 0
	local last; last=$(wait_job +target@api)
	assert_eq "$last" "error	hc couldn't add session api of target dev as a machine. The session was removed."
	assert_contains "$(calls)" "brig rm --target dev --session api -f $d/Brigfile"
}

test_create_target_says_what_is_left() {
	local d; d=$(brig_project)
	new_brig "$d"
	echo 1 >"$FAKE_DIR/brig-run.rc"
	echo 4 >"$FAKE_DIR/brig-rm.rc"
	helper start create-target "$d" dev api "$DIGEST" -
	local last; last=$(wait_job +target@api)
	assert_contains "$last" "brig run failed for session api of target dev, and the session may still exist"
	assert_contains "$last" "brig rm --target dev --session api -f $d/Brigfile"
}

test_create_target_after_a_failed_boot_left_nothing() {
	local d; d=$(brig_project)
	new_brig "$d"
	echo 1 >"$FAKE_DIR/brig-run.rc"
	echo 3 >"$FAKE_DIR/brig-rm.rc"
	helper start create-target "$d" dev api "$DIGEST" -
	assert_contains "$(wait_job +target@api)" "Nothing was left behind."
}

test_start_create_target_rejects_bad_input() {
	local d; d=$(brig_project)
	new_brig "$d"
	helper start create-target "$d" dev api sha256:abc -
	assert_rc 1
	assert_contains "$ERR" "digest"
	helper start create-target "$d" dev api "$DIGEST" "$(printf '["a",\n"b"]')"
	assert_rc 1
	helper start create-target "$d" 'dev x' api "$DIGEST" -
	assert_rc 1
	mkdir -p "$T/code/plain"
	helper start create-target "$T/code/plain" dev api "$DIGEST" -
	assert_rc 1
	assert_contains "$ERR" "has no Brigfile"
	assert_not_contains "$(calls)" "brig run"
}

test_start_create_target_refuses_taken_names() {
	local d; d=$(brig_project)
	new_brig "$d"
	printf '{"data":{"sandboxes":[{"sandbox": "brig--dev.api-0123456789abcdef0123"}]}}\n' >"$FAKE_DIR/brig-ls.out"
	helper start create-target "$d" dev api "$DIGEST" -
	assert_rc 1
	assert_contains "$ERR" "already has session api"
	new_brig "$d"
	fake hc machine-ls "$FIX/hc-machine-ls-target.json"
	helper start create-target "$d" dev api "$DIGEST" -
	assert_rc 1
	assert_contains "$ERR" "machine named api"
	assert_not_contains "$(calls)" "brig run"
}

test_list_shows_target_sessions() {
	fake hc machine-ls "$FIX/hc-machine-ls-target.json"
	helper list
	assert_rc 0
	assert_eq "$OUT" "api	+target@api	dev · api · /home/you/code/demo
cc	claude-code@cc	claude-code@cc"
}

test_remove_target_session() {
	fake hc machine-ls "$FIX/hc-machine-ls-target.json"
	helper start remove +target@api api
	assert_rc 0
	assert_eq "$OUT" "+target@api"
	assert_eq "$(wait_job +target@api)" "removed"
	local c; c=$(calls | grep -e '^hc machine rm' -e '^brig rm' -e '^pgrep')
	assert_eq "$c" "hc machine rm api
brig rm --target dev --session api -f /home/you/code/demo/Brigfile"
}

test_remove_target_session_already_gone() {
	fake hc machine-ls "$FIX/hc-machine-ls-target.json"
	echo 3 >"$FAKE_DIR/brig-rm.rc"
	helper start remove +target@api api
	assert_eq "$(wait_job +target@api)" "removed"
}

test_remove_target_session_failure_gives_the_command() {
	fake hc machine-ls "$FIX/hc-machine-ls-target.json"
	echo 1 >"$FAKE_DIR/brig-rm.rc"
	helper start remove +target@api api
	assert_eq "$(wait_job +target@api)" "error	brig rm failed for session api of target dev. To remove it, run brig rm --target dev --session api -f /home/you/code/demo/Brigfile."
}

test_start_remove_target_needs_a_target_machine() {
	fake hc machine-ls "$FIX/hc-machine-ls-target.json"
	helper start remove +target@cc cc
	assert_rc 1
	assert_contains "$ERR" "no machine named cc that reaches a session"
	helper start remove +target@gone gone
	assert_rc 1
	assert_contains "$ERR" "no machine named gone"
	helper start remove +target@API api
	assert_rc 1
}
