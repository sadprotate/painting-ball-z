# Batch 00 — Development Workflow Setup: status

Branch: `MFT-00-PG` (from `main` @ `fcd9ca8`). Documentation-only batch.

## Tasks
- [x] Task 1 — Verify project access: working directory is the MFT repo; `project.godot` readable (Godot 4.7 features, Forward Plus, Jolt); `main` clean and equal to `origin/main` after fetch; GitHub remote `sadprotate/MFT` reachable (fetch, `ls-remote`, `gh` login with admin permission).
- [x] Task 2 — Create `MFT-00-PG` from the latest `main` (no existing branch of that name locally or on GitHub).
- [x] Task 3 — Update CLAUDE.md: numbered batches, `MFT-<NN>-<initials>` branch convention, 17-step permanent Git workflow (§7), batch records moved to `docs/batch<NN>/`, feature docs system kept (§3).
- [x] Task 4 — Validate and publish (see Check).
- [x] Task 5 — Final report (given in chat; summary below).
- [x] Follow-up (developer request before PR) — Desktop CLAUDE.md confirmed removed; PG's Godot 4.7.2 Mono located and `--version` verified (PowerShell and Git Bash, console and GUI executables, exit 0); recorded in CLAUDE.md §9 as PG's local environment. PATH and renderer unchanged.

## Decisions
- §7 rewritten as "Batches, branches and Git workflow"; the old `mft-phase01-pg` example and the obsolete "initial repository setup" note were removed.
- §2 now points batch records at `docs/batch<NN>/` and asks for the batch number/initials instead of inventing them; PLAYTEST.md is written "when applicable".
- Commit message example chosen: `MFT-00 Task 3: Update CLAUDE.md workflow` (the brief gave no format).
- Added to §1: CLAUDE.md files loaded from parent folders belong to other projects. Reason: Claude Code had also loaded `Desktop/CLAUDE.md` (another Godot project) into MFT sessions, with conflicting rules. The developer has since removed that file; the sentence stays as a safeguard.
- CLAUDE.md §9 added for developer-specific local environments (PG's Godot path), marked as not required for other developers.
- §8 report list now includes branch, commit and push status.
- No `docs/features/` files created: no feature was implemented, and §3 says to create categories only when needed.
- No PLAYTEST.md: nothing playable changed.

## Questions
- None.

## Issues
- Resolved: `godot` is not on PATH; PG's executable path is now documented in CLAUDE.md §9.

## Check
- CLAUDE.md reviewed: no "phase" or `docs/batches/` references remain; §§1, 3–6 requirements unchanged apart from the §1 sentence above.
- Only CLAUDE.md and `docs/batch00/` changed (`git status`).
- Godot `--version` on PG's install: PASS (`4.7.2.stable.mono.official.ed1daf0bf`).
- Godot tests: NOT RUN (documentation-only batch, per the brief).
- Human playtest: not applicable.
