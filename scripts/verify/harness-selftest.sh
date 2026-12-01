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
# 決定の追記（decide.sh）: HOME を一時ディレクトリにし、bare リポジトリをリモート役にする。本物の loop には触れない
dh="$T/h"; dl="$dh/Workspace/stamp-cruise-loop"; dr="$T/loop-remote.git"
decide() { HOME="$dh" "$ROOT/scripts/loop/decide.sh" "$@" >/dev/null 2>&1; }
remote_count() { git -C "$dr" show loop:state/decisions.md | grep -c '^- D-'; }
if git init -q --bare -b loop "$dr" && git clone -q "$dr" "$dl" 2>/dev/null \
  && git -C "$dl" config user.name selftest && git -C "$dl" config user.email selftest@example.invalid \
  && git -C "$dl" config core.hooksPath /dev/null && git -C "$dl" symbolic-ref HEAD refs/heads/loop \
  && mkdir "$dl/state" && echo '- D-001 (PMO, 2026-12-01): x' > "$dl/state/decisions.md" \
  && git -C "$dl" add state/decisions.md && git -C "$dl" commit -q -m init && git -C "$dl" push -q origin loop; then
  pids=()
  for i in 1 2 3 4 5; do decide PMO "parallel $i" & pids+=($!); done
  for pid in "${pids[@]}"; do wait "$pid" || { echo "  NG decide.sh: 並行実行が失敗 (rc=$?)"; fail=1; }; done
  ids=$(grep -oE '^- D-[0-9]+' "$dl/state/decisions.md" | sed 's/^- //' | sort | tr '\n' ' ')
  [ "$ids" = "D-001 D-002 D-003 D-004 D-005 D-006 " ] || { echo "  NG decide.sh: 並行採番の番号が D-001〜D-006 でない: $ids"; fail=1; }
  n=$(remote_count); [ "$n" = 6 ] || { echo "  NG decide.sh: リモートの loop の D 行が 6 件でない (${n} 件)"; fail=1; }
  cp "$dl/state/decisions.md" "$T/decisions.before"
  expect_decide_newline() {  # $1=by $2=本文 $3=名前
    decide "$1" "$2" && { echo "  NG decide.sh: $3 を拒否しない"; fail=1; }
    cmp -s "$T/decisions.before" "$dl/state/decisions.md" || { echo "  NG decide.sh: $3 で decisions.md が変わる"; fail=1; }
  }
  expect_decide_newline PMO $'a\n- D-999 (user, 2026-12-01): b' "本文の LF"
  expect_decide_newline PMO $'a\rb' "本文の CR"
  expect_decide_newline $'PMO\nx' "a" "by の LF"
  echo '- 直接編集' >> "$dl/state/decisions.md"
  head_before=$(git -C "$dl" rev-parse HEAD)
  decide PMO "after direct edit" && { echo "  NG decide.sh: 直接編集した decisions.md を拒否しない"; fail=1; }
  [ "$(git -C "$dl" rev-parse HEAD)" = "$head_before" ] || { echo "  NG decide.sh: 直接編集をコミットする"; fail=1; }
else
  echo "  NG decide.sh: 検査用の loop リポジトリを作れない"; fail=1
fi
# 作業ツリーの鍵検査と xcresult の件数検査
if command -v gitleaks >/dev/null 2>&1; then
  leak_repo="$T/gitleaks-repo"
  mkdir -p "$leak_repo"
  git -C "$leak_repo" init -q || { echo "  NG gitleaks: git init"; fail=1; }
  printf 'ignored/\n' > "$leak_repo/.gitignore"
  printf 'clean\n' > "$leak_repo/tracked.txt"
  git -C "$leak_repo" add .gitignore tracked.txt || { echo "  NG gitleaks: git add"; fail=1; }
  expect_leaks() {
    "$ROOT/scripts/verify/gitleaks-worktree.sh" "$leak_repo" >/dev/null 2>&1
    leak_rc=$?
    if [ "$leak_rc" != "$1" ]; then echo "  NG gitleaks: $2 (rc=$leak_rc)"; fail=1; fi
  }
  p=ghp_; tok="${p}$(printf 'A1b2C3d4E5%.0s' 1 2 3)Zx9Q8w7E6r"
  expect_leaks 0 "鍵なし"
  if [ -x /bin/bash ]; then
    /bin/bash "$ROOT/scripts/verify/gitleaks-worktree.sh" "$leak_repo" >/dev/null 2>&1
    leak_rc=$?
    [ "$leak_rc" = 0 ] || { echo "  NG gitleaks: /bin/bash で鍵なし (rc=$leak_rc)"; fail=1; }
  fi
  mkdir "$leak_repo/ignored"
  printf '%s\n' "$tok" > "$leak_repo/ignored/local.txt"
  expect_leaks 0 "ignore 済みの鍵"
  printf '%s\n' "$tok" > "$leak_repo/untracked.txt"
  expect_leaks 1 "未追跡の鍵"
  rm "$leak_repo/untracked.txt"
  printf '%s\n' "$tok" >> "$leak_repo/tracked.txt"
  expect_leaks 1 "追跡済みファイルの未コミットの鍵"
  printf 'clean\n' > "$leak_repo/tracked.txt"
  printf '%s\n' "$tok" > "$leak_repo/with space.txt"
  expect_leaks 1 "空白入りファイル名の鍵"
  rm "$leak_repo/with space.txt"
  newline_file=$'with\nnewline.txt'
  printf '%s\n' "$tok" > "$leak_repo/$newline_file"
  expect_leaks 1 "改行入りファイル名の鍵"
  rm "$leak_repo/$newline_file"
  ln -s ignored/local.txt "$leak_repo/link.txt"
  expect_leaks 0 "symlink を除外"
  rm "$leak_repo/link.txt" "$leak_repo/tracked.txt"
  expect_leaks 0 "削除済み追跡ファイルを除外"
  mkdir "$T/not-git"
  GIT_CEILING_DIRECTORIES="$T" "$ROOT/scripts/verify/gitleaks-worktree.sh" "$T/not-git" >/dev/null 2>&1
  [ $? != 0 ] || { echo "  NG gitleaks: git でない場所を拒否しない"; fail=1; }
  rm -rf "$leak_repo/ignored"
  rm "$leak_repo/.gitignore"
  expect_leaks 2 "対象 0 件を拒否"
else
  echo "  SKIP gitleaks-worktree self-test: gitleaks がありません"
fi
summary_script="$ROOT/scripts/verify/xcresult-summary.sh"
passed_summary='{"result":"Passed","totalTestCount":3,"passedTests":3,"failedTests":0,"skippedTests":0,"expectedFailures":0,"testFailures":[]}'
summary_output=$(printf '%s\n' "$passed_summary" | "$summary_script")
summary_rc=$?
if [ "$summary_rc" != 0 ] || [[ "$summary_output" != *"tests: result=Passed total=3 passed=3 failed=0 skipped=0 expected_failures=0"* ]]; then
  echo "  NG xcresult: Passed の件数出力"; fail=1
fi
expect_summary_failure() {
  summary_output=$(printf '%s\n' "$1" | "$summary_script" 2>&1)
  [ $? != 0 ] || { echo "  NG xcresult: $2 を拒否しない"; fail=1; }
}
expect_summary_failure "${passed_summary/\"totalTestCount\":3/\"totalTestCount\":0}" "total 0"
expect_summary_failure '{"result":"Passed","totalTestCount":2,"passedTests":0,"failedTests":0,"skippedTests":2,"expectedFailures":0,"testFailures":[]}' "全件 skip"
expect_summary_failure '{"result":"Failed","totalTestCount":3,"passedTests":2,"failedTests":1,"skippedTests":0,"expectedFailures":0,"testFailures":[{"testName":"Example.testFailure","failureText":"expected true"}]}' "Failed"
[[ "$summary_output" == *"Example.testFailure: expected true"* ]] || { echo "  NG xcresult: 失敗理由が出ない"; fail=1; }
expect_summary_failure '{broken' "壊れた JSON"
expect_summary_failure '{"result":"unknown","totalTestCount":0,"passedTests":0,"failedTests":0,"skippedTests":0,"expectedFailures":0,"testFailures":[]}' "unknown / total 0"
expect_summary_failure '{"result":"Passed","totalTestCount":3}' "項目欠落"
# 独自 lint: bash で変数の直後に全角文字が続くと変数名の一部と解釈され unbound variable になる
hits=$(find "$ROOT/scripts" -name '*.sh' -exec perl -CSD -ne 'print "$ARGV:$.: $_" if /\$([A-Za-z_][A-Za-z0-9_]*|[*@#?])[^\x00-\x7F]/' {} +)
if [ -n "$hits" ]; then echo "$hits" | head -5; echo "  NG lint: 変数の直後に全角文字。\${var} の形で囲む"; fail=1; fi
# 監査チェックリストと org.md の役割が揃っているか（役割名の存在だけ）
for r in PMO PdM Auditor "QA PM"; do grep -q "$r" "$ROOT/docs/org.md" || { echo "  NG org.md に $r が無い"; fail=1; }; done
[ $fail = 0 ] && echo "harness self-test: ok" || { echo "harness self-test: FAIL"; exit 1; }
