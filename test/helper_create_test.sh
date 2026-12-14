# start create, create (the job), progress, ack.

STATE() { echo "$XDG_STATE_HOME/brig-sandbox/$1.status"; }

# Waits up to 8 s for the job's last line to be terminal; prints it.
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

project() { mkdir -p "$T/code/$1"; printf '%s' "$T/code/$1"; }

test_create_happy_path() {
	local d; d=$(project api)
	fake brig policy-ls "$FIX/brig-policy-ls.txt"
	helper start create herdr api "$d" devwork
	assert_rc 0
	assert_eq "$OUT" "herdr@api"
	assert_eq "$(wait_job herdr@api)" "done	api	/work/api"
	local c; c=$(calls | grep -v -e '^brig ls' -e '^brig policy ls' -e '^hc machine ls')
	assert_eq "$c" "brig policy attach devwork herdr -n api
brig policy check herdr -n api
brig run -d herdr@api $d
hc machine add --via brig -q exec herdr@api -- sh -c 'p=\$(command -v herdr-core) || p=\$HOME/.local/bin/herdr-core; \"\$p\" server start >/dev/null 2>&1; exec sh -c \"\$1\"' sh --name api --install --json
brig -q exec herdr@api -- sh -c p=\$(command -v herdr-core) || p=\$HOME/.local/bin/herdr-core; exec \"\$p\" server restart --fresh"
}

test_create_rolls_back_when_core_restart_fails() {
	export BRIG_SANDBOX_WATCH_SECS=0
	echo 1 >"$FAKE_DIR/pgrep--f.rc"
	echo 1 >"$FAKE_DIR/brig-exec.rc"
	helper start create herdr api -
	assert_eq "$(wait_job herdr@api)" "error	hc couldn't restart its core in herdr@api with Brig's environment. Nothing was left behind."
}

# Runs the via as hc does, `sh -c "<via> \"$1\"" sh <line>`, with a brig that
# runs what follows `--` and a herdr-core that logs its arguments. The line
# is the shape of hc's own: single quotes, double quotes and $.
via_run() {
	eval "$(sed -n '/^via_for()/,/^}/p' "$HELPER")"
	mkdir -p "$T/bin"
	printf '#!/bin/sh\nshift 4\nexec "$@"\n' >"$T/bin/brig"; chmod +x "$T/bin/brig"
	local line='sh -c '"'"'p=$(command -v herdr-core) || p=$HOME/.local/bin/herdr-core; [ -x "$p" ] || { echo "hc missing" >&2; exit 127; }; exec "$p" connect'"'"
	OUT=$(PATH="$T/bin:/usr/bin:/bin" sh -c "$(via_for herdr@api) \"\$1\"" sh "$line" 2>"$T/err") && RC=0 || RC=$?
	ERR=$(cat "$T/err")
}

test_via_starts_core_before_hcs_line() {
	mkdir -p "$HOME/.local/bin"
	printf '#!/bin/sh\necho "$*" >>"$FAKE_DIR/core.log"\n' >"$HOME/.local/bin/herdr-core"
	chmod +x "$HOME/.local/bin/herdr-core"
	via_run
	assert_rc 0
	assert_eq "$(cat "$FAKE_DIR/core.log")" "server start
connect"
}

test_via_without_hc_reports_hcs_own_error() {
	via_run
	assert_rc 127
	assert_eq "$ERR" "hc missing"
}

test_create_records_steps() {
	local d; d=$(project api)
	fake brig policy-ls "$FIX/brig-policy-ls.txt"
	helper start create herdr api "$d" devwork
	wait_job herdr@api >/dev/null
	assert_eq "$(grep -v '^pid' "$(STATE herdr@api)" | cut -f1 | tr '\n' ' ')" "job step step step done "
}

test_create_no_project() {
	helper start create herdr scratch -
	assert_rc 0
	assert_eq "$(wait_job herdr@scratch)" "done	scratch	/root"
	assert_contains "$(calls)" "brig run -d --no-project herdr@scratch"
	assert_not_contains "$(calls)" "policy attach"
}

test_create_refuses_existing_sandbox() {
	fake brig ls "$FIX/brig-ls.txt"
	helper start create herdr tuibox -
	assert_rc 1
	assert_contains "$ERR" "herdr@tuibox"
	assert_not_contains "$(calls)" "brig run"
}

test_create_refuses_taken_machine_name() {
	fake hc machine-ls "$FIX/hc-machine-ls.json"
	helper start create herdr vps -
	assert_rc 1
	assert_contains "$ERR" "vps"
	assert_not_contains "$(calls)" "brig run"
}

test_create_undoes_on_machine_add_failure() {
	local d; d=$(project api)
	export BRIG_SANDBOX_WATCH_SECS=3
	echo 1 >"$FAKE_DIR/pgrep--f.rc"
	echo 1 >"$FAKE_DIR/hc-machine-add.rc"
	echo 1 >"$FAKE_DIR/hc-machine-add.sleep"
	fake brig policy-ls "$FIX/brig-policy-ls.txt"
	helper start create herdr api "$d" devwork
	assert_rc 0
	printf 'REF S ST W\nherdr@api x running /x\n' >"$T/ls"; fake brig ls "$T/ls"
	echo brig-ls.out >"$FAKE_DIR/brig-rm.clears"   # brig rm removes it
	local last; last=$(wait_job herdr@api)
	assert_contains "$last" "error	"
	local after; after=$(calls | sed -n '/^hc machine add/,$p')
	assert_contains "$after" "brig rm herdr@api"
	assert_contains "$after" "brig policy detach devwork herdr -n api"
}

test_create_undoes_on_run_failure() {
	local d; d=$(project api)
	echo 1 >"$FAKE_DIR/brig-run.rc"
	fake brig policy-ls "$FIX/brig-policy-ls.txt"
	helper start create herdr api "$d" devwork
	assert_contains "$(wait_job herdr@api)" "error	"
	assert_not_contains "$(calls)" "hc machine add"
	assert_contains "$(calls)" "brig policy detach devwork herdr -n api"
}

test_create_policy_clash() {
	local d; d=$(project api)
	echo 1 >"$FAKE_DIR/brig-policy-check.rc"
	fake brig policy-ls "$FIX/brig-policy-ls.txt"
	helper start create herdr api "$d" devwork
	local last; last=$(wait_job herdr@api)
	assert_contains "$last" "error	"
	assert_contains "$last" "devwork"
	assert_contains "$(calls)" "brig policy detach devwork herdr -n api"
	assert_not_contains "$(calls)" "brig run"
}

test_start_rejects_bad_name() {
	helper start create herdr Api_1 -
	assert_rc 1
	assert_eq "$(calls)" ""
}

test_start_rejects_bad_profile() {
	helper start create Codex api -
	assert_rc 1
	assert_eq "$(calls)" ""
}

test_start_rejects_unmountable_dir() {
	mkdir -p "$HOME/.ssh"
	helper start create herdr api "$HOME/.ssh"
	assert_rc 1
	assert_not_contains "$(calls)" "brig run"
}

test_start_rejects_unknown_policy() {
	fake brig policy-ls "$FIX/brig-policy-ls.txt"
	helper start create herdr api - nosuch
	assert_rc 1
	assert_contains "$ERR" "nosuch"
	assert_not_contains "$(calls)" "brig run"
}

test_start_refuses_job_in_flight() {
	echo 2 >"$FAKE_DIR/brig-run.sleep"
	helper start create herdr api -
	assert_rc 0
	helper start create herdr api -
	assert_rc 1
	assert_contains "$ERR" "already"
	wait_job herdr@api >/dev/null
}

test_detached_job_survives_parent_exit() {
	echo 2 >"$FAKE_DIR/brig-run.sleep"
	local t0 t1; t0=$(date +%s)
	helper start create herdr api -
	t1=$(date +%s)
	[ $((t1 - t0)) -lt 2 ] || fail "start waited for the job ($((t1 - t0)) s)"
	assert_eq "$(wait_job herdr@api)" "done	api	/root"
}

test_create_folder_keeps_spaces_name() {
	local d; d=$(project "my app")
	helper start create herdr my-app "$d"
	assert_eq "$(wait_job herdr@my-app)" "done	my-app	/work/my app"
	assert_contains "$(calls)" "brig run -d herdr@my-app $d"
}

test_progress_and_ack() {
	helper start create herdr api -
	wait_job herdr@api >/dev/null
	helper progress
	assert_eq "$OUT" "herdr@api	create	done	api	/root"
	helper progress herdr@api
	assert_eq "$OUT" "done	api	/root"
	helper ack herdr@api
	assert_rc 0
	helper progress
	assert_eq "$OUT" ""
}

test_ack_rejects_bad_ref() {
	helper ack "../../etc/x"
	assert_rc 1
}

test_create_job_rechecks_folder() {
	mkdir -p "$HOME/.ssh"
	helper create herdr api "$HOME/.ssh"
	assert_contains "$(tail -n 1 "$(STATE herdr@api)")" "error	"
	assert_not_contains "$(calls)" "brig run"
}

test_dead_job_is_not_in_flight() {
	mkdir -p "$XDG_STATE_HOME/brig-sandbox"
	printf 'job\tcreate\npid\t999999\nstep\tBooting herdr@api\n' >"$(STATE herdr@api)"
	helper progress herdr@api
	assert_contains "$OUT" "error	"
	helper start create herdr api -
	assert_rc 0
	wait_job herdr@api >/dev/null
}

test_progress_lists_dead_job_as_error() {
	mkdir -p "$XDG_STATE_HOME/brig-sandbox"
	printf 'job\tcreate\npid\t999999\nstep\tBooting herdr@api\n' >"$(STATE herdr@api)"
	helper progress
	assert_contains "$OUT" "herdr@api	create	error	"
}

test_start_records_job_pid() {
	echo 2 >"$FAKE_DIR/brig-run.sleep"
	helper start create herdr api -
	local pid; pid=$(sed -n 's/^pid	//p' "$(STATE herdr@api)")
	[ -n "$pid" ] || fail "no pid line"
	kill -0 "$pid" || fail "pid $pid is not running"
	wait_job herdr@api >/dev/null
}

test_create_times_out_a_hung_boot() {
	echo 5 >"$FAKE_DIR/brig-run.sleep"
	export BRIG_SANDBOX_RUN_TIMEOUT=1
	helper start create herdr api -
	assert_contains "$(wait_job herdr@api)" "error	"
}

test_create_rolls_back_machine_after_add_failure() {
	echo 1 >"$FAKE_DIR/hc-machine-add.sleep"
	export BRIG_SANDBOX_WATCH_SECS=0
	echo 1 >"$FAKE_DIR/pgrep--f.rc"
	echo 1 >"$FAKE_DIR/hc-machine-add.rc"
	printf '{"machines":[{"name":"api","target":"brig -q exec herdr@api -- sh -c","via":true}]}\n' >"$T/m"
	helper start create herdr api - 2>/dev/null
	# hc lists api only after the failed add, brig lists the sandbox only
	# after brig run: start must see neither.
	fake hc machine-ls "$T/m"
	printf 'REF S ST W\nherdr@api x running /x\n' >"$T/ls"; fake brig ls "$T/ls"
	assert_contains "$(wait_job herdr@api)" "error	"
	local after; after=$(calls | sed -n '/^hc machine add/,$p')
	assert_contains "$after" "hc machine rm api"
	assert_contains "$after" "brig rm herdr@api"
	[ "$(printf '%s\n' "$after" | grep -n 'hc machine rm' | head -1 | cut -d: -f1)" -lt "$(printf '%s\n' "$after" | grep -n 'brig rm' | head -1 | cut -d: -f1)" ] ||
		fail "brig rm before hc machine rm"
}

test_create_reports_sandbox_left_behind() {
	echo 1 >"$FAKE_DIR/hc-machine-add.sleep"
	export BRIG_SANDBOX_WATCH_SECS=0
	echo 1 >"$FAKE_DIR/pgrep--f.rc"
	echo 1 >"$FAKE_DIR/hc-machine-add.rc"
	helper start create herdr api -
	printf 'REF S ST W\nherdr@api x running /x\n' >"$T/ls"; fake brig ls "$T/ls"
	local last; last=$(wait_job herdr@api)
	assert_contains "$last" "brig rm herdr@api"
	assert_not_contains "$last" "removed the sandbox"
}

test_create_removes_sandbox_after_run_failure() {
	echo 1 >"$FAKE_DIR/brig-run.sleep"
	export BRIG_SANDBOX_WATCH_SECS=0
	echo 1 >"$FAKE_DIR/pgrep--f.rc"
	echo 1 >"$FAKE_DIR/brig-run.rc"
	helper start create herdr api -
	printf 'REF S ST W\nherdr@api x stopped /x\n' >"$T/ls"; fake brig ls "$T/ls"
	wait_job herdr@api >/dev/null
	assert_contains "$(calls)" "brig rm herdr@api"
}

test_start_fails_closed_when_brig_ls_fails() {
	echo 1 >"$FAKE_DIR/brig-ls.rc"
	helper start create herdr api -
	assert_rc 1
	assert_not_contains "$(calls)" "brig run"
}

test_start_rejects_a_name_shaped_like_an_id() {
	helper start create herdr t720 -
	assert_rc 1
	assert_contains "$ERR" "terminal's id"
	assert_not_contains "$(calls)" "brig run"
}
