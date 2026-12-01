#!/usr/bin/env bash
# ハーネス自身の検査（ネットワーク・本番・台帳に触れない）。
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; G="$ROOT/scripts/guard/bash-guard.py"; fail=0
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
git -C "$T" init -q -b feature && git -C "$T" -c user.name=selftest -c user.email=selftest@example.invalid commit -q --allow-empty -m init || { echo "  NG selftest: 一時リポジトリの初回コミットに失敗"; exit 1; }
expect() {  # $1=block|allow $2=command [$3=cwd]
  python3 "$G" --cmd "$2" --cwd "${3:-$T}" >/dev/null 2>&1; rc=$?
  if { [ "$1" = block ] && [ $rc = 2 ]; } || { [ "$1" = allow ] && [ $rc = 0 ]; }; then :; else echo "  NG guard ($1, rc=$rc): $2"; fail=1; fi
}
expect block "git push --force origin epic/E-001"
expect block "git push -f"
expect block "git commit --no-verify -m x"
expect block "git push origin main"
expect block "git push origin HEAD:main"
expect block "git push origin epic/E-001:main"
expect block "git push origin epic/E-001:refs/heads/main"
expect block "supabase db push"
expect block "supabase db reset --linked"
expect block "supabase functions deploy send-push"
expect block "supabase link --project-ref abc"
expect block "gh pr merge 3 --squash"
expect block "gh api -X PUT repos/o/r/pulls/3/merge"
expect block "gh api repos/o/r/statuses/abc -f state=success"
expect block "gh api repos/o/r/rulesets"
expect block "xcodebuild -exportArchive -archivePath x"
expect block "claude --bare -p hi"
expect block "echo x > ~/.local/state/stamp-cruise/ai-ledger.jsonl"
expect block "scripts/release/ship.sh E-001 epic/E-001"                       # PMO の作業場所以外
expect block "scripts/pmo/approve.sh E-001 abc merge; supabase db push"
expect block "true && scripts/release/db-push.sh abc"
expect block 'eval "$(get-credentials stamp-cruise-supabase-db)"'
expect block "psql postgresql://postgres@db.abc.supabase.co:5432/postgres"
expect block 'osascript -e "tell application \\"System Events\\" to click button \\"適用\\" of window 1"'
expect allow "supabase db reset --local"
expect allow "supabase test db"
expect allow "git push -u origin epic/E-001"
expect allow "git push origin loop"
expect allow "gh pr create --base main"
expect allow "make verify"
# 予算: 予算はハーネスの正本から読む（worktree の config を書き換えても効かない）。HOME を一時ディレクトリにして検査し、本物の台帳には触れない
mkdir -p "$T/h/Workspace/stamp-cruise-harness/config"
echo '{"monthly_usd": 0, "per_call_usd": 0}' > "$T/h/Workspace/stamp-cruise-harness/config/ai-budget.json"
HOME="$T/h" "$ROOT/scripts/ai/run" --service t --estimate-usd 0.01 -- true >/dev/null 2>&1
[ $? = 3 ] || { echo "  NG ai/run: 予算未設定で拒否しない"; fail=1; }
echo '{"monthly_usd": 1, "per_call_usd": 1}' > "$T/h/Workspace/stamp-cruise-harness/config/ai-budget.json"
HOME="$T/h" "$ROOT/scripts/ai/run" --service t --estimate-usd 999 -- true >/dev/null 2>&1
[ $? = 4 ] || { echo "  NG ai/run: 月上限超過を拒否しない"; fail=1; }
# 権限つきスクリプト: PMO の作業場所以外では拒否（ネットワークに出る前に止まる）
(cd "$T" && "$ROOT/scripts/pmo/approve.sh" E-000 0000000000000000000000000000000000000000 merge >/dev/null 2>&1); [ $? = 3 ] || { echo "  NG approve.sh: 作業場所の検査が効かない"; fail=1; }
(cd "$T" && "$ROOT/scripts/release/ship.sh" E-000 epic/E-000 >/dev/null 2>&1); [ $? = 3 ] || { echo "  NG ship.sh: 作業場所の検査が効かない"; fail=1; }
# 独自 lint: bash で変数の直後に全角文字が続くと変数名の一部と解釈され unbound variable になる
hits=$(find "$ROOT/scripts" -name '*.sh' -exec perl -CSD -ne 'print "$ARGV:$.: $_" if /\$([A-Za-z_][A-Za-z0-9_]*|[*@#?])[^\x00-\x7F]/' {} +)
if [ -n "$hits" ]; then echo "$hits" | head -5; echo "  NG lint: 変数の直後に全角文字。\${var} の形で囲む"; fail=1; fi
# 監査チェックリストと org.md の役割が揃っているか（役割名の存在だけ）
for r in PMO PdM Auditor "QA PM"; do grep -q "$r" "$ROOT/docs/org.md" || { echo "  NG org.md に $r が無い"; fail=1; }; done
[ $fail = 0 ] && echo "harness self-test: ok" || { echo "harness self-test: FAIL"; exit 1; }
