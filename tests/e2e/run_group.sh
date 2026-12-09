#!/usr/bin/env bash
# Runs one host and several clients of session_e2e (Git Bash): host = profile dev1, clients =
# dev2, dev3, ... in the order given. Prints every exit code (host first).
# Usage: bash tests/e2e/run_group.sh <godot_console_exe> <work_dir> <host_role> <client_role>[,<client_role>...] [extra args...]
#   e.g. bash tests/e2e/run_group.sh "$G" "$TEMP/e2e_vote" host_vote client_vote,client_target --provider=enet
# Logs: <work_dir>/<role>.log (a role given twice gets <role>_<profile>.log)
# E2E_TIMEOUT (seconds, default 300) limits each instance; E2E_STAGGER (default 1) spaces client starts.
# E2E_MAX_FPS caps every instance's frame rate (PBZ-158: headless instances have no vsync and otherwise
# run frames as fast as they can, which oversubscribes a 4-core PC running eight of them).
G="$1"; DIR="$2"; HOST_ROLE="$3"; CLIENTS="$4"; shift 4
T="${E2E_TIMEOUT:-300}"
FPS=(); [ -n "${E2E_MAX_FPS:-}" ] && FPS=(--max-fps "$E2E_MAX_FPS")
mkdir -p "$DIR"; rm -f "$DIR"/code.txt "$DIR"/mark_*.txt "$DIR"/*.log
cd "$(dirname "$0")/../.." || exit 2
timeout "$T" "$G" --headless "${FPS[@]}" --path . res://tests/e2e/session_e2e.tscn -- --profile=dev1 --e2e-role="$HOST_ROLE" --e2e-dir="$DIR" "$@" > "$DIR/$HOST_ROLE.log" 2>&1 &
PIDS=($!)
sleep 2
N=2
IFS=',' read -ra ROLES <<< "$CLIENTS"
for R in "${ROLES[@]}"; do
	LOG="$DIR/$R.log"
	[ -e "$LOG" ] && LOG="$DIR/${R}_dev$N.log"
	timeout "$T" "$G" --headless "${FPS[@]}" --path . res://tests/e2e/session_e2e.tscn -- --profile=dev$N --e2e-role="$R" --e2e-dir="$DIR" "$@" > "$LOG" 2>&1 &
	PIDS+=($!)
	N=$((N + 1))
	sleep "${E2E_STAGGER:-1}"
done
CODES=""
for P in "${PIDS[@]}"; do
	wait "$P"
	CODES="$CODES $?"
done
echo "exit codes (host first):$CODES"
