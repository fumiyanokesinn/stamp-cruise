#!/usr/bin/env python3
"""Print in-progress epics whose last recorded push is ready for QA."""

import argparse
from pathlib import Path
import re
import sys


def pending_qa(backlog, epics, refs):
    origins = {}
    for line in refs.splitlines():
        match = re.fullmatch(r"([0-9a-fA-F]{40})\s+refs/heads/epic/(E-[A-Za-z0-9][\w-]*)", line)
        if match:
            origins[match[2]] = match[1]

    candidates, mismatches = [], []
    for line in backlog.splitlines():
        match = re.match(r"^- (E-[A-Za-z0-9][\w-]*)\s*\|", line)
        if not match:
            continue
        fields = {}
        for part in line.split("|")[1:]:
            key, found, value = part.strip().partition(":")
            if found:
                fields[key.strip()] = value.strip()
        if not fields.get("status", "").startswith("in_progress"):
            continue
        epic = match[1]
        try:
            progress = (epics / f"{epic}.progress.md").read_text(encoding="utf-8")
        except FileNotFoundError:
            continue
        push = re.compile(r"push: epic/" + re.escape(epic) + r"(?=\s|$)")
        recorded = None
        for row in reversed(progress.splitlines()):
            marker = push.search(row)
            if marker:
                sha = re.match(r"\s+(?:HEAD\s+|=\s*)([0-9a-fA-F]{7,40})\b", row[marker.end():])
                recorded = sha[1] if sha else None
                break
        if recorded is None:
            continue
        origin = origins.get(epic)
        if origin is not None and origin.startswith(recorded):
            candidates.append(f"{epic} {recorded}")
        else:
            mismatches.append(f"mismatch {epic} recorded={recorded} origin={origin or 'none'}")
    return candidates + mismatches


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("backlog", type=Path)
    parser.add_argument("epics_dir", type=Path)
    parser.add_argument("remote_refs_file", help="git ls-remote output file, or - for stdin")
    args = parser.parse_args()
    try:
        backlog = args.backlog.read_text(encoding="utf-8")
        # Check the directory even when no backlog row needs a progress file.
        list(args.epics_dir.iterdir())
        refs = (sys.stdin.read() if args.remote_refs_file == "-"
                else Path(args.remote_refs_file).read_text(encoding="utf-8"))
        rows = pending_qa(backlog, args.epics_dir, refs)
    except (OSError, UnicodeError) as error:
        print(error, file=sys.stderr)
        return 2
    for row in rows:
        print(row)
    return 0


if __name__ == "__main__":
    sys.exit(main())
