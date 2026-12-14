# list, start remove, remove (the job).

quiet_remove() {
	echo 1 >"$FAKE_DIR/pgrep--f.rc"   # no brig exec running
	export BRIG_SANDBOX_WATCH_SECS=0 BRIG_SANDBOX_EXEC_WAIT_TRIES=1
}

wait_job() {
	local f="$XDG_STATE_HOME/brig-sandbox/$1.status" i line
	for i in $(seq 1 50); do
		line=$(tail -n 1 "$f" 2>/dev/null || true)
		case "$line" in done* | removed* | error*) printf '%s' "$line"; return 0 ;; esac
		sleep 0.2
	done
	fail "job $1 did not finish; file: $(cat "$f" 2>/dev/null)"
}

test_list_shows_only_brig_sandboxes() {
	fake hc machine-ls "$FIX/hc-machine-ls.json"
	helper list
	assert_rc 0
	# cc has the plain via of a machine added before herdr-core 0.1.23.
	assert_eq "$OUT" "viaspike2	herdr@viaspike2
api	herdr-team@api"
}

test_list_empty() {
	printf '{"machines":[]}\n' >"$T/m"; fake hc machine-ls "$T/m"
	helper list
	assert_rc 0
	assert_eq "$OUT" ""
}

test_remove_order() {
	quiet_remove
	fake brig policy-ls "$FIX/brig-policy-ls.txt"
	helper start remove herdr@api api
	assert_rc 0
	assert_eq "$(wait_job herdr@api)" "removed"
	local c; c=$(calls | grep -E '^(hc machine rm|brig rm|brig policy detach)' | head -3)
	assert_eq "$c" "hc machine rm api
brig rm herdr@api
brig policy detach devwork herdr -n api"
}

test_remove_uses_machine_name_for_hc() {
	quiet_remove
	helper start remove herdr@api renamed
	wait_job herdr@api >/dev/null
	assert_contains "$(calls)" "hc machine rm renamed"
	assert_contains "$(calls)" "brig rm herdr@api"
}

test_remove_retries_then_gives_the_command() {
	quiet_remove
	printf 'REF SANDBOX STATE WORKSPACE\nherdr@api brig-herdr-api running /x\n' >"$T/ls"
	fake brig ls "$T/ls"
	helper start remove herdr@api api
	local last; last=$(wait_job herdr@api)
	assert_contains "$last" "error	"
	assert_contains "$last" "brig rm herdr@api"
	assert_eq "$(calls | grep -c '^brig rm herdr@api')" "5"
}

test_remove_stops_if_machine_stays() {
	quiet_remove
	echo 1 >"$FAKE_DIR/hc-machine-rm.rc"
	fake hc machine-ls "$FIX/hc-machine-ls.json"
	helper start remove herdr@viaspike2 viaspike2
	assert_contains "$(wait_job herdr@viaspike2)" "error	"
	assert_not_contains "$(calls)" "brig rm"
}

test_remove_goes_on_after_exec_wait() {
	export BRIG_SANDBOX_WATCH_SECS=0 BRIG_SANDBOX_EXEC_WAIT_TRIES=1   # pgrep says one runs
	helper start remove herdr@api api
	assert_eq "$(wait_job herdr@api)" "removed"
	assert_contains "$(calls)" "brig rm herdr@api"
}

test_start_remove_rejects_bad_input() {
	helper start remove "herdr@Api" api
	assert_rc 1
	helper start remove "co;dex@api" api
	assert_rc 1
	helper start remove "herdr@api" "Bad Name"
	assert_rc 1
	assert_eq "$(calls)" ""
}

test_progress_names_remove_jobs() {
	quiet_remove
	helper start remove herdr@api api
	wait_job herdr@api >/dev/null
	helper progress
	assert_eq "$OUT" "herdr@api	remove	removed"
}

test_remove_does_not_trust_failing_brig_ls() {
	quiet_remove
	echo 1 >"$FAKE_DIR/brig-ls.rc"
	helper start remove herdr@api api
	local last; last=$(wait_job herdr@api)
	assert_contains "$last" "error	"
	assert_not_contains "$(calls)" "policy detach"
}
