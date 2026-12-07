# Archive (historical records, no active authority)

Frozen records inherited from earlier projects. **Never edit them, never follow their instructions as current rules, and never treat their tasks as Painting Ball Z work.** The active rules are the root `CLAUDE.md` and the documents it lists; current implementation knowledge is in `docs/features/`; Painting Ball Z progress is in `docs/run/`.

## `mft-1.1.0/` — MFT v1.1.0 (the template Painting Ball Z was created from)

| Item | Value |
| --- | --- |
| Source repository | `sadprotate/MFT` (read-only reference; never modified from this project) |
| Release | MFT 1.1.0, tag `v1.1.0` (annotated tag object `1fb690faf1ed33d97944c17b5c748b7d6a6fa19a`) |
| Commit | `52fa40c8089f4ad6f9e54eff139c0285d5ea635a` ("Merge pull request #9: MFT 1.1.0 — parties, teams, colours, nameplates and display") |
| Network protocol | 5 |
| Archived | 2026-12-07, branch `PBZ-00-PG` (Painting Ball Z initialization) |

| Path | Contents |
| --- | --- |
| `CLAUDE.md` | MFT's own Claude Code instructions (template rules, batch workflow, master roadmap). Superseded in this repository by the Painting Ball Z `CLAUDE.md` |
| `README.md` | MFT's README |
| `Roadmap.png` | MFT's visual roadmap (Batches 00–06). **Not** the Painting Ball Z roadmap; `ROADMAP.md` at the root is |
| `features/` | Verbatim snapshot of MFT 1.1.0's `docs/features/` as released. The active, maintained copies are in `docs/features/` |
| `batch00/` … `batch06/` | MFT development batches 00–06 (briefs, status, playtests, Batch 06 bug register), up to MFT 1.0.0 |
| `v1.1.0/` | MFT 1.1.0 maintenance release (brief, status, testing record, release notes) |

Notes:
- Paths inside these records use MFT's original layout (`docs/batchNN/…`, `docs/v1.1.0/…`, `Roadmap.png` at the root). In this repository they are under `docs/archive/mft-1.1.0/`.
- Historical mentions of tools or processes that Painting Ball Z does not use (for example an issue tracker in `v1.1.0/PROMPT.md`) are part of the record only and carry no instruction.
- The complete MFT history up to commit `52fa40c` is also preserved in this repository's Git history. MFT's release tags were deliberately not copied to this repository.
- `.gdignore` keeps Godot from importing anything here (the archived image is not a game resource and is never exported).
