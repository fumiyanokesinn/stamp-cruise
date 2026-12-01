#!/usr/bin/env bash
# ハーネスの正本（~/Workspace/stamp-cruise-harness、origin/main を detach で追従・読み取り専用）を最新にし、版を出力する。
# 誰が実行してもよい（ローカルの作業ツリーを origin/main に合わせるだけ）。
set -euo pipefail
H="$HOME/Workspace/stamp-cruise-harness"
[ -d "$H/.git" ] || [ -f "$H/.git" ] || git -C "$HOME/Workspace/stamp-cruise" worktree add -q --detach "$H" origin/main
git -C "$H" fetch -q origin main
git -C "$H" checkout -q --detach --force origin/main
git -C "$H" log -1 --format=%h origin/main -- AGENTS.md CLAUDE.md docs/org.md .claude harness scripts Makefile config
