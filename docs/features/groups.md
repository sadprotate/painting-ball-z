# Parties, teams and player skin colours (v1.1.0)

**Painting Ball Z:** the host chooses Team or FFA per lobby (PBZ-177, done; match.md "Lobby match configuration"): `GroupConfig.session_teams_enabled` (static; −1 = use `teams/enabled`, 0 = off, 1 = on) overrides the project setting for the current session and `Groups.host_reapply_config()` (host) rebuilds the configuration, places players again and sends configuration and tables to every client; session end resets the override. Team switching through Tab during a match (PBZ-073, "Team switching in a match"). Still planned: team colours for players and paint (PBZ-028). Parties are kept unless the owner decides otherwise (GAME.md §17).

Reusable, game-neutral group infrastructure: lobby parties, teams and the colour of each player's character model. Team mechanics (scoring, friendly fire, objectives, team abilities, team spawning rules, victory or defeat) are never part of MFT; games add them on top of the queries below. Voice never depends on these groups (communication.md). The interface shows all of it as grayscale text; colour appears only on the character model (MFT template rule, archived `docs/archive/mft-1.1.0/CLAUDE.md` §5; Painting Ball Z replaces the grayscale interface, PBZ-124 onwards).

## Components

| Path | Class / autoload | Role |
| --- | --- | --- |
| `net/groups/groups.gd` | autoload `Groups` (after `WorldSync`) | Host-authoritative state, requests, sync, snapshot section, queries |
| `net/groups/group_rules.gd` | `GroupRules` (static) | Pure rules on plain dictionaries: capacity, balance, automatic and party-aware teams, balancing, colours, leadership order |
| `net/groups/group_config.gd` | `GroupConfig` | Configuration from project settings; wire form sent by the host |
| `game/appearance/skin_palette.gd` | `SkinPalette` (Resource) | Colour names and colours; `default_skin_palette.tres` = the ten defaults |

## Configuration (project settings; Project Settings > Advanced)

| Key | Default | Meaning |
| --- | --- | --- |
| `teams/enabled` | true | Team system on/off. Off: no team rows, no team chat, nameplate team modes fall back to all players. Painting Ball Z: default for a new lobby; the host's Team/FFA choice overrides it per session (PBZ-177) |
| `teams/count` | 2 | Number of teams, 1–10 |
| `teams/names` | Team 1 … Team 10 | Names (first `count` used; empty = "Team N"; max 24 printable characters) |
| `teams/capacities` | 4 each | Places per team; 0 = only the lobby capacity limits it |
| `teams/colors` | Blue, Red, Green, … | Team skin colour by palette name (used with `color_override`) |
| `teams/manual_selection` | true | Players pick their team in the lobby |
| `teams/auto_assign` | true | Joining players get a team automatically (party-aware); accepting a party invitation moves the player to the party's team when it has room |
| `teams/auto_balance` | false | Manual changes may not make teams uneven (sizes may differ by one); the host balances at match start |
| `teams/host_assignment` | true | The host can move players between teams and balance them |
| `teams/color_override` | false | Team colour replaces the player's own colour |
| `teams/text_chat` | true | Team text chat channel |
| `parties/enabled` | true | Party system on/off |
| `parties/max_size` | 4 | Members per party, 2–8 (open invitations count) |
| `parties/text_chat` | true | Party text chat channel |
| `parties/invite_timeout_sec` | 60 | An unanswered invitation expires (10–255 s) |
| `appearance/color_mode` | selectable | `selectable` (players choose), `automatic` (host assigns distinct colours), `shades` (original MFT neutral grays by join order), `uniform` (everyone the same neutral gray: anonymous look) |
| `appearance/allow_duplicate_colors` | false | Several players may use one colour |
| `appearance/palette` | `res://game/appearance/default_skin_palette.tres` | `SkinPalette` (≤ 10 colours; same order in every build of a game, indices travel on the network) |

The host sends its configuration to each client (`_rpc_config`), so every peer shows and pre-checks the host's rules; only the host enforces them.

## Rules
- **Authority:** clients call `Groups.request_team/request_color/create_party/invite/respond_invite/leave_party/remove_from_party`; one RPC (`_rpc_request(op, a, b)`) reaches the host, which maps the sender's peer to its roster identity (`Session.user_for_peer`), limits each player to 4 requests per second, burst 8 (PBZ-118, `Session.requests`), checks types and values, and answers refusals with a private chat notice. Host only: `assign_team`, `balance_teams`. Every change happens in the lobby (`Groups.LOBBY_ONLY` otherwise), except team changes in a running match (PBZ-073, "Team switching in a match").
- **Teams:** a full team (configured capacity, never above the lobby capacity) is refused; with balancing a move that would make sizes differ by more than one (and not reduce the difference) is refused. A team change makes the player unready (`Session.clear_ready`). Ready needs a team (`Groups.ready_problem`); the start needs every connected player on a team unless balancing places them (`Groups.start_problem`), then `Groups.prepare_start()` balances when `auto_balance` is on. Reserved players keep their team. Return to lobby keeps teams (ready resets as before). A late joiner in a running match always gets an automatic team (smallest with room); with no room it has none (logged).
- **Automatic team** (`GroupRules.auto_team`): the team most of the player's party is on when it has room and balance allows (`party_team`), else the smallest team with room (lowest index first).
- **Balancing** (`GroupRules.balanced`): places players without a team, then moves the latest joiners from the largest to the smallest team until sizes differ by at most one; a solo player moves first, then a whole party smaller than the gap, and a party is split only when nothing else evens the teams.
- **Parties:** create (one party per player), invite (leader only; inviting without a party creates one; the target must be connected; members + open invitations ≤ `max_size`; at most 16 open invitations in the session), accept (leaves a previous party) or decline, leave, leader removes a member. Leadership passes to the earliest connected member when the leader leaves, is removed or disconnects (reserved); the reserved player stays a member and is no longer leader when it returns. An empty party ends. An invitation that would be refused (party full, too many open invitations) creates no party. Invitations end when they expire, when their target or inviter disconnects or leaves the session, when the inviter leaves or is removed from the party (PR #9 review), or when the party ends. Parties exist only within the session; they are not stored.
- **Colours:** joining players get their saved preference (host) or the first colour nobody uses; clients ask for their saved preference once per session (`[player] skin_color` in the local settings, by name). With duplicates disallowed a used colour is refused. With the team override, the team's colour is shown and own colour requests are refused while the player has a team. `shades`/`uniform` keep the neutral appearance.
- **Effective colour** (`Groups.skin_color(user_id)` → Color or null): team colour (override and a team) → own colour (`selectable`/`automatic`) → null (neutral).

## Team switching in a match (PBZ-073)

**Purpose (GAME.md §14 and §17, BALANCE.md §10.2, NET-08, NET-09, ECO-06):** friends may switch teams through Tab at any time during a match, between rounds included; a switch changes only who is a teammate. This lifts the inherited lobby-only rule for team changes; parties and colours stay lobby-only.

**Code:** `Groups._host_request` (in a match: `_match_problem`, then the lobby's own `_host_set_team` / `_host_assign` rules), `Groups._move_to_team` (in-match bookkeeping), signal `Groups.team_switched(user_id, previous, team)` (host at the switch, clients from the host's state), `Groups.stats` (`match_switches`, `switch_refused`), `Session.system_announce(text)`; `Combat._on_relationships` with `AccuracyChains.forget_where`; Tab panel Team column (administration.md).

**Rules (host):**
- A player's own request (`request_team`) and the host's assignment (`assign_team`) are allowed in a running match (Session ACTIVE, any phase: combat, results, shop, cycle results, endless). Refused while the match starts or loads and while a recovery holds the game (`SWITCH_NOT_NOW`), and a second switch of the same player within `MATCH_SWITCH_INTERVAL_MS` (1 s, `SWITCH_WAIT`: a switch resets nothing, so the interval only bounds traffic and chat lines). Parties and colours in a match: `MATCH_PARTIES_ONLY_LOBBY`; balancing stays lobby-only.
- The lobby's rules apply unchanged: an existing team, never "no team", team capacity, balance when `auto_balance` is on, manual selection or host assignment enabled. A refusal reaches the requester as a private notice.
- An accepted switch: the new team at once (state to every client, session snapshot dirty), a log line without names, a system chat line "Name switched to Team." for everyone. No unready (the ready flag is a lobby matter), no respawn, refill, teleport or reset: ammunition, gas, dodge and jump charges, wallet, build, aura, life and the assigned spawn stay (the spawn follows the roster order, not the team, so it stays until the next arena).
- A team given to a player who had none (a late joiner placed automatically) is not a switch.

**What follows the new relationship (every system reads `Groups` live):**
- Colour and nameplate: `PlayerCharacter.apply_appearance` and `Nameplate.refresh_color` on `Groups.changed` (team colours apply with `color_override`).
- Friendly fire and knockback: decided at each impact and release (combat.md "Friendly knockback"); a ball already in flight keeps its shooter and counts by the relationship at its impact (NET-09).
- Accuracy chains (host): every chain between players who are now teammates ends, both ways (`stats.chains_invalidated`, a cleared `chain_changed` so the feedback ends it too); chains on players who stay opponents are kept. Fall attribution to a new teammate is forgotten (PBZ-049).
- Scores: points already earned stay with the team they were earned for; later points count for the new team (ScoreLedger, event time). The round's win and winner bonus go to the winning team's members at the round's end (PBZ-059).
- Money: fighter points are kept per team at event time and shared income goes to the current teammates (progression.md "Shared income", ECO-06); nothing earned before is redistributed.

**Recovery:** the teams travel in the groups state and section; a new host restores them and the in-match interval starts afresh (it only bounds traffic). Chains live in the combat state and were already cleared at the switch.

**Tests:**
- Unit `test_team_switch`: refusals (starting match, parties, colours, unknown team, no team) counted; an accepted switch keeps the player ready; chains between new teammates end both ways while one on a remaining opponent is kept; the old team keeps its points and later points go to the new team, fighter points per team at event time; wallet, build, aura and life unchanged; the round's win goes to the winning team's members at its end, the switched player included; a second switch within the interval refused, later accepted; a client sees `team_switched` from the host's state. `test_groups_host` updated for the lifted rule.
- ENet duel `teamswitch` (`host_teamswitch:client_teamswitch`): opponents on the lane; the host builds a two-hit chain; the client's own request makes them teammates on both peers (host team colour, chat line); on the host the chain ended, the client's wallet, build, aura, life and place unchanged, old team points kept and new points to the new team, the client's immediate second request refused, a host ball on the new teammate a friendly hit; on the client no refill, teleport or wallet change; after the interval the host assigns the client back and the next hit starts a new chain at one. PBZ-121 (NET-09): a host ball fired at the opponent, who is made a teammate while it flies, lands as a friendly hit (no chain, no hit points); one fired at the teammate, who is made an opponent while it flies, lands as a hit that starts a chain at one and scores for the host (one ball in the air at each switch); after these four switches the client's death returns it to its assigned spawn, unchanged (the fixed spawn policy). PASS clean and with 80 ± 30 ms lag and 5 % loss (2026-12-09).
- With real players and controllers (Tab menu, switching under fire, reconnect after a switch): HUMAN TEST REQUIRED (TESTING.md stage 3).

**Decisions:** PBZ-073:
- The switch reuses the lobby's team rules and the existing event-time accounting instead of a second path; only the match gate, the interval and the chain invalidation are new.
- Chains on a new teammate end both ways (the switcher's on its new teammates and theirs on it); a ball in flight is judged at impact, so no in-flight state needs rewriting.
- A 1 s interval per player instead of a longer cooldown: friends may experiment freely (owner decision); the interval only bounds traffic and chat lines.

## Painting Ball Z identity (PBZ-028)
- **Teams:** two by default, `Red Team` and `Blue Team` in the palette's Red and Blue (the character sheet's core design and `PBZ.png`); further teams, when a lobby uses more, continue Green, Yellow, Purple, Pink, Orange, Cyan (`teams/names`, `teams/colors`). `teams/color_override` is on: in team play the team colour replaces the player's own colour on the character (head, torso, gloves, boots; limbs and mask stay dark, combat.md "Stickman hit volumes"), on the nameplate text and, once projectiles exist (PBZ-038 onwards), on paintballs and splats (GAME.md §17). In free-for-all (teams off for the session, PBZ-177) every player shows their own colour; duplicates stay refused, so up to eight players are distinct (palette: the sheet's Red, Blue, Green, Yellow, Purple, Pink, Orange, Cyan, plus White and Black).
- **Nameplates:** the inherited system with the owner's default (all players, hidden behind world geometry, 25 m; player.md "Nameplates"), text in the player's colour, and a player setting `gameplay/nameplates` (settings_ui.md) so each player chooses all, teammates, opponents or off.
- **Aura constraint:** auras (PBZ-058, presentation PBZ-132) must keep the team or player colour recognizable on the character and nameplate (UI-06): they add effects around the body and never recolour the stickman's coloured parts.
- **Tests:** unit `test_pbz_identity_config` (team names and colours, override, eight sheet colours in the palette, nameplate defaults, player setting applied at once and at the next load), `test_nameplates` (text in the player's colour, team colour with the override, neutral white, dark colours lightened); ENet regression (recovery, migration and capacity runs check teams, team colours and nameplates across peers with the override on; the `groups` run turns the override off on its host to exercise the own-colour rules that free-for-all uses); review capture `character_shot.tscn --tp --colors=Red,Blue` (red and blue stickmen after the character sheet, nameplate in the player's colour).

## Synchronization and recovery
- Live state: `_rpc_state` with the whole state after every change (deferred to once per frame) and to each new peer with the configuration. Format (`Groups.encode_state`): user ids once in join order, one int per player (team+1, colour+1, party id), parties as [id, leader index] bytes, invitations as [target index, party id, inviter index, seconds left] bytes: 512 bytes for eight players, four parties and 16 invitations (unit `test_group_packets`). `decode_state` rejects mismatched sizes, non-string ids, unknown indices.
- Snapshot section `groups` (session scope, depends on `session`): teams, colours, parties with leaders and member order, invitations with time left. Captured by the host for the replicated session snapshot (`Session.mark_session_dirty` on every change); restored only by a new host (transfer or migration), whose `_host_reconcile` then drops players no longer in the roster, passes on leadership of reserved leaders and resends everything (`_on_host_changed`). Clients always take the newer `_rpc_state`.
- Reconnection: a reserved player keeps its tables; nothing is resent except the normal state to its new peer.
- Colour preference: the chosen colour is saved (`[player] skin_color`) once the host's state shows it (`_save_confirmed_color`), so a refused colour never becomes the preference (v1.1.0 Task 14).

## Lobby interface (v1.1.0 Task 09)
`ui/lobby_groups_panel.gd` (`LobbyGroupsPanel`, a `VBoxContainer` in the lobby's right column above the chat; PBZ-126: theme controls with colour chips beside team and colour names, presentation.md "Menu screens"):
- Team row: `Team` selector ("Team 1 (2/4)"; teams that would be refused are disabled; "Choose a team" while the player has none; disabled without `manual_selection`) and `Colour` selector (palette names, used colours "(taken)" and disabled; a single "Blue (team colour)" entry while the team colour applies; hidden in `shades`/`uniform`).
- Party: "No party" / "Party: Ann (leader), Bo (away)" and Create Party, Leave Party, Invite… (connected players outside the party; "(invited)" disabled), Remove… (leader). Invitations to the local player appear as rows "Ann invited you to a party (42 s)" with Accept/Decline (a notification sound when one arrives).
- Host row (host, teams on, `host_assignment` or `auto_balance`): Assign Teams… (a submenu per player with every team; full teams disabled) and Balance Teams.
- Empty rows take no room (the invitation list only while invitations exist); with teams, parties and individual colours all off the panel hides itself, giving the original 1.0.0 lobby (v1.1.0 Task 16).
- A request the client already knows is refused shows a status line for 6 s; host refusals and party news arrive in the chat as private lines. Everything is disabled outside the lobby; each row hides when its system is off.
- The roster table shows each player's team, colour name and party number ("1 (leader)") (settings_ui.md "Lobby"); PBZ-126: with colour chips before the player, team and colour names.
- Test: compile probe; visual check `screenshot_probe --shot-host --shot-groups` (three sample players, a party, an invitation, a team line; inspected at 1152 × 648, v1.1.0 Task 09).

## Queries for games
`team_of(user)`, `team_name(t)`, `team_members(t)`, `team_capacity(t)`, `are_teammates(a, b)`, `party_of(user)`, `party_leader(id)`, `party_members(id)`, `is_party_leader(user)`, `invites_for(user)`, `color_of(user)`, `skin_color_index(user)`, `skin_color(user)`, `color_label(user)`, `chat_channels(user)`; signal `changed`. Example (a game's friendly-fire rule, not in MFT): `if Groups.are_teammates(attacker, target): return`.

## Tests
- Unit `test_group_rules` (pure rules), `test_groups_host` (host flows incl. capacity, ready reset, colour rules, every party rule, leadership on away, chat recipients, in-match rule (PBZ-073: team changes once the match runs, parties and colours lobby-only), late joiner, start check, section round trip), `test_team_switch` (PBZ-073), `test_group_packets` (512 B state, config, malformed packets): PASS (v1.1.0 Task 07); `test_group_chat` (Task 10); `test_group_recipes` (Task 16: the template guide's recipes — everything off: no team or colour, neutral model, ready and start without teams, team/colour/party/assign requests refused, global chat only, no lobby panel; co-operative: parties and party chat without teams; team-based: team colours on the models and balancing at the start; original shades).
- Three instances over ENet (v1.1.0 Task 14; part of `tests/run_regression.sh`): `bash tests/e2e/run_group.sh <godot> <dir> host_groups client_party_groups,client_solo_groups --provider=enet`. Host (team capacities 2 + 2, sent to the clients), A (party leader) and B: automatic teams (host 1, A 2, B 1) and distinct colours on every peer; A asks for the full team 1 → refused by the host, unchanged; B asks for A's colour → refused by the host and not saved as B's preference; B takes a free colour → applied everywhere and saved; A invites B → B accepts, joins the party and moves to the party's team; B (not leader) invites the host → refused; A's party and team lines reach A and B, never the host (checked after a later global line arrived); ready and start; teams, party and colours kept in the match and shown on every character model on all three peers; nameplates carry roster names (none on the own character); A's process is killed → A reserved, B becomes party leader ("You are now the party leader."), A stays a member; the host transfers the session to B → B restores teams, colours and the party (with the reserved A) from the snapshot section, the old host sees the same; B ends the session. PASS. Over ENet: session logic only, not EOS.

## History
- v1.1.0 Tasks 04–07: configuration, palette, `GroupRules`, `Groups` autoload, parties, teams, Session ready/start hooks (`Session.clear_ready`, `Session.info`).
- v1.1.0 Tasks 09–10: lobby interface (`LobbyGroupsPanel`, roster table), team and party text chat (communication.md "Text chat channels").
