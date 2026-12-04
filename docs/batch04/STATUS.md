# Batch 04 — Multiplayer Reliability & Recovery: status

Branch: `MFT-04-PG` (from `main` @ `62cbb88`). Developer: PG. Target version: 0.0.4.

**State: in progress.**

## Tasks
- [x] 01 — Project preparation and branch creation
- [x] 02 — Permanent clean interface design requirements
- [x] 03 — Preserve the master roadmap
- [x] 04 — Research the existing multiplayer architecture
- [ ] 05 — Reusable multiplayer recovery state machine
- [ ] 06 — Configurable late joining
- [ ] 07 — Active lobby discovery and admission
- [ ] 08 — Reusable world state registry
- [ ] 09 — Authoritative world state snapshots
- [ ] 10 — Snapshot distribution and consistency
- [ ] 11 — Late-joining player synchronization
- [ ] 12 — Late-joining spawn handling
- [ ] 13 — Synchronization and recovery interface
- [ ] 14 — Synchronized gameplay freeze
- [ ] 15 — Unexpected player disconnection detection
- [ ] 16 — Configurable reconnection reservations
- [ ] 17 — Stable reconnecting player identity
- [ ] 18 — Automatic reconnection
- [ ] 19 — Reconnection after application restart
- [ ] 20 — Reconnection state restoration
- [ ] 21 — Session exclusion and reconnection security
- [ ] 22 — Host candidate eligibility
- [ ] 23 — Host connection quality assessment
- [ ] 24 — Voluntary host transfer
- [ ] 25 — Graceful host departure
- [ ] 26 — Unexpected host loss detection
- [ ] 27 — Automatic host migration
- [ ] 28 — Prevent split-brain authority
- [ ] 29 — Authoritative gameplay state restoration
- [ ] 30 — Networked object ownership migration
- [ ] 31 — Lobby continuity during host migration
- [ ] 32 — Administrative state migration
- [ ] 33 — Active vote handling during recovery
- [ ] 34 — Voice communication during recovery
- [ ] 35 — EOS RTC recovery limitations
- [ ] 36 — Intercom and radio state recovery
- [ ] 37 — Local preferences and transient state
- [ ] 38 — Recovery cancellation and failure handling
- [ ] 39 — Limited network reliability investigation
- [ ] 40 — Resource cleanup and shutdown
- [ ] 41 — Diagnostics and clean status presentation
- [ ] 42 — Update Batch 03 human validation records
- [ ] 43 — Testing environment and development test tools
- [ ] 44 — Focused automated recovery tests
- [ ] 45 — Final integration and regression testing
- [ ] 46 — Categorized implementation documentation
- [ ] 47 — Human playtest checklist
- [ ] 48 — Windows export and automatic GitHub prerelease
- [ ] 49 — Batch completion report

## Task notes
- **01:** `main` clean and equal to `origin/main` @ `62cbb88` (Batch 03 merge, PR #5 merged; no open PRs, no merge/rebase in progress). Godot `4.7.2.stable.mono.official.ed1daf0bf`. Branch `MFT-04-PG` created from `main`; previous branches (`MFT-00..03-PG`) and all release tags preserved. EOS configuration and renderer untouched.
- **02:** CLAUDE.md §5 gains the permanent "Clean interface design" requirement (consistent dimensions/spacing/navigation, minimal information, technical details in F3/logs, concise errors, confirmations only for disruptive admin actions, no game identity).
- **03:** CLAUDE.md §10 roadmap: Batch 04 marked current; Batch 03 human results clarified by the owner recorded in the Batch 04 entry with the remaining carried checks. Batches 05/06 unchanged.
- **04:** Research recorded in recovery.md "Research summary": EOS lobby host migration and `promote_member` are bound (migration was disabled in Batch 01); gameplay authority must be rebuilt by MFT (new server/client peers); client↔client latency is not measurable in the star topology. Selected: EOS lobby owner = gameplay host (arbiter), authority epoch in the socket name, recovery state machine, state registry with chunked snapshots, reservations as `away` roster entries, one client recovery path for reconnect and migration.

## Decisions
- D1 (Task 04, no owner guidance): host successor = EOS lobby owner; deterministic fallback by join order because client↔client latency cannot be measured in the star topology (CLAUDE.md §5 asks for best measured latency; documented deviation, recovery.md).
- D2 (Task 04): EOS lobbies are created with host migration enabled (Batch 01 disabled it); End Session still destroys the lobby.

## Questions

## Issues

## Releases

## Check
