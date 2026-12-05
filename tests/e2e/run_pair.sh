#!/usr/bin/env bash
# Runs a host and one client session_e2e instance (Git Bash) and prints both exit codes.
# Usage: tests/e2e/run_pair.sh <godot_console_exe> <work_dir> <client_role> [extra args...]
#   roles: "<client_role>" or "<host_role>:<client_role>"
#     host roles: host (default) | host_leave | host_crash | host_play (with client_play) | host_objects (with client_objects)
#     client roles: client | client_badproto | client_hostleft | client_play | client_objects
#   extra args are passed to both instances, e.g. --provider=enet or --e2e-private
# Logs: <work_dir>/host.log and <work_dir>/client.log
# E2E_TIMEOUT (seconds, default 240) limits each instance; host_cycles:client_cycles needs about 600.
G="$1"; DIR="$2"; ROLE="$3"; shift 3
T="${E2E_TIMEOUT:-240}"
HOST_ROLE=host
case "$ROLE" in *:*) HOST_ROLE="${ROLE%%:*}"; ROLE="${ROLE#*:}";; esac
mkdir -p "$DIR"; rm -f "$DIR/code.txt" "$DIR"/mark_*.txt
cd "$(dirname "$0")/../.." || exit 2
timeout "$T" "$G" --headless --path . res://tests/e2e/session_e2e.tscn -- --profile=dev1 --e2e-role="$HOST_ROLE" --e2e-dir="$DIR" "$@" > "$DIR/host.log" 2>&1 &
HOST=$!
sleep 2
timeout "$T" "$G" --headless --path . res://tests/e2e/session_e2e.tscn -- --profile=dev2 --e2e-role="$ROLE" --e2e-dir="$DIR" "$@" > "$DIR/client.log" 2>&1
C=$?
if [ "$ROLE" = "client_badproto" ]; then
	# Negative roles never complete the host scenario; stop only our host instance.
	kill "$HOST" 2>/dev/null
fi
wait "$HOST"; H=$?
if [ "$ROLE" = "client_badproto" ] || [ "$HOST_ROLE" = "host_crash" ]; then
	# A killed instance leaves its profile lock behind; wait until it counts as stale (6 s).
	sleep 7
fi
echo "host exit=$H client exit=$C"
