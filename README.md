# Painting Ball Z

**Painting Ball Z (PBZ)** by **Sad Dev**: a private Windows PC multiplayer arena FPS for two to eight human players. It combines visible ballistic paintball projectiles, directional knockback, fast arena movement, procedural arenas, cosmetic power auras and between-round upgrades. It is built for friends and as an experiment in autonomous game development; it is not a commercial or Steam project.

## Status

| Item | Value |
| --- | --- |
| Version | 0.0.1 (network protocol 5) |
| Stage | Initialized (PBZ-00, 2026-12-07). No gameplay implemented yet; the original MFT demonstration content is still present |
| Roadmap | 177 tasks in 11 internal milestones (`ROADMAP.md`); 0/177 complete, 0.0% (`docs/run/STATUS.md`) |
| Execution | Waiting for the owner's explicit authorization of the autonomous run (`CLAUDE.md` §12) |
| EOS | Shares the inherited MFT EOS configuration temporarily (owner decision); the gitignored credentials file was copied from MFT's local configuration with owner authorization; EOS sign-in and lobby checks pass |
| Repository | `sadprotate/painting-ball-z` (private) |

## Provenance

Created from the released **MFT v1.1.0** template (Multiplayer First-person Template, `sadprotate/MFT`): tag `v1.1.0`, commit `52fa40c8089f4ad6f9e54eff139c0285d5ea635a`, network protocol 5. The repository is independent (not a fork): MFT's history up to that commit is kept, MFT's release tags were not copied, and MFT's documentation is archived read-only in `docs/archive/mft-1.1.0/` (`docs/archive/README.md`). MFT and O.N.L.Y. are separate projects that this repository never modifies.

## Prerequisites (development)

- Windows 10/11 x64
- Godot 4.7.2 stable **Mono** editor and console executable, with the 4.7.2 mono export templates (the project uses typed GDScript only)
- Python 3 (export dependency check), Git, GitHub CLI
- Microsoft Visual C++ 2015-2022 x64 runtime (bundled app-locally into exports)
- For real EOS: the gitignored `config/eos_credentials.cfg` (see `config/eos_credentials.example.cfg`; never commit it)

Technology: Forward+ renderer (D3D12 on Windows), Jolt Physics, Epic Online Services through EOSG 2.3.1 (EOS SDK 1.19.1.2), host-authoritative player-hosted sessions.

## Common commands

`<godot>` is the Godot 4.7.2 mono console executable. Details: `TESTING.md` and `docs/features/testing_diagnostics.md`.

```powershell
<godot> --headless --path . -s res://tests/core_config_test.gd
<godot> --headless --path . res://tests/unit/unit_tests.tscn -- --profile=dev7 --provider=none
powershell -ExecutionPolicy Bypass -File tools\export_windows.ps1 -Godot <godot> -AllowMissingCredentials
```

Exported builds go to `build/windows/PBZ.exe` (gitignored). Player data lives in `%APPDATA%\Sad Dev\PBZ` (settings, logs, EOS cache).

## Documentation

| Document | Authority |
| --- | --- |
| [`CLAUDE.md`](CLAUDE.md) | Permanent engineering, execution, security, testing and repository rules |
| [`GAME.md`](GAME.md) | Creative authority: confirmed mechanics, intended presentation, provisional defaults and open decisions |
| [`PROCEDURAL_GENERATION.md`](PROCEDURAL_GENERATION.md) | Detailed generation requirements, subject to GAME.md |
| [`BALANCE.md`](BALANCE.md) | Initial numerical configuration and tuning policy, subject to confirmed GAME.md rules |
| [`TESTING.md`](TESTING.md) | Test and acceptance requirements, subject to CLAUDE.md |
| [`ROADMAP.md`](ROADMAP.md) | Complete ordered task inventory, dependencies and acceptance criteria |
| [`ART_DIRECTION.md`](ART_DIRECTION.md) | Intended artistic presentation and production guidance, subject to GAME.md; reference index for `concept_art/` |
| `README.md` | This overview |
| [`docs/features/`](docs/features/README.md) | Actual implementation knowledge (start with `architecture.md` and `networking.md`) |
| [`docs/run/`](docs/run/STATUS.md) | Run records: progress ledger (`STATUS.md`), PBZ-00 initialization record (`PREPARATION.md`), later the run brief and playtest checklist |
| [`docs/archive/`](docs/archive/README.md) | Frozen MFT v1.1.0 records; history only, no authority |

## Project management

Git and GitHub, `ROADMAP.md` (task inventory with stable `PBZ-NNN` IDs), `docs/run/STATUS.md` (progress), the feature documents and one commit per task. No external issue tracker is used. `main` receives work only through reviewed, owner-approved merges.
