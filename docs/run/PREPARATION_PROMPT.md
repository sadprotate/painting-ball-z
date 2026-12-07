# PBZ-00 initialization brief (verbatim)

The owner's brief for the Painting Ball Z initialization (2026-12-07), saved verbatim as the record of what PBZ-00 was authorized to do. It authorized preparation only: identity migration, documentation integration, repository cleanup, technical reconciliation and critique. It is **not** the authorization of the autonomous roadmap run; that brief will be saved in `docs/run/PROMPT.md` when the owner gives it (CLAUDE.md §2.2). Where this brief and later owner instructions differ, the later instructions apply. Mentions of a former issue tracker below record the owner's instruction to remove it.

---

# Painting Ball Z — Project Initialization, Identity and Documentation Integration

You are now working on Painting Ball Z (PBZ), an independent multiplayer game developed by Sad Dev, originating from the completed MFT v1.1.0 Multiplayer First-Person Template.

Painting Ball Z is a private multiplayer game intended for the owner and his friends. It is also an autonomous game development experiment in which you will eventually receive one authorization to implement the entire game continuously.

This prompt authorizes project initialization, identity migration, documentation integration, technical reconciliation, repository cleanup and preparation only.

**Do not begin implementing the complete gameplay roadmap yet.**

## 1. Project directories

There are three separate directories on my desktop:

- `Desktop\PBZ` — The actual Painting Ball Z Godot project and independent Git repository.
- `Desktop\PBZ Release` — Contains the six new Markdown specification documents prepared collaboratively with ChatGPT.
- `Desktop\MFT` — The original Multiplayer First-Person Template project.

Resolve the actual Windows desktop path and verify these directories before proceeding.

The only project you are authorized to modify is PBZ.

Do not confuse PBZ with PBZ Release.

PBZ Release is a source directory for our prepared documentation. Do not modify, move or delete its contents.

MFT is a read-only reference. Never modify its files, branches, repository, releases, tags, configuration or local data.

O.N.L.Y. is also a separate project and must remain untouched.

## 2. Verify the inherited foundation

Before modifying anything:

- Verify the PBZ repository, Git remote, current branch and working tree.
- Verify that PBZ is independent from MFT.
- Confirm the exact MFT v1.1.0 release tag and originating commit.
- Verify the inherited Godot version and dependencies.
- Verify that the MFT v1.1.0 team system, team colors and nameplates are present.
- Verify that the inherited networking, session management, settings, input, recovery and export infrastructure are intact.
- Identify any unexpected changes or incomplete initialization work.

Record the verified MFT provenance in the appropriate project documentation.

Do not invent commit hashes, paths, configuration identifiers or implementation details.

Follow the protected-main Git workflow. Create an appropriate initialization branch rather than committing directly to main.

## 3. Permanently remove Jira from the development workflow

**We no longer use Jira. This is a permanent owner instruction and supersedes every inherited or newly prepared instruction concerning Jira.**

Some of the prepared documents and inherited MFT documentation may contain outdated Jira references from our previous development methodology.

Perform a repository-wide audit of the active PBZ project, including:

- Root-level Markdown documents.
- CLAUDE.md.
- GAME.md.
- ROADMAP.md.
- BALANCE.md.
- PROCEDURAL_GENERATION.md.
- TESTING.md.
- README.md.
- architecture.md.
- networking.md.
- All active feature documentation.
- Development scripts.
- Configuration files.
- Automation scripts and workflows.
- Task-tracking instructions.
- Other inherited development instructions.

Remove all obsolete Jira references, requirements, integrations, dependencies, issue mappings, synchronization instructions and authentication requirements from the active project.

Do not connect to Jira, create Jira issues or request Jira credentials.

Do not replace Jira with another external project management platform.

Preserve historical MFT documentation and Git history unchanged. Historical references are acceptable inside archived records that have no active instructional authority.

Our development management system consists exclusively of:

- Git and GitHub for source control, branches, pull requests and releases.
- ROADMAP.md as the authoritative implementation task inventory.
- `docs/run/STATUS.md` as the authoritative development progress record.
- Categorized feature documentation for persistent implementation knowledge.
- Unique PBZ task identifiers for implementation traceability.
- Individual Git commits associated with completed tasks.

The autonomous development process must be completely independent of Jira.

After integrating the new documents, perform another repository-wide search to verify that no active Jira requirements remain.

## 4. Establish the Painting Ball Z identity

Replace the inherited MFT product identity with Painting Ball Z.

Use the following identity:

| Property | Value |
| --- | --- |
| Game name | Painting Ball Z |
| Technical abbreviation | PBZ |
| Studio | Sad Dev |
| Initial game version | 0.0.1 |
| Target platform | Windows PC |
| Project type | Private multiplayer game |
| Player count | 2–8 |
| Template origin | MFT v1.1.0 |
| Executable name | PBZ.exe |
| Application ID | PBZ |
| Local data directory | Sad Dev/PBZ |

Review and update all relevant product identity configurations, including:

- Godot project configuration.
- Centralized product configuration.
- Application name and application ID.
- Game version.
- Window titles.
- Main menu branding and displayed version.
- Loading screens.
- Local user data directory.
- Settings persistence location.
- Log directory.
- Diagnostic product information.
- Export presets.
- Windows executable naming.
- Package naming.
- Export scripts.
- Release scripts and naming conventions.
- README.md.
- Project-specific test expectations.
- Other inherited MFT identity references that should now identify PBZ.

Preserve historical references to MFT when they document the project's provenance or inherited architecture.

Do not perform a blind global search-and-replace that could damage technical identifiers, inherited functionality, historical documentation or networking compatibility.

Initialize Painting Ball Z's versioning independently from MFT.

Inspect the inherited network protocol version and follow its existing compatibility rules. Do not arbitrarily reset or increment the network protocol version merely because the game has a new identity.

The final artistic redesign of the main menu, HUD, settings, logo and other interfaces belongs to the gameplay implementation roadmap.

For now, establish the correct product identity without beginning those future implementations.

## 5. EOS configuration — Mandatory exception

For now, Painting Ball Z will continue using the existing inherited Epic Online Services configuration.

Do not:

- Create a new EOS product.
- Create a new sandbox or deployment.
- Change existing EOS credentials.
- Change the existing EOS client ID or client secret.
- Change EOS client policies.
- Modify anything in the Epic Developer Portal.
- Modify the original MFT EOS configuration.
- Print, log or commit EOS credentials.

Keep the existing EOS product configuration intact.

However, Painting Ball Z must have its own application identity, local data directory and application-level session isolation.

Inspect how MFT separates different applications through lobby metadata, lobby filtering, application identifiers, connection handshakes and protocol validation.

Ensure PBZ players cannot accidentally discover, join or connect to incompatible MFT or O.N.L.Y. sessions, even when temporarily sharing an EOS product configuration.

Preserve and reuse existing application-isolation mechanisms wherever possible.

Verify session isolation to the extent possible with the available environment. Clearly distinguish automated verification from outstanding real EOS multiplayer validation.

Document the shared EOS configuration as an intentional temporary development decision.

A dedicated Painting Ball Z EOS product may be configured later through separate owner authorization.

## 6. Integrate the six prepared Markdown documents

The following files are located in the PBZ Release folder on my desktop:

- CLAUDE.md
- GAME.md
- BALANCE.md
- PROCEDURAL_GENERATION.md
- TESTING.md
- ROADMAP.md

Read all six documents in their entirety during this initialization review.

Before replacing inherited documentation, preserve the original MFT documentation and development history in an appropriate archive within PBZ, following existing repository conventions.

Preserve the inherited MFT CLAUDE.md as historical reference material.

Integrate the six new files into the PBZ repository using this intended structure:

```
PBZ/
├── CLAUDE.md
├── GAME.md
├── BALANCE.md
├── PROCEDURAL_GENERATION.md
├── TESTING.md
├── ROADMAP.md
├── README.md
└── docs/
    ├── features/
    │   ├── architecture.md
    │   ├── networking.md
    │   └── other inherited feature documents
    ├── run/
    └── archive/
        └── mft-1.1.0/
```

Adapt the exact archive structure to verified repository conventions when appropriate.

The new CLAUDE.md replaces the inherited root-level MFT CLAUDE.md as the authoritative engineering instruction document.

After integrating it, read it and follow its instructions, subject to the explicit preparation-only authorization in this prompt.

Do not simply copy the documents and assume they are correct.

They were prepared before we had access to the completed MFT v1.1.0 implementation. They must now be reconciled with the actual project.

Remove all obsolete Jira instructions from the integrated copies, as required by Section 3. Leave the original source documents in PBZ Release unchanged.

## 7. Document authority and modification rules

Establish the following documentation hierarchy:

| Document | Authority |
| --- | --- |
| CLAUDE.md | Engineering rules, autonomous development workflow and permanent technical requirements |
| GAME.md | Intended gameplay, creative direction and established game design |
| BALANCE.md | Initial numerical configuration and provisional balancing values |
| PROCEDURAL_GENERATION.md | Procedural arena generation requirements |
| TESTING.md | Testing methodology, acceptance cases and validation requirements |
| ROADMAP.md | Ordered implementation tasks, dependencies and internal milestones |
| README.md | Project overview, provenance and documentation index |
| docs/features/ | Actual implemented behavior and persistent technical knowledge |
| docs/run/ | Autonomous development authorization, progress, decisions and testing records |

Modify these documents where necessary to:

- Replace provisional project identifiers with verified identifiers.
- Establish correct project paths and repository references.
- Record the exact MFT version and originating commit.
- Reflect the new PBZ identity and initial version.
- Document the temporary inherited EOS configuration.
- Correct obsolete references to MFT as the active game.
- Correct inaccurate assumptions about inherited architecture.
- Correct broken document references.
- Resolve redundant or contradictory engineering instructions.
- Remove obsolete Jira requirements.
- Establish accurate implementation status.
- Reconcile technical dependencies.
- Correct implementation ordering where necessary.

Do not silently change owner-confirmed gameplay mechanics.

Do not convert provisional balancing values into immutable gameplay requirements.

Do not describe planned Painting Ball Z features as implemented.

If a design requirement conflicts with the actual architecture, document the conflict, propose a practical solution and identify whether owner approval is required.

You are authorized to resolve routine technical and documentation inconsistencies independently.

## 8. Update architecture.md

Locate the inherited architecture.md, normally under `docs/features/`.

Read it and inspect the relevant actual implementation.

Adapt it into the authoritative technical architecture document for Painting Ball Z.

Document:

- Verified MFT v1.1.0 provenance.
- Existing Godot architecture and rendering configuration.
- Project folder structure.
- Centralized product identity and versioning.
- Existing autoloads, managers, scenes and reusable systems.
- Session and lobby architecture.
- Team assignment, team colors and team management.
- Nameplate implementation.
- Keyboard, mouse and controller architecture.
- Settings and input configuration.
- Existing player controller.
- Existing movement and physics architecture.
- Existing interaction systems.
- UI architecture and reusable components.
- Audio architecture.
- Developer tools and diagnostics.
- Existing testing infrastructure.
- Windows export and packaging infrastructure.
- Extension points available to Painting Ball Z.

Clearly distinguish:

1. Functionality inherited and currently implemented.
2. Functionality requiring adaptation for Painting Ball Z.
3. New functionality planned in ROADMAP.md.
4. Technical limitations or dependencies requiring verification.

Explain how Painting Ball Z's future gameplay systems should integrate with the existing architecture rather than replace it unnecessarily.

Do not implement those systems during this preparation stage.

## 9. Update networking.md

Locate and review the inherited networking.md and relevant networking implementation.

Adapt the document to accurately describe Painting Ball Z's existing networking foundation and planned extensions.

Include:

- Current EOS integration and temporary shared EOS product configuration.
- Application-level session isolation.
- Public and private lobbies.
- Lobby discovery and join codes.
- Stable player identities.
- Network protocol versioning.
- Host authority.
- Client validation.
- Team assignments and team changes.
- Nameplate and team-color synchronization.
- Text chat.
- Reconnection and the existing three-minute reservation window.
- Host migration.
- State synchronization and recovery.
- Existing multiplayer testing capabilities.
- Network transport limitations.
- Security and peer-hosted trust limitations.

Also document the planned networking requirements for:

- Host-selected procedural seeds.
- Deterministic arena generation.
- Generated world state.
- Projectile simulation.
- Directional knockback.
- Player movement and collision.
- Scoring and streaks.
- Power auras.
- Loot collection.
- Individual and shared team income.
- Equipment and character upgrades.
- Shopping phases.
- Respawning.
- Environmental hazards and portals.
- Round progression.
- Extended competitive sessions.
- Endless arena.
- Recovery of all game-specific state after reconnection or host migration.

These are planned extensions, not claims of existing implementation.

Painting Ball Z does not allow new players to join an active game session. Reconnecting previously admitted players remains supported.

Voice communication is not part of Painting Ball Z. Document its planned removal or disabling while preserving unrelated MFT communication functionality.

## 10. Reconcile remaining inherited documentation

Review the inherited feature documentation and its index.

Update project-specific references that would otherwise cause confusion.

Preserve accurate technical knowledge about reusable systems.

Archive completed MFT development records rather than treating them as active Painting Ball Z tasks.

Identify inherited demonstration functionality that will eventually be removed or replaced by Painting Ball Z, including the demonstration map and unrelated test gameplay.

Do not prematurely remove inherited technical fixtures or automated tests that remain useful for regression validation.

Update README.md so it accurately describes Painting Ball Z, its provenance, current development status and documentation structure.

Review any inherited visual roadmap. Archive the MFT roadmap image so it cannot be mistaken for the Painting Ball Z implementation roadmap.

ROADMAP.md is the authoritative Painting Ball Z development plan.

Ensure that obsolete instructions from MFT or any previous project do not conflict with the new PBZ CLAUDE.md.

## 11. Critique the complete game and roadmap

Act as an experienced game developer, technical collaborator and constructive critic.

Do not blindly implement our specifications without evaluating their technical feasibility.

Review the complete GAME.md, BALANCE.md, PROCEDURAL_GENERATION.md, TESTING.md and proposed 175-task ROADMAP.md against the verified MFT v1.1.0 architecture.

Identify:

- Missing implementation tasks.
- Duplicated or unnecessary tasks.
- Incorrect technical dependencies.
- Contradictions between documents.
- Multiplayer synchronization risks.
- Procedural generation risks.
- Physics and performance risks.
- Host migration and reconnection requirements.
- Excessive complexity.
- Opportunities to reuse inherited systems.
- Missing acceptance criteria.
- External dependencies.
- Features that cannot be adequately validated without real human players.

Pay particular attention to the interaction between procedural arenas, variable gravity, momentum preservation, unlimited statistical upgrades, projectile simulation, portals, player collisions and multiplayer synchronization.

You may correct routine technical ordering and documentation inconsistencies.

Do not remove, simplify or change approved gameplay features merely because implementing them is difficult.

Do not manufacture filler tasks to reach a particular task count.

If the roadmap requires additional tasks, add justified tasks and update dependencies, acceptance references and progress calculations.

The original 175 tasks are a proposed inventory, not a mandatory task count.

Report any substantial design or scope changes for owner approval.

## 12. Prepare the autonomous development workflow

Painting Ball Z will be developed through one complete autonomous implementation run.

The owner will give one explicit authorization for the entire approved roadmap.

Internal milestones organize dependencies and progress. They are not separately authorized development batches.

The workflow must support:

- One complete implementation authorization.
- One primary autonomous development branch.
- Sequential implementation according to dependencies.
- Individual task commits.
- Focused testing after each task.
- Minimal unnecessary testing and token usage.
- Persistent categorized feature documentation.
- Repository-based task tracking.
- Percentage-based progress tracking.
- Persistent task acceptance and implementation records.
- Recovery after context compaction.
- Recovery after session interruptions.
- Automatic continuation between milestones.
- Final complete integration and regression testing.
- Automatic Windows playtest export and ZIP packaging.
- A final practical human playtest checklist.
- Human approval before pull request creation.
- Explicit authorization before merging.

Ensure CLAUDE.md and ROADMAP.md describe this workflow consistently.

### Persistent progress tracking

Prepare the persistent progress-record structure required for the future autonomous run.

The authoritative progress record is:

`docs/run/STATUS.md`

It must include:

- Total authorized implementation tasks.
- Completed implementation tasks.
- Remaining tasks.
- Blocked tasks.
- Failed tasks.
- Deferred tasks.
- Outstanding human validation.
- Overall completion percentage.
- Current milestone.
- Current task identifier.
- Last completed task identifier.
- Next available task.
- Relevant Git commits.
- Focused test results.
- Technical decisions.
- Outstanding questions.
- Known issues and blockers.
- Resumption instructions.

Calculate implementation progress using:

`Completed implementation tasks / Total authorized implementation tasks × 100`

Do not inflate progress by counting failed, blocked or incomplete implementations as completed.

Track implementation completion separately from human acceptance.

If the authorized task inventory changes, record the reason and update the denominator transparently.

Progress must be updated after each completed implementation task.

When recovering from context compaction or session interruption, read CLAUDE.md, the persistent run records and relevant feature documentation, verify Git status and resume from the next unfinished task.

Do not repeat completed implementations or already-passed tests unnecessarily.

### Implementation efficiency

Preserve our established development methodology:

- Implement the current task.
- Perform the smallest meaningful verification.
- Correct failures and retest affected functionality.
- After three distinct unsuccessful correction attempts, document the blocker and proceed with independent work where possible.
- Update feature documentation and persistent progress.
- Commit the implementation.
- Continue automatically to the next available task.

Do not perform a complete regression suite after every implementation.

Do not export a new Windows build after every implementation.

Do not request approval between ordinary tasks or internal milestones.

The complete gameplay implementation has not started and must not be represented as having started.

Initialize its progress at 0%.

## 13. Validate project initialization

Run the smallest meaningful checks necessary to verify the initialization changes.

Appropriate checks include:

- Correct PBZ project identity.
- Correct game version.
- Correct application and local data identifiers.
- Correct export configuration.
- Godot project import and startup.
- Relevant product configuration tests.
- Relevant application isolation checks.
- Documentation consistency.
- Existing inherited architecture integrity.
- Git repository and remote verification.
- Confirmation that EOS credentials and configuration remain unchanged.
- Confirmation that no active Jira requirements remain.
- Confirmation that the original MFT and O.N.L.Y. projects remain untouched.
- Confirmation that PBZ Release remains unchanged.

Do not unnecessarily repeat the entire MFT regression suite.

Do not implement Painting Ball Z gameplay to satisfy initialization checks.

Report automated results separately from outstanding human validation.

Never claim an unperformed test passed.

## 14. Deliver the preparation report

When finished, provide a concise but complete report containing:

1. Verified PBZ project location.
2. Verified repository and Git remote.
3. Exact originating MFT release tag and commit.
4. New product identity and version.
5. Updated configuration files.
6. EOS configuration preservation and session-isolation findings.
7. Integrated Markdown documents.
8. Archived MFT documentation.
9. architecture.md changes.
10. networking.md changes.
11. Other inherited documentation changes.
12. Repository-wide Jira removal findings.
13. Confirmation that no active Jira requirements remain.
14. Roadmap critique and corrections.
15. Revised total implementation task count, if changed.
16. Persistent progress-tracking structure.
17. Tests performed and actual results.
18. Outstanding human validation.
19. External dependencies.
20. Technical blockers and concerns.
21. Decisions made without explicit owner guidance.
22. Questions requiring owner approval.
23. Git branch, commit and working-tree status.
24. Whether PBZ is ready for the autonomous development authorization.

Record the initialization work in the repository using the established Git workflow.

Do not merge into main without explicit authorization.

Do not publish a release yet.

Do not begin implementing the gameplay roadmap.

Stop after completing project initialization, identity migration, documentation integration, repository cleanup, technical reconciliation, technical critique and the preparation report.

Wait for my explicit authorization before beginning the complete autonomous Painting Ball Z implementation.
