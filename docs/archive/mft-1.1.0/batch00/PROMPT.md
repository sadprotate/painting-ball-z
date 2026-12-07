MFT — Batch 00: Development Workflow Setup
This is the first development batch for MFT (Multiplayer First-person Template).
The purpose of this batch is to validate your access to the local project and GitHub repository, and establish our permanent batch versioning and Git workflow.
Task 1 — Verify project access

* Read `CLAUDE.md` in its entirety before doing anything else.
* Confirm that your working directory is the MFT project.
* Verify access to `project.godot` and the local Git repository.
* Verify that GitHub remote access is working.
* Verify that `main` is clean and up to date.
* Do not modify anything until these checks pass.

Task 2 — Create the development branch
Create a new branch from the latest `main`:
`MFT-00-PG`
All changes for this batch must be made on this branch.
Task 3 — Update CLAUDE.md
Read and preserve all existing project requirements, development instructions, testing rules and documentation practices.
Update the development workflow to use numbered batches instead of phases.
Establish the following mandatory branch naming convention:
`MFT-<batch number>-<developer initials>`
Examples:

* `MFT-00-PG`
* `MFT-01-PG`
* `MFT-02-PG`
* `MFT-03-PG`

Batch numbers must use at least two digits. Developer initials must be supplied by the developer. Do not invent batch numbers or initials.
Establish the following permanent Git workflow:

1. Always read `CLAUDE.md` first when starting or resuming a development session.
2. Before starting a new batch, verify that `main` is clean and synchronized with GitHub.
3. Create the corresponding development branch from the latest `main`.
4. Never overwrite, reset or recreate an existing branch without permission.
5. Never commit or push directly to `main`.
6. Complete tasks sequentially without requesting approval between tasks.
7. Test only the current task and its directly affected dependencies.
8. Update the relevant categorized feature documentation.
9. Commit each completed task together with its documentation.
10. Perform one general integration and regression test after all tasks are completed, appropriate to the batch scope.
11. Prepare a human playtest checklist when applicable.
12. Push the development branch to GitHub.
13. Wait for the developer's approval of the batch or human playtest results.
14. Once approved, create a pull request targeting `main`.
15. Never merge a pull request without explicit authorization.
16. After an authorized merge, switch to `main`, pull the latest changes and verify that the working tree is clean.
17. Never force-push, discard uncommitted work or delete branches without explicit permission.

Use `docs/batch00/`, `docs/batch01/`, `docs/batch02/`, etc., for batch-specific documentation, while retaining the categorized feature documentation system.
Keep `CLAUDE.md` concise. Replace conflicting or obsolete instructions rather than duplicating them.
Task 4 — Validate and publish

* Review the updated `CLAUDE.md` for contradictions, missing requirements and obsolete phase terminology.
* Confirm that all existing MFT technical requirements remain intact.
* Confirm that no unrelated project files have been modified, except batch documentation required by the workflow.
* Commit the changes.
* Push `MFT-00-PG` to GitHub.

This is a documentation-only batch. Do not run unnecessary Godot tests, create gameplay systems, install dependencies or begin EOS integration.
Task 5 — Final report
Provide a concise report confirming:

* Local project access.
* GitHub access.
* Development branch creation.
* Changes made to `CLAUDE.md`.
* Commit and push status.
* Any issues or limitations encountered.

Stop and wait for my approval before creating the pull request.
Do not merge anything into `main` without my explicit authorization.
