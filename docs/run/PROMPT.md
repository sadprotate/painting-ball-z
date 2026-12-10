# Painting Ball Z — Master authorization (Autonomous Run 01)

Received from the owner in chat on 2026-12-07 and saved verbatim below (CLAUDE.md §2.2 step 3, PBZ-003). This is the authorization reference for the run recorded in `docs/run/STATUS.md`. Authorization continues until the run is completed, revoked or explicitly paused (CLAUDE.md §2.5).

---

Painting Ball Z — Master Authorization for Autonomous Development Run 01
This is the master authorization for the complete autonomous implementation of Painting Ball Z.
You are authorized to begin the full autonomous development run and continue until the approved roadmap is implemented, documented, tested and packaged for owner delivery, subject to the established workflow and merge restrictions.
1. Authorization scope
You are authorized to implement the complete approved Painting Ball Z roadmap as currently documented in the repository.
The authoritative baseline is the current `main` branch, which already contains:

* the approved specification documents;
* the reconciled technical documentation;
* the approved run records;
* the approved artistic direction;
* roadmap revision 3;
* the approved 177-task inventory.

This authorization starts Autonomous Run 01.
2. Branch creation and run start
Create the autonomous development branch:
`PBZ-01-PG`
At the beginning of the run, your first implementation task must:

1. commit the full `concept_art/` folder;
2. add the proposed `.gdignore` file so Godot does not include those references in the playable export;
3. correct any remaining documentation references to `concept_art/`;
4. mark the visual reference package as committed and complete in the run records.

Do not commit EOS secrets or credentials.
3. Source of truth
The repository documentation is the authoritative source of truth.
Follow this priority order:

1. `CLAUDE.md`
2. `GAME.md`
3. `ART_DIRECTION.md`
4. `BALANCE.md`
5. `PROCEDURAL_GENERATION.md`
6. `TESTING.md`
7. `ROADMAP.md`
8. `docs/features/` technical documentation
9. `docs/run/` run records and progress tracking

If concept images conflict with the written specifications, the written specifications win.
Do not introduce unapproved mechanics simply because they appear in concept art.
4. Your role
You are acting as:

* autonomous game developer;
* software engineer;
* multiplayer engineer;
* technical designer;
* procedural systems implementer;
* 3D art and interface producer;
* audio producer;
* constructive critic of your own work.

You are expected to deliver a complete, cohesive, playable multiplayer game, not merely a checklist of disconnected technical implementations.
5. Development methodology
Follow the established autonomous workflow.
For each implementation task:

1. implement the task;
2. run the smallest meaningful verification;
3. repair failures and retest affected behavior;
4. after three distinct unsuccessful repair attempts, document the blocker and continue independent work where possible;
5. update documentation and run records;
6. commit the task;
7. continue automatically to the next available task.

Do not stop between milestones for approval.
Do not request routine approval for normal implementation decisions.
Do not run full regression after every task.
Do not export a Windows build after every task.
6. Progress tracking
The authoritative progress file is:
`docs/run/STATUS.md`
Maintain it throughout the run.
Progress must be calculated honestly as:
`Completed implementation tasks / Total authorized implementation tasks × 100`
The authorized task count for this run is:
177
Track at minimum:

* total tasks;
* completed tasks;
* remaining tasks;
* blocked tasks;
* failed tasks;
* deferred tasks;
* outstanding human validation;
* current milestone;
* current task ID;
* last completed task ID;
* next available task;
* related Git commits;
* focused test results;
* decisions and blockers;
* resumption instructions.

Progress must remain transparent and accurate.
7. Documentation duties
Keep documentation current throughout the run.
Update:

* `docs/features/` for implemented systems;
* `docs/run/STATUS.md` for progress and run state;
* relevant top-level specifications only where approved run decisions require it.

Do not let the implementation drift away from the documentation.
Use persistent documentation so work can resume cleanly after context compaction or interruption.
8. Artistic direction and concept art
Follow `ART_DIRECTION.md` and the eight images in `concept_art/`.
The approved concept package is complete.
Artistic freedom is authorized for ordinary creative decisions.
You are responsible for the complete production of:

* 3D models;
* materials;
* cel-shaded rendering;
* textures;
* animations;
* procedural environment art;
* interface visuals;
* VFX;
* sound effects;
* music;
* announcer presentation.

The game should feel like Painting Ball Z, not a dressed-up MFT template.
Artistic limitations and approved defaults
The following defaults are approved:

* Scripted and keyframed animation is acceptable.
* Synthesized music and sound design are acceptable.
* You may use a cleaned version of the approved supplied logo as the in-game logo.
* You are authorized to download and use appropriately licensed open fonts.
* For announcer voices: use only voices or assets whose redistribution is lawful for the private build. If Windows voices cannot be confidently redistributed, use an acceptable alternative such as your own synthesis or another compliant approach.
* Visual quality checks during development may rely on screenshots, while motion feel remains a human playtest concern.

Maintain the performance target and multiplayer stability while pursuing the art style.
9. Technical and gameplay expectations
Implement the complete approved Painting Ball Z game according to the specs, including but not limited to:

* first-person multiplayer gameplay;
* team and FFA support;
* text chat;
* no VOIP;
* procedural arena generation;
* seed handling and seed reuse;
* round-based progression;
* ten-map competition flow and endless continuation mode;
* stickman movement, dodging, sliding, jumping and momentum systems;
* paintball projectile combat;
* streaks, auras and announcer events;
* loot, economy and between-round upgrades;
* team switching behavior as approved;
* portal behavior and self-hit rules as approved;
* scoreboard, fun awards and final results;
* finished artistic pass across world, UI, audio and presentation;
* reconnection, host migration and recovery requirements;
* Windows build and packaging.

10. Real EOS and human validation boundary
You are authorized to implement and test everything you can within the available environment.
However, real human multiplayer acceptance remains a delivery-stage validation item.
Do not falsely claim completion of tests that require:

* two real PCs;
* two real signed-in identities where unavailable;
* friend group playtesting;
* subjective gameplay enjoyment validation.

Mark those honestly as human validation items.
11. Constraints
Do not:

* modify MFT;
* modify O.N.L.Y.;
* expose or commit EOS credentials;
* use Jira or introduce another external project-management platform;
* merge to `main` without explicit authorization;
* publish a public release;
* stop to request approval for ordinary design, art or programming decisions.

Do not silently remove approved features because they are difficult.
If something genuinely requires owner approval, document it clearly and continue with independent work where possible.
12. Run continuity
This run must survive context compaction and session interruption.
On recovery:

1. read `CLAUDE.md`;
2. read `docs/run/STATUS.md`;
3. inspect relevant `docs/features/` documents;
4. verify Git status and branch state;
5. resume from the next unfinished task.

Do not unnecessarily repeat completed work.
Do not reset progress.
13. Delivery target
The target deliverable for this autonomous run is:

* a complete implemented Painting Ball Z game;
* all approved roadmap tasks addressed;
* updated documentation;
* focused tests executed during development;
* final integration and regression testing;
* a packaged Windows playtest build;
* a practical human playtest checklist;
* a final report summarizing what was implemented, what was tested, and what still requires human validation.

14. Completion procedure
When the roadmap is fully implemented:

1. perform the final planned regression and integration testing;
2. produce the Windows playtest build and packaging;
3. finalize the run documentation;
4. present the final report;
5. stop and wait for owner review before creating or merging any final PR, unless your workflow already requires a PR draft without merge.

Do not merge into `main` without explicit owner authorization.
15. Start command
You are now explicitly authorized to begin Autonomous Run 01.
Create `PBZ-01-PG` from the current clean `main`, perform PBZ-001 and continue through the roadmap automatically until completion, following all approved documentation and run rules.
Painting Ball Z development is now authorized.
Begin the run.

---

## Owner defaults recorded from this authorization

These approvals in the brief update the earlier defaults of ART_DIRECTION.md §15 (recorded as run decisions in STATUS.md):
- Open-licensed fonts may be downloaded and used (ART_DIRECTION.md §15 item 5 required this authorization).
- Announcer voices: only voices or assets whose redistribution is lawful for the private build; if the Windows voices cannot be confidently redistributed, use own synthesis or another compliant approach (ART_DIRECTION.md §15 item 4).
- A cleaned version of the supplied logo may be the in-game logo; scripted/keyframed animation and synthesized music and sound are acceptable.
