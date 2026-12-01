# Batch 00 — Development Workflow Setup: status

Branch: `MFT-00-PG` (from `main` @ `fcd9ca8`). Documentation-only batch.

## Tasks
- [x] Task 1 — Verify project access: working directory is the MFT repo; `project.godot` readable (Godot 4.7 features, Forward Plus, Jolt); `main` clean and equal to `origin/main` after fetch; GitHub remote `sadprotate/MFT` reachable (fetch, `ls-remote`, `gh` login with admin permission).
- [x] Task 2 — Create `MFT-00-PG` from the latest `main` (no existing branch of that name locally or on GitHub).
- [x] Task 3 — Update CLAUDE.md: numbered batches, `MFT-<NN>-<initials>` branch convention, 17-step permanent Git workflow (§7), batch records moved to `docs/batch<NN>/`, feature docs system kept (§3).
- [x] Task 4 — Validate and publish (see Check).
- [x] Task 5 — Final report (given in chat; summary below).

## Decisions
- §7 rewritten as "Batches, branches and Git workflow"; the old `mft-phase01-pg` example and the obsolete "initial repository setup" note were removed.
- §2 now points batch records at `docs/batch<NN>/` and asks for the batch number/initials instead of inventing them; PLAYTEST.md is written "when applicable".
- Commit message example chosen: `MFT-00 Task 3: Update CLAUDE.md workflow` (the brief gave no format).
- Added to §1: CLAUDE.md files loaded from parent folders belong to other projects. Reason: Claude Code also loads `Desktop/CLAUDE.md` (another Godot project) into MFT sessions, and its rules conflict with MFT's (e.g. it forbids concurrent Godot processes; MFT allows them for multiplayer tests).
- §8 report list now includes branch, commit and push status.
- No `docs/features/` files created: no feature was implemented, and §3 says to create categories only when needed.
- No PLAYTEST.md: nothing playable changed.

## Questions
- None.

## Issues
- `godot` is not on PATH in Claude's shell. Not needed for this batch; later batches need the Godot 4.7 executable on PATH (or its path documented) for import, parse and test runs.

## Check
- CLAUDE.md reviewed: no "phase" or `docs/batches/` references remain; §§1, 3–6 requirements unchanged apart from the §1 sentence above.
- Only CLAUDE.md and `docs/batch00/` changed (`git status`).
- Godot tests: NOT RUN (documentation-only batch, per the brief).
- Human playtest: not applicable.
