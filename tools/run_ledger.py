"""Run ledger helper for docs/run/STATUS.md (developer tool, not exported).

Keeps the task ledger, the progress counters and the milestone table of
docs/run/STATUS.md consistent (CLAUDE.md section 2.5). The ledger table is the
source of truth; every count is recomputed from it.

Usage (from the repository root):
  python tools/run_ledger.py set <ID> <state> [--evidence TEXT] [--manual TEXT] [--commit TEXT]
  python tools/run_ledger.py fill-commits      # replace "(this commit)" by the task commit hash
  python tools/run_ledger.py recount           # recompute counters only
  python tools/run_ledger.py show              # print progress line and next eligible task

States: pending, in progress, completed, blocked, failed (failed counts as blocked).
"""
from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

STATUS = Path(__file__).resolve().parent.parent / "docs" / "run" / "STATUS.md"
ROW = re.compile(r"^\| (PBZ-\d{3}) \| (M\d\d) \|")
STATES = {"pending", "in progress", "completed", "blocked", "failed"}


def split_row(line: str) -> list[str]:
    cells = line.strip().strip("|").split(" | ")
    return [c.strip() for c in cells]


def join_row(cells: list[str]) -> str:
    return "| " + " | ".join(cells) + " |"


def load() -> list[str]:
    return STATUS.read_text(encoding="utf-8").split("\n")


def save(lines: list[str]) -> None:
    STATUS.write_text("\n".join(lines), encoding="utf-8", newline="\n")


def ledger(lines: list[str]) -> list[tuple[int, list[str]]]:
    rows = []
    for i, line in enumerate(lines):
        if ROW.match(line):
            rows.append((i, split_row(line)))
    return rows


def recount(lines: list[str]) -> list[str]:
    rows = ledger(lines)
    total = len(rows)
    count = {s: 0 for s in STATES}
    milestones: dict[str, list[int]] = {}
    last_completed = "None"
    next_task = "None"
    current = "None"
    milestone_of: dict[str, str] = {}
    human = 0
    for _, cells in rows:
        milestone_of[cells[0]] = cells[1]
        state = cells[4]
        count[state] = count.get(state, 0) + 1
        ms = milestones.setdefault(cells[1], [0, 0])
        ms[0] += 1
        if state == "completed":
            ms[1] += 1
            last_completed = cells[0]
        if state == "in progress" and current == "None":
            current = cells[0]
        if state == "pending" and next_task == "None":
            next_task = cells[0]
        if cells[7] not in ("—", "", "none", "None"):
            human += 1
    done = count["completed"]
    blocked = count["blocked"] + count["failed"]
    pending = count["pending"]
    active = count["in progress"]
    pct = round(done * 100.0 / total, 1) if total else 0.0
    out = []
    for line in lines:
        if line.startswith("`") and "completed |" in line and "% |" in line:
            line = (f"`{done}/{total} completed | {pct:.1f}% | {active} in progress | {blocked} blocked | "
                    f"{pending} pending | human validation pending: {human} tasks`")
        elif line.startswith("| Completed |"):
            line = f"| Completed | {done} | |"
        elif line.startswith("| In progress |"):
            line = f"| In progress | {active} | |"
        elif line.startswith("| Blocked |"):
            line = f"| Blocked | {blocked} | Includes failed tasks |"
        elif line.startswith("| — of which failed |"):
            cells = split_row(line)
            cells[1] = str(count["failed"])
            line = join_row(cells)
        elif line.startswith("| Pending (remaining) |"):
            line = f"| Pending (remaining) | {pending} | Includes deferred tasks |"
        elif line.startswith("| Human validation pending |"):
            cells = split_row(line)
            cells[1] = str(human)
            line = join_row(cells)
        elif line.startswith("| Overall completion |"):
            line = f"| Overall completion | {pct:.1f}% | |"
        elif line.startswith("| Last completed task |"):
            line = f"| Last completed task | {last_completed} |"
        elif line.startswith("| Next eligible task |"):
            line = f"| Next eligible task | {next_task} |"
        elif line.startswith("| Current task |"):
            line = f"| Current task | {current if current != 'None' else next_task} |"
        elif line.startswith("| Current milestone |"):
            # The milestone of the current task (in progress, else the next eligible one).
            task = current if current != "None" else next_task
            line = f"| Current milestone | {milestone_of.get(task, 'None')} |"
        else:
            m = re.match(r"^\| (M\d\d) \| (.+?) \| (\d+) \| (\d+) \| ([\d.]+)% \|$", line)
            if m and m.group(1) in milestones:
                t, c = milestones[m.group(1)]
                line = f"| {m.group(1)} | {m.group(2)} | {t} | {c} | {round(c * 100.0 / t, 1):.1f}% |"
            elif line.startswith("| **Total** |"):
                line = f"| **Total** | | **{total}** | **{done}** | **{pct:.1f}%** |"
        out.append(line)
    return out


def set_task(lines: list[str], task: str, state: str, evidence: str | None, manual: str | None,
             commit: str | None) -> list[str]:
    if state not in STATES:
        sys.exit(f"unknown state '{state}'")
    for i, cells in ledger(lines):
        if cells[0] == task:
            cells[4] = state
            if evidence is not None:
                cells[5] = evidence
            if manual is not None:
                cells[7] = manual
            if commit is not None:
                cells[6] = commit
            elif state == "completed" and cells[6] in ("—", ""):
                cells[6] = "(this commit)"
            lines[i] = join_row(cells)
            return lines
    sys.exit(f"task {task} not in the ledger")


def fill_commits(lines: list[str]) -> list[str]:
    for i, cells in ledger(lines):
        if cells[6] == "(this commit)":
            log = subprocess.run(["git", "log", "--format=%h %s", "-n", "400"], capture_output=True,
                                 text=True, cwd=STATUS.parent.parent.parent).stdout
            for entry in log.splitlines():
                sha, _, subject = entry.partition(" ")
                if re.match(rf"^{cells[0]}\b", subject) or re.match(rf"^PBZ-\d{{3}}(/PBZ-\d{{3}})*.*\b{cells[0]}\b", subject.split(":")[0]):
                    cells[6] = f"`{sha}`"
                    lines[i] = join_row(cells)
                    break
    return lines


def main() -> None:
    args = sys.argv[1:]
    if not args:
        sys.exit(__doc__)
    lines = load()
    cmd = args[0]
    if cmd == "set":
        task, state = args[1], args[2]
        opts = {"--evidence": None, "--manual": None, "--commit": None}
        rest = args[3:]
        while rest:
            key = rest.pop(0)
            opts[key] = rest.pop(0)
        lines = set_task(lines, task, state, opts["--evidence"], opts["--manual"], opts["--commit"])
    elif cmd == "fill-commits":
        lines = fill_commits(lines)
    elif cmd not in ("recount", "show"):
        sys.exit(__doc__)
    lines = recount(lines)
    if cmd != "show":
        save(lines)
    for line in lines:
        if line.startswith("`") and "% |" in line:
            print(line)
        if line.startswith("| Next eligible task |"):
            print(line)


if __name__ == "__main__":
    main()
