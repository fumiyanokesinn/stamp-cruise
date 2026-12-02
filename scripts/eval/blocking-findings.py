#!/usr/bin/env python3
"""Print open harness findings that block unfinished product epics."""

import argparse
from collections import Counter
from pathlib import Path
import re
import sys


def fields(line, separator):
    result = {}
    for part in line.split("|")[1:]:
        key, found, value = part.strip().partition(separator)
        if found:
            result[key.strip()] = value.strip()
    return result


def blocking_findings(findings, backlog):
    unfinished = set()
    blockers = set()
    for line in backlog.splitlines():
        match = re.match(r"^- (E-[A-Za-z0-9][\w-]*)\s*\|", line)
        if not match:
            continue
        data = fields(line, ":")
        if "status" not in data or data["status"].startswith("done"):
            continue
        unfinished.add(match[1])
        blockers.update(re.findall(r"blocked\((H-\d+)\)", line))
        blockers.update(
            dep.strip() for dep in data.get("deps", "").split(",")
            if re.fullmatch(r"H-\d+", dep.strip())
        )

    rows = []
    for line in findings.splitlines():
        match = re.match(r"^(H-\d+)\s*\|", line)
        if match:
            rows.append((match[1], fields(line, "=")))
    counts = Counter(number for number, _ in rows)
    for number, data in rows:
        if data.get("status") != "open":
            continue
        blocked_epics = {epic.strip() for epic in data.get("blocks", "").split(",")}
        if number in blockers or blocked_epics & unfinished:
            yield f"{number} source={data.get('source', '')}" if counts[number] > 1 else number


def main():
    state = Path.home() / "Workspace/stamp-cruise-loop/state"
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("findings", nargs="?", type=Path, default=state / "harness-findings.md")
    parser.add_argument("backlog", nargs="?", type=Path, default=state / "backlog.md")
    args = parser.parse_args()
    try:
        findings = args.findings.read_text(encoding="utf-8")
        backlog = args.backlog.read_text(encoding="utf-8")
    except FileNotFoundError as error:
        print(error, file=sys.stderr)
        return 2
    for finding in blocking_findings(findings, backlog):
        print(finding)
    return 0


if __name__ == "__main__":
    sys.exit(main())
