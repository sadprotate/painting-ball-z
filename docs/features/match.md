# Match lifecycle

Actual implementation. Intended rules: GAME.md §3 (session flow) and §§4–6, BALANCE.md §2. The match phases, timers, respawn, the ten-map cycle, continuation/endless and results are added to this document by their roadmap tasks (M04); until then it describes the lobby's match configuration (PBZ-177) they read.

## Lobby match configuration (PBZ-177)

**Purpose:** the host chooses, per lobby, team or free-for-all play, optional shared team income and the map rotation (GAME.md §3 step 2). The choice is host-owned state, replicated to every client, carried through host transfer and migration, and locked while a match runs. Capacity is 2–8 and a match needs at least two connected players; a development-only solo override lets one developer test alone.

**Files:**
| File | Content |
| --- | --- |
| `game/match/match_options.gd` (`MatchOptions`, RefCounted) | Plain options: `mode` (`Mode.TEAMS` = 0, `Mode.FFA` = 1), `shared_income`, `rotation` (`Rotation.RANDOM` = 0), `dev_solo`; `normalized()`, `to_wire()` (`{m, si, ro, ds}`), static `validate()`/`from_wire()`, `equals()`, `describe()` |
| `game/match/match_setup.gd` (autoload `MatchSetup`, a `GameSystem`) | The lobby's current `options`; `host_set_options()`; start check; Team/FFA applied to Groups; section `match_setup` |

**Options and rules:**
- Defaults: Teams, individual income, random seeds, no solo start.
- `normalized()`: free-for-all has no teams and therefore no shared income (`shared_income` forced off). The host stores and replicates only normalized options; clients normalize again on receipt.
- Map rotation offers only "Random seeds" until the seed library adds custom and mixed rotations (PBZ-092 extends `Rotation`; values are appended, never renumbered).
- Shared income is stored and shown now; the wallets that apply it (BALANCE.md §10.2) come with M04 (PBZ-090) and read `MatchSetup.options.shared_income`.
- `host_set_options(options)` (host only): refused for clients ("Only the host can change the match options."), outside the lobby (`MatchSetup.LOCKED`: "Match options cannot change while a match is running."), and for missing or invalid options. A real change logs `[match] Match options: …`, unreadies every player (`Session.clear_ready`: nobody starts under rules they did not ready for), applies Team/FFA to Groups and publishes. Returning to the lobby (administration.md) makes the options editable again.
- **Team/FFA → Groups:** `GroupConfig.session_teams_enabled` (static, −1 = project setting `teams/enabled`, 0 = off, 1 = on) overrides the project setting for the current session; the host then calls `Groups.host_reapply_config()`, which rebuilds the configuration, places players again (a team for everyone without one when teams are on) and sends configuration and tables to every client. In FFA `Groups.team_of()` is −1 for everyone, team selection, team chat and team columns disappear and `Groups.start_problem()` needs no team. Team assignments made before switching to FFA are kept and come back when the host switches back to Teams.
- **Start minimum:** `MatchSetup.start_problem()` is registered in `Session.start_checks` (sessions.md "Ready and start"): with fewer than `BalanceConfig.min_players` (2) connected players (away/reserved players do not count) the start is refused: "At least 2 players are needed to start the match." The lobby shows it as the start hint.
- **Development-only solo start:** allowed only when `Product.developer_mode()` (editor/debug run or `--dev-tools`) on the host and either the lobby option "Solo start (developer)" (`dev_solo`) or the user argument `--solo-start` (`MatchSetup.solo_cli`; automated probes set it directly). In a release build without `--dev-tools` the option has no effect and is not shown. `MatchSetup.developer_mode_override` exists for unit tests only.
- **Capacity:** the Host screen offers 2–8 (`BalanceConfig.min_players` to `Product.max_players()`); `Session.host_lobby()` clamps the requested capacity to that range.

**Authority and replication:** host-authoritative; clients never send options (no request RPC exists: the lobby controls are host-only). `GameSystem.publish()` replicates `to_wire()` (reliable, < 100 bytes) to every client and to peers that join later; clients validate (`MatchOptions.validate`: integer enums in range, boolean switches) and ignore malformed data with a `[state]` warning. Every peer computes `start_problem()`, but only the host's answer starts the match.

**Recovery:** StateSync section `match_setup` (version 1, session scope, depends on `session` and `groups`). Host transfer and migration: the new host adopts the captured options, reapplies Team/FFA after the groups section is restored and replicates them; clients ignore snapshot copies. Session end (main menu) resets the options and the session override (`GroupConfig.session_teams_enabled = −1`), so a new lobby starts with Teams.

**Interface:** lobby row "Match" (settings_ui.md "Lobby"): host-only mode selector (Teams / Free-for-all), "Shared team income" (disabled in FFA), developer-only "Solo start (developer)", and the rotation ("Map rotation: Random seeds"); clients see the host's choice as text (`MatchSetup.describe()`, e.g. "Teams · shared team income · Random seeds"). Controls are disabled while the match runs. F3 shows "Match options: …" and "(solo start allowed)" when the override is in effect.

**Tests:**
- Unit `test_match_options_wire` (defaults, FFA normalization, round trip, nine hostile wire forms refused, packet size, description) and `test_match_setup_host` (section order after groups; release build refuses one player even with the solo option; developer solo by option and by `--solo-start`; two players start; away players do not count; FFA unreadies everyone, turns teams off and needs no team; back to Teams places players again; locked during the match; snapshot restore only as host; malformed sections ignored; clients refused, replication applied, normalized and malformed data ignored; session end resets): PASS (PBZ-177, 62 unit tests, 0 failures).
- ENet e2e session pair (`run_pair.sh <godot> <dir> client --provider=enet`): lone host start refused; host sets FFA with shared income → normalized, teams off, host unreadied; client receives FFA and teams off, cannot change options; both ready and start in FFA; options locked on host and client during the match. Gameplay pair (`host_play:client_play --e2e-with-app`) and administration pair (return to lobby) re-run. Results: docs/run/STATUS.md "Focused tests".
- Automated solo probes (screenshot, input gate, performance, UI layout) start alone through `MatchSetup.solo_cli`.
- HUMAN TEST REQUIRED: lobby controls with mouse and controller; real EOS two-identity lobby with FFA.

**Decisions:** PBZ-177 — the options live in a `GameSystem` (one section, generic replication) instead of new session fields, so the session protocol is unchanged; FFA is a per-session override of the inherited Groups project setting rather than a second team system; any option change unreadies everyone; the solo override requires developer mode on the host, so a release build cannot start alone even if a modified client asks.
