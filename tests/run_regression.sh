#!/usr/bin/env bash
# Batch regression pass (Git Bash). Runs every automated check headlessly and prints a summary.
# Usage: bash tests/run_regression.sh <godot_console_exe> <work_dir> [provider]
#   provider: enet (default; development-only local transport) or eos (needs real credentials)
# Session tests over enet do NOT prove EOS connectivity. Not included (windowed, needs focus):
# tests/probes/input_gate_probe.tscn and the screenshot probe.
# Painting Ball Z (PBZ-009): voice is retired (communication/voice_enabled = false), so the inherited
# voice entries (voice_setup, voice_solo, voice_solo_eos, the voice pair) are no longer run.
# PBZ-165: REGRESSION_ONLY=<regex> runs only the entries whose name matches it entirely (bash
# regex, e.g. REGRESSION_ONLY='firing|hits|chains(_impaired)?'), for the final regression per area.
G="$1"; W="$2"; P="${3:-enet}"
ONLY="${REGRESSION_ONLY:-}"
wanted() { [ -z "$ONLY" ] || [[ "$1" =~ ^($ONLY)$ ]]; }
cd "$(dirname "$0")/.." || exit 2
mkdir -p "$W"
PA=""; [ "$P" = "enet" ] && PA="--provider=enet"
declare -a RESULTS
run() { # name, expected exit, command...
	local name="$1" expect="$2"; shift 2
	wanted "$name" || return 0
	"$@" > "$W/$name.log" 2>&1; local code=$?
	if [ "$code" = "$expect" ]; then RESULTS+=("PASS  $name"); else RESULTS+=("FAIL  $name (exit $code, see $W/$name.log)"); fi
}
pair() { # name, roles
	local name="$1" roles="$2"
	wanted "$name" || return 0
	local out; out=$(bash tests/e2e/run_pair.sh "$G" "$W/$name" "$roles" $PA "${@:3}")
	if grep -q "RESULT .* PASS" "$W/$name/client.log" && { [ "${roles%%:*}" = "client_badproto" ] || grep -q "RESULT .* PASS" "$W/$name/host.log" || [ "${roles%%:*}" = "host_crash" ]; }; then
		RESULTS+=("PASS  $name ($roles)")
	else
		RESULTS+=("FAIL  $name ($roles) $out, see $W/$name/")
	fi
}
group() { # name, host role, client roles (comma separated), extra args...
	wanted "$1" || return 0
	local name="$1"; local out; out=$(bash tests/e2e/run_group.sh "$G" "$W/$name" "$2" "$3" $PA "${@:4}")
	local ok=1
	for role in "$2" ${3//,/ }; do grep -q "RESULT $role PASS" "$W/$name/$role.log" || ok=0; done
	if [ $ok = 1 ]; then RESULTS+=("PASS  $name ($2 $3)"); else RESULTS+=("FAIL  $name ($2 $3) $out, see $W/$name/"); fi
}
run eosg_smoke 0 timeout 60 "$G" --headless --path . -s res://tests/eosg_smoke_test.gd -- --profile=dev7 --provider=none
run core_config 0 timeout 60 "$G" --headless --path . -s res://tests/core_config_test.gd -- --profile=dev7 --provider=none
run compile_all 0 timeout 90 "$G" --headless --path . res://tests/probes/compile_probe.tscn -- $PA
# PBZ-168: 223 tests take about 400 s on a quiet 4-core PC and 830 s beside a game on the same CPU;
# the limit only guards against a hang.
run unit 0 timeout 1200 "$G" --headless --path . res://tests/unit/unit_tests.tscn -- --profile=dev7 --provider=none
run player_course 0 timeout 200 "$G" --headless --fixed-fps 60 --path . res://tests/probes/player_probe.tscn -- --profile=dev7 --provider=none
run test_map 0 timeout 200 "$G" --headless --fixed-fps 60 --path . res://tests/probes/map_probe.tscn -- --profile=dev7 --provider=none
run acoustics 0 timeout 200 "$G" --headless --fixed-fps 60 --path . res://tests/probes/acoustics_probe.tscn -- --profile=dev7 --provider=none
run features_course 0 timeout 400 "$G" --headless --fixed-fps 60 --path . res://tests/probes/feature_probe.tscn -- --profile=dev7 --provider=none
run platforms_course 0 timeout 400 "$G" --headless --fixed-fps 60 --path . res://tests/probes/platform_probe.tscn -- --profile=dev7 --provider=none
run collapses_course 0 timeout 400 "$G" --headless --fixed-fps 60 --path . res://tests/probes/collapse_probe.tscn -- --profile=dev7 --provider=none
run portals_course 0 timeout 400 "$G" --headless --fixed-fps 60 --path . res://tests/probes/portal_probe.tscn -- --profile=dev7 --provider=none
# PBZ-157 (GEN-01, GEN-04, PERF-07): a short seed sweep with every accepted arena reproduced (the
# full representative sweep is in generation.md), and the slowest arenas of that sweep loaded
# through ArenaLoader with frames running.
run seed_sweep 0 timeout 900 "$G" --headless --path . -s res://tools/gen_sweep.gd -- --provider=none --profile=dev7 --seeds=100 --reproduce=on
run arena_load 0 timeout 300 "$G" --headless --path . res://tests/probes/arena_load_probe.tscn -- --profile=dev7 --provider=none --arenas=868:8,875:8,272:7
# PBZ-159 (PERF-02, PERF-03): portal views per quality level within their budgets, caps and render
# targets, never recursive; eight top-tier auras with full paint pools: pools at their budgets, faded,
# no collider added, nodes back to the baseline (headless: CPU side only).
run render_load 0 timeout 400 "$G" --headless --path . res://tests/probes/render_load_probe.tscn -- --profile=dev7 --provider=none --arenas=4100:8,868:8
run settings_set 0 timeout 60 "$G" --headless --path . res://tests/probes/settings_probe.tscn -- --profile=dev6 $PA --set
run settings_check 0 timeout 60 "$G" --headless --path . res://tests/probes/settings_probe.tscn -- --profile=dev6 $PA --check
if [ "$P" = "eos" ]; then
	run online_ready 0 timeout 90 "$G" --headless --path . res://tests/probes/online_probe.tscn -- --profile=dev1
	run eos_lobbies 0 timeout 200 "$G" --headless --path . res://tests/probes/eos_lobby_probe.tscn -- --profile=dev1
	run eos_p2p 0 timeout 200 "$G" --headless --path . res://tests/probes/eos_p2p_probe.tscn -- --profile=dev1
	run lobby_browser 0 timeout 200 "$G" --headless --path . res://tests/probes/browser_probe.tscn -- --profile=dev1
	echo "Note: two-identity session pairs below fail on one Windows user with EOS (shared PUID)."
fi
pair session_ui client --e2e-with-app
pair session_private client --e2e-private
pair badproto client_badproto
pair gameplay_ui host_play:client_play --e2e-with-app
pair objects host_objects:client_objects
pair admin host_admin:client_admin
pair authz host_authz:client_authz
# PBZ-118 (NET-11): hostile requests and forged host messages against every game system.
E2E_TIMEOUT=200 pair gameauthz host_gameauthz:client_gameauthz
group vote host_vote client_vote,client_target
pair host_leave host_leave:client_hostleft
pair host_crash host_crash:client_hostleft
group recovery host_recover client_recover,client_cancel_recover --reservation-sec=30
group migration host_migrate client_succ_migrate,client_follow_migrate --reservation-sec=8
# PBZ-112 (NET-03, NET-06): equipment, pending shots, life and movement through a reconnection, a host
# transfer during a respawn and a host crash with a reload running and a ball in the air.
group liferec host_liferec client_succ_liferec,client_follow_liferec --reservation-sec=30
# PBZ-113 (NET-03, NET-06, ECO-07): wallets, purchases, teams and ledgers through a reconnection and a
# transfer in the shop and a host crash one frame after accepting two purchases.
group shoprec host_shoprec client_succ_shoprec,client_follow_shoprec --reservation-sec=30
# PBZ-114 (GEN-14, NET-06): a generated arena through a transfer and a crash mid-map and a host crash
# during the next arena's load.
E2E_TIMEOUT=420 group genrec host_genrec client_succ_genrec,client_follow_genrec --reservation-sec=30
# PBZ-115 (NET-06, NET-07): phase timers, the shop ready state and round and cycle results through
# transfers in the overview, combat, shop and cycle results and a host crash at a round's settlement.
E2E_TIMEOUT=400 group phaserec host_phaserec client_succ_phaserec,client_follow_phaserec --reservation-sec=30
E2E_TIMEOUT=300 group settlerec host_settlerec client_a_settlerec,client_b_settlerec,client_c_settlerec --reservation-sec=180
group groups host_groups client_party_groups,client_solo_groups
group automation host_auto client_auto,client_auto,client_auto --e2e-clients=3
# PBZ-153 (DEV-02): F5 developer menu through the real key, a client's shared developer action validated and announced
# by the host, the menu's interruption and confirmed host crash, the developer count carried by the migration.
# PBZ-154: the next arena's seed typed into the menu's field, held by the host and carried by the migration.
pair devkeys host_devkeys:client_devkeys --e2e-with-app --dev-tools --reservation-sec=8
# PBZ-155 (DEV-03): a client's test grants and phase controls through DevControl in a real round: a replayed round on a
# new arena, phases ended early, aura, money and upgrade, the round settled once, every action announced and counted.
# PBZ-156: the hitbox and shot-path overlay shown through the host (announced) with both characters drawn, the aim traced
# in the generated arena and a real shot joined with the host's result; the physics and projectile reports.
pair devmatch host_devmatch:client_devmatch
# PBZ-030 (EQ-02): automatic fire cadence of host and client, forged fire requests refused.
pair firing host_fire:client_fire
# PBZ-039 (CMB-09): duel on the arena lane: head and body classification, leads on strafing targets.
pair hits host_hits:client_hits
# PBZ-041 to PBZ-044 (CMB-01 to CMB-04, CMB-07): five consecutive hits or three consecutive headshots eliminate once,
# misses reset the chain, balls fired at a dead life never count; host and client shooters. PBZ-050: score events.
pair chains host_chains:client_chains
# PBZ-045, PBZ-046 (CMB-10 to CMB-12): knockback along the ball's incoming direction (sideways, downward, upward),
# constant base, scaled by purchased Knockback and Resistance levels.
pair knock host_knock:client_knock
# PBZ-158 (CMB-08, NET-12): a shooter pushed at 40 m/s fires from beyond the host copy's tolerance:
# accepted near its latest accepted state; a forged origin 60 m away still refused.
pair pushfire host_pushfire:client_pushfire
# PBZ-161 (PERF-05, MOV-12): floods, launches, wall impacts, extreme levels at gravity x2.5 and x0.1.
pair extreme host_extreme:client_extreme
# PBZ-047 (CMB-13): teammates push each other with the same formula but never build a chain or eliminate.
pair friendly host_friendly:client_friendly
# PBZ-048 (CMB-14): a ball falling back on its shooter pushes it, interrupts its chain and never eliminates.
pair self host_self:client_self
# PBZ-049 (CMB-15 to CMB-17): void deaths credited to the last opposing hitter, cleared by stable ground.
pair falls host_falls:client_falls
# PBZ-051 (SES-01, SES-02): host-owned match phases, timers, round/cycle ids and live-play gates.
pair phases host_phases:client_phases
# PBZ-179 (SES-02, GEN-15, GEN-17): a new arena per round, its load barrier and timeout, a late loader.
pair arena host_arena:client_arena
# PBZ-088 (GEN-15): generated arenas built and torn down every round, the same on both peers.
pair gen host_gen:client_gen
# PBZ-089 (GEN-04, GEN-14, GEN-17): a host seed replaced after a failure, mismatches resolved by the host's layout; a refused layout: explicit error, reconnection, reproduction.
pair mis_gen host_mis_gen:client_mis_gen
pair fail_gen host_fail_gen:client_fail_gen
pair rot_gen host_rot_gen:client_rot_gen
pair endless_gen host_endless_gen:client_endless_gen
# PBZ-097 (GEN-09, MOV-10): moving platforms: riders carried on both peers, every ride state accepted, proxies riding with the platform.
E2E_TIMEOUT=300 pair plat_gen host_plat_gen:client_plat_gen
# PBZ-098 (GEN-09): breaking bridges: one host trigger from a client's feet, the same tile course on both peers, the fall accepted.
E2E_TIMEOUT=300 pair bridge_gen host_bridge_gen:client_bridge_gen
# PBZ-099 (CMB-15, GEN-08): lava deaths: alone uncredited, after an enemy hit 11 s earlier credited once, the host's own; one death per contact.
E2E_TIMEOUT=300 pair lava_gen host_lava_gen:client_lava_gen
# PBZ-101 (GEN-10): portal traversal: each peer walks through once, the host accepts every state, the other proxy steps across once.
E2E_TIMEOUT=300 pair portal_gen host_portal_gen:client_portal_gen
E2E_TIMEOUT=300 pair hill_gen host_hill_gen:client_hill_gen
E2E_TIMEOUT=300 pair relocate_gen host_relocate_gen:client_relocate_gen
E2E_TIMEOUT=300 pair removal_gen host_removal_gen:client_removal_gen
E2E_TIMEOUT=300 pair loot_gen host_loot_gen:client_loot_gen
E2E_TIMEOUT=300 pair loot_rounds_gen host_loot_rounds_gen:client_loot_rounds_gen
E2E_TIMEOUT=360 pair full_gen host_full_gen:client_full_gen
# PBZ-160 (PERF-04): ten maps, a continuation of ten more and eleven endless arenas (the same
# full-feature arena, both players firing): nodes, objects, resources, timers, tweens, connections
# and memory flat on both peers, no container growing, the main menu as before plus the voice pool.
E2E_TIMEOUT=900 pair endure host_endure:client_endure
pair teamswitch host_teamswitch:client_teamswitch
E2E_TIMEOUT=300 pair abandon_gen host_abandon_gen:client_abandon_gen
# PBZ-053 (SES-04): death, 3 s countdown at the fixed spawn, no control, no target or obstacle, the next life at the respawn.
pair respawn host_respawn:client_respawn
# PBZ-055 (SES-05, SES-06): 3 s spawn protection, ended by fire or a death; blocked hits; uncredited hazard death.
pair protect host_protect:client_protect
# Batch 06 Tasks 27-28 (ENet only: local stalls, cuts and simulated participants; not EOS evidence).
if [ "$P" = "enet" ]; then
	E2E_TIMEOUT=700 pair adverse host_adverse:client_adverse
	# PBZ-116 (NET-04): the away body, a reservation expiring (the reconnection refused) and a kick with a
	# ball in the air (the kicked player's join refused); local stalls, so ENet only.
	E2E_TIMEOUT=400 pair reserve host_reserve:client_reserve --reservation-sec=20
	# PBZ-117 (NET-05, NET-07): a host stalled past the takeover wakes, runs a stale host step (the round
	# ended, settled and paid on it alone) and must follow the new host's state; local stalls, so ENet only.
	E2E_TIMEOUT=300 pair stalehost host_stalehost:client_stalehost
	E2E_TIMEOUT=420 group capacity host_group client_group,client_group,client_group --e2e-clients=3 --e2e-soak-sec=60 --e2e-walk-sec=6
	# PBZ-026 (NET-10, NET-12): movement soak under 80 +/- 30 ms lag and 5 % loss; the eight-player
	# variant is in docs/features/testing_diagnostics.md.
	E2E_TIMEOUT=420 group movement host_move client_move,client_move,client_move --e2e-clients=3 --e2e-soak-sec=30 --net-impair=80,30,0.05
	pair firing_impaired host_fire:client_fire --net-impair=80,30,0.05
	pair hits_impaired host_hits:client_hits --net-impair=80,30,0.05
	pair chains_impaired host_chains:client_chains --net-impair=80,30,0.05
	pair knock_impaired host_knock:client_knock --net-impair=80,30,0.05
	pair friendly_impaired host_friendly:client_friendly --net-impair=80,30,0.05
	pair self_impaired host_self:client_self --net-impair=80,30,0.05
	pair falls_impaired host_falls:client_falls --net-impair=80,30,0.05
	pair phases_impaired host_phases:client_phases --net-impair=80,30,0.05
	pair arena_impaired host_arena:client_arena --net-impair=80,30,0.05
	pair teamswitch_impaired host_teamswitch:client_teamswitch --net-impair=80,30,0.05
	pair respawn_impaired host_respawn:client_respawn --net-impair=80,30,0.05
	pair protect_impaired host_protect:client_protect --net-impair=80,30,0.05
	E2E_TIMEOUT=300 pair plat_gen_impaired host_plat_gen:client_plat_gen --net-impair=80,30,0.05
	E2E_TIMEOUT=300 pair bridge_gen_impaired host_bridge_gen:client_bridge_gen --net-impair=80,30,0.05
	E2E_TIMEOUT=300 pair lava_gen_impaired host_lava_gen:client_lava_gen --net-impair=80,30,0.05
	E2E_TIMEOUT=300 pair portal_gen_impaired host_portal_gen:client_portal_gen --net-impair=80,30,0.05
	E2E_TIMEOUT=300 pair hill_gen_impaired host_hill_gen:client_hill_gen --net-impair=80,30,0.05
	E2E_TIMEOUT=300 pair relocate_gen_impaired host_relocate_gen:client_relocate_gen --net-impair=80,30,0.05
	E2E_TIMEOUT=300 pair removal_gen_impaired host_removal_gen:client_removal_gen --net-impair=80,30,0.05
	E2E_TIMEOUT=300 pair loot_gen_impaired host_loot_gen:client_loot_gen --net-impair=80,30,0.05
	E2E_TIMEOUT=300 pair loot_rounds_gen_impaired host_loot_rounds_gen:client_loot_rounds_gen --net-impair=80,30,0.05
	E2E_TIMEOUT=360 pair full_gen_impaired host_full_gen:client_full_gen --net-impair=80,30,0.05
	group liferec_impaired host_liferec client_succ_liferec,client_follow_liferec --reservation-sec=30 --net-impair=80,30,0.05
	group shoprec_impaired host_shoprec client_succ_shoprec,client_follow_shoprec --reservation-sec=30 --net-impair=80,30,0.05
	E2E_TIMEOUT=420 group genrec_impaired host_genrec client_succ_genrec,client_follow_genrec --reservation-sec=30 --net-impair=80,30,0.05
	E2E_TIMEOUT=420 group phaserec_impaired host_phaserec client_succ_phaserec,client_follow_phaserec --reservation-sec=30 --net-impair=80,30,0.05
	E2E_TIMEOUT=360 group settlerec_impaired host_settlerec client_a_settlerec,client_b_settlerec,client_c_settlerec --reservation-sec=180 --net-impair=80,30,0.05
	# PBZ-178 (NET-12, CMB-20): shot broadcast with four players at 20 shots/s under the same impairment;
	# the eight-player variant is in docs/features/testing_diagnostics.md.
	E2E_TIMEOUT=300 group shots host_shots client_shots,client_shots,client_shots --e2e-clients=3 --e2e-soak-sec=8 --net-impair=80,30,0.05
	# PBZ-158 (PERF-01, EQ-12, GEN-16): eight players holding fire at 20 shots/s on a generated
	# portal-heavy arena: every shot resolved once, flights and pools bounded, every splat faded, no
	# node left behind (eight processes on one PC capped at 60 FPS: a synthetic load, not eight
	# players' computers).
	E2E_MAX_FPS=60 E2E_TIMEOUT=600 group load host_load client_load,client_load,client_load,client_load,client_load,client_load,client_load --e2e-clients=7
fi
# ENet only: an ENet join waits for its connect timeout, so it can be cancelled; EOS rejects the
# unknown code in under a second (Batch 06 Task 08).
[ "$P" = "enet" ] && run cancel_join 0 timeout 120 "$G" --headless --path . res://tests/e2e/session_e2e.tscn -- --profile=dev3 --e2e-role=client_cancel $PA
run offline_guard 0 timeout 90 "$G" --headless --path . res://tests/e2e/session_e2e.tscn -- --profile=dev5 --e2e-role=offline_guard --provider=none
run bad_code 0 timeout 120 "$G" --headless --path . res://tests/e2e/session_e2e.tscn -- --profile=dev4 --e2e-role=client_badcode $PA
echo "== Regression summary (provider: $P) =="
printf '%s\n' "${RESULTS[@]}"
