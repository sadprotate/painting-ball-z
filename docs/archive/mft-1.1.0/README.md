# MFT — Multiplayer First-person Template

**Version 1.1.0** (Git tag `v1.1.0`, network protocol 5): MFT 1.0.0 (tag `v1.0.0`, the first official stable release, owner-approved 2026-12-05) plus parties, teams, player skin colours, team and party text chat, player nameplates and expanded display settings.

MFT is a reusable Godot foundation for player-hosted multiplayer first-person games on Windows PC. It is a template, not a game. It includes:
- Epic Online Services sign-in, public and private lobbies with a browser and join codes, P2P sessions for up to eight players;
- global, team and party text chat; lobby and proximity voice with sound propagation, plus intercom and radio demonstrations;
- lobby parties and teams (up to ten), ten player skin colours on the character model and configurable player nameplates, each of which can be disabled;
- host administration and vote kick;
- late joining, reconnection with reserved places, and host transfer and migration;
- a first- and third-person character with synchronized physics objects, doors and lights;
- a complete settings window, with keyboard, mouse and controller input, and display settings for every practical resolution and aspect ratio (1440p, 4K, 8K, ultrawide, super-ultrawide, several monitors);
- a removable demonstration map.

## Get the exact 1.1.0 source
```
git clone --branch v1.1.0 <MFT repository URL> <GameFolder>
```
Alternatively, use `git archive --format=zip --output MFT-1.1.0.zip v1.1.0` for the files only (`v1.0.0` remains available). A new game then gets its own repository, identity, version, application ID, data folder and EOS project. Start with [docs/features/template_guide.md](docs/features/template_guide.md).

## Requirements
- Godot 4.7.2 (mono editor; the project uses GDScript only, Forward+ with D3D12, Jolt physics) and its export templates.
- Python 3 for the Windows export checks.
- For online play, the game's own EOS game-client credentials in `config/eos_credentials.cfg` (copy `config/eos_credentials.example.cfg`; this file is gitignored and never committed).

## Documentation
| Where | What |
| --- | --- |
| [docs/features/template_guide.md](docs/features/template_guide.md) | Quick start for a new game, what to keep, extension points, MFT versions and maintenance |
| [docs/features/README.md](docs/features/README.md) | Index of the feature documentation (architecture, networking, sessions, recovery, groups, player, interactions, communication, audio, settings, controls, administration, testing) |
| [docs/features/architecture.md](docs/features/architecture.md) | Module layout, central configuration (`project.godot` through `core/product.gd`), maps and demonstration content, versioning, template maintenance, Windows export (`tools/export_windows.ps1`) |
| [docs/features/networking.md](docs/features/networking.md) | EOS setup and configuring another game's EOS project |
| [docs/features/testing_diagnostics.md](docs/features/testing_diagnostics.md) | Automated tests, diagnostics overlay (F3), logs and the validation status |
| [docs/batch00](docs/batch00) … [docs/batch06](docs/batch06) | Development history up to 1.0.0: briefs, status, playtests and the Batch 06 bug register |
| [docs/v1.1.0](docs/v1.1.0) | MFT 1.1.0: brief, status, testing record and release notes |
| [CLAUDE.md](CLAUDE.md) | Working rules for Claude Code in this repository |

## Status
- The original roadmap (Batches 00–06) is complete.
- Batch 06 validated MFT with automated regression, simulated stress and eight-player tests, and a two-PC EOS playtest by the owner.
- Real group sessions with three to eight players and some individual checks are still deferred. See [docs/batch06/PLAYTEST.md](docs/batch06/PLAYTEST.md) "Deferred after MFT 1.0.0".
- MFT 1.1.0 was validated with automated tests on one PC (including three-instance group sessions over local ENet and a real second monitor); its multi-computer and hardware checks are deferred to the next game (docs/v1.1.0/TESTING.md).
- Later template changes are versioned maintenance: patch versions (1.1.1) for fixes, minor versions (1.2.0) for compatible improvements, 2.0.0 for incompatible changes.
- Games created from MFT never update automatically.
