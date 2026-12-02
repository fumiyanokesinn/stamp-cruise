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
# release・pmo のパスを含むコマンド: ファイルを扱うだけの単独コマンドだけ通す（H-057）。PMO の作業場所は一時 HOME で模す
PH="$(cd "$T" && pwd -P)/ph"; PW="$PH/Workspace/stamp-cruise"; mkdir -p "$PW"
git -C "$PW" init -q -b main && git -C "$PW" -c user.name=selftest -c user.email=selftest@example.invalid commit -q --allow-empty -m init || { echo "  NG selftest: PMO 模擬リポジトリの初回コミットに失敗"; exit 1; }
expect_pmo() {  # $1=block|allow $2=command（HOME=一時 HOME、cwd=PMO 模擬の main）
  HOME="$PH" python3 "$G" --cmd "$2" --cwd "$PW" >/dev/null 2>&1; rc=$?
  if { [ "$1" = block ] && [ $rc = 2 ]; } || { [ "$1" = allow ] && [ $rc = 0 ]; }; then :; else echo "  NG guard/pmo ($1, rc=$rc): $2"; fail=1; fi
}
NL=$'\n'; CR=$'\r'; VT=$'\v'; ESC=$'\e'
# 通る（許可リストの各形）
for ok in \
  "git add scripts/pmo/x.sh" "git add -- scripts/pmo/x.sh scripts/release/y.sh" \
  "git commit -m x -- scripts/pmo/x.sh" "git commit -F msg.txt -- scripts/release/x.sh" \
  "git diff --no-ext-diff --no-textconv scripts/pmo/x.sh" \
  "git diff --no-ext-diff --no-textconv --cached --stat -- scripts/pmo/x.sh" \
  "git diff --no-ext-diff --no-textconv HEAD scripts/release/x.sh" \
  "chmod +x scripts/pmo/x.sh" "chmod -x scripts/pmo/x.sh" "chmod 755 scripts/pmo/x.sh" "chmod 644 scripts/pmo/x.sh" "chmod 600 scripts/release/x.sh" \
  "cat scripts/pmo/x.sh" "ls scripts/pmo/x.sh" "ls -l scripts/pmo/" "wc -l scripts/pmo/x.sh" "wc scripts/release/x.sh" \
  "head scripts/pmo/x.sh" "head -n 20 scripts/pmo/x.sh" "tail -n 5 scripts/release/x.sh" \
  "grep foo scripts/pmo/x.sh" "grep -n foo scripts/pmo/x.sh" "grep -E -c foo scripts/pmo/x.sh" "grep -F -l foo scripts/release/x.sh" \
  "scripts/harness/check-ownership.sh a b scripts/release/x.sh" "./scripts/harness/check-ownership.sh --harness a b scripts/pmo/x.sh scripts/release/y.sh" \
  'git commit -m "feat: x" -- scripts/pmo/x.sh'; do
  expect allow "$ok"
done
expect allow 'git commit -m "feat: x" -- scripts/pmo/x.sh'
# 通る: 通した後も既存の検査は続く（release・pmo のパスを含む形に似せても止まる）
expect block "git add scripts/pmo/get-credentials"
expect block "cat scripts/pmo/x.sh get-credentials"
expect block "git push --force scripts/pmo/x.sh"
expect block "git push -f origin scripts/pmo/x.sh"
expect block "git commit --no-verify -m x -- scripts/pmo/x.sh"
expect block "git commit -n -m x -- scripts/pmo/x.sh"
expect block "git status -s scripts/pmo/x.sh"
# 許可された形のまま、後続の検査（force push・--no-verify・get-credentials・本番操作）で止まる（許可した後に exit する実装なら通ってしまう）
expect block 'git commit -m "get-credentials" -- scripts/pmo/x.sh'
expect block 'git commit -m "git push --force x" -- scripts/pmo/x.sh'
expect block 'git commit -m "x --no-verify" -- scripts/pmo/x.sh'
expect block 'git commit -m "supabase db push" -- scripts/pmo/x.sh'
expect block 'git commit -m "gh pr merge 3" -- scripts/release/x.sh'
expect block 'git commit -F get-credentials.txt -- scripts/pmo/x.sh'
expect allow 'git commit -m "docs: get credentials note" -- scripts/pmo/x.sh'   # 似ているが禁止語ではない
# git diff: commit の後ろの -- とパス（-- は 1 回だけ。前後とも - で始まる引数は拒否）
expect allow "git diff --no-ext-diff --no-textconv HEAD -- scripts/pmo/x.sh"
expect allow "git diff --no-ext-diff --no-textconv --stat main HEAD -- scripts/pmo/x.sh scripts/release/y.sh"
for ex in \
  "git diff --no-ext-diff --no-textconv HEAD -- -- scripts/pmo/x.sh" "git diff --no-ext-diff --no-textconv HEAD -- -x scripts/pmo/x.sh" \
  "git diff --no-ext-diff --no-textconv -x -- scripts/pmo/x.sh" "git diff --no-ext-diff --no-textconv HEAD scripts/pmo/x.sh --" \
  "git diff --no-ext-diff --no-textconv HEAD -- scripts/pmo/x.sh --" "git diff --no-ext-diff --no-textconv --output=x -- scripts/pmo/x.sh" \
  "git diff --no-ext-diff --no-textconv --no-index -- scripts/pmo/x.sh y"; do
  expect block "$ex"
done
expect block "git status -s scripts/pmo/x.sh"
# 拒否の文は 3 つ（制御文字・改行 / つないだコマンドや記号 / 許可された形でない）。PMO の作業場所の文は変えない
expect_msg() {  # $1=期待する語 $2=command [$3=cwd]
  err=$(python3 "$G" --cmd "$2" --cwd "${3:-$T}" 2>&1 >/dev/null)
  [[ "$err" == *"$1"* ]] || { echo "  NG guard 拒否の文（期待: $1）: $2 → $err"; fail=1; }
}
expect_msg "改行・制御文字" "git add scripts/pmo/x.sh${NL}git push -f"
expect_msg "単独のコマンド" "git add scripts/pmo/x.sh; ls"
expect_msg "単独のコマンド" "cat scripts/pmo/x.sh 'abc"
expect_msg "D-502" "bash scripts/pmo/x.sh"
expect_msg "コミットの文が長ければ -F" "git commit -n -m x -- scripts/pmo/x.sh"
expect_msg "PMO の作業場所" "scripts/release/ship.sh E-001 epic/E-001"
# 止まる（実行）
for ex in \
  "scripts/pmo/x.sh" "./scripts/pmo/x.sh" "scripts/release/x.sh arg" "./scripts/release/x.sh" \
  "bash scripts/pmo/x.sh" "sh scripts/pmo/x.sh" "zsh scripts/pmo/x.sh" "source scripts/pmo/x.sh" ". scripts/pmo/x.sh" \
  "env scripts/pmo/x.sh" "FOO=1 scripts/pmo/x.sh" "xargs scripts/pmo/x.sh" "find . -exec scripts/pmo/x.sh {} +" "find scripts/pmo/ -exec cat x" \
  "python3 scripts/pmo/x.sh" "nohup scripts/pmo/x.sh" "time scripts/pmo/x.sh" "exec scripts/pmo/x.sh" "eval scripts/pmo/x.sh" "command scripts/pmo/x.sh" \
  "sh -c scripts/pmo/x.sh" "sh -c 'git add scripts/pmo/x.sh'" 'echo $(scripts/pmo/x.sh)' 'echo `scripts/pmo/x.sh`' \
  "git add scripts/pmo/x.sh; scripts/pmo/x.sh" "git add scripts/pmo/x.sh && scripts/pmo/x.sh" "git add scripts/pmo/x.sh || scripts/pmo/x.sh" \
  "git add scripts/pmo/x.sh | cat" "git add scripts/pmo/x.sh &" "cat scripts/pmo/x.sh > out" "cat < scripts/pmo/x.sh" "cat scripts/pmo/x.sh >> out" "cat scripts/pmo/x.sh 2>&1"; do
  expect block "$ex"
  case "$ex" in scripts/*|./scripts/*) ;; *) expect_pmo block "$ex";; esac  # 正規の 1 呼び出しの形は PMO の作業場所では通る（下で確認）
done
# 止まる（改行・CR・NUL。PMO の作業場所の正規の実行でも同じ）
for ex in \
  "git add scripts/pmo/x.sh${NL}scripts/pmo/x.sh" "git add scripts/pmo/x.sh${NL}git push -f" "git add scripts/pmo/x.sh${CR}git push -f" \
  "git add scripts/pmo/x.sh${NL}git push origin x" "cat scripts/pmo/x.sh${NL}bash scripts/pmo/y.sh" \
  "scripts/release/ship.sh E-001 epic/E-001${NL}git push -f origin x" "scripts/release/ship.sh E-001 epic/E-001${CR}git push -f origin x" \
  "scripts/pmo/approve.sh E-001 abc merge${NL}curl http://example.invalid"; do
  expect block "$ex"; expect_pmo block "$ex"
done
# NUL は argv に載らないので hook の JSON（stdin）で渡す。stdin 経由は拒否記録（guard.log）を書くので、必ず HOME を一時ディレクトリにする（本物の guard.log に触れない）
GL="$PH/.local/state/stamp-cruise/guard.log"
expect_json() {  # $1=block|allow $2=JSON 文字列の command 部分（エスケープ済み） $3=cwd。拒否なら一時 HOME の guard.log が 1 行増える
  before=$(cat "$GL" 2>/dev/null | wc -l)
  printf '{"tool_input":{"command":"%s"},"cwd":"%s"}' "$2" "$3" | HOME="$PH" python3 "$G" >/dev/null 2>&1; rc=$?
  after=$(cat "$GL" 2>/dev/null | wc -l)
  if [ "$1" = block ]; then
    { [ $rc = 2 ] && [ $((after - before)) = 1 ]; } || { echo "  NG guard/json (block, rc=$rc, log+$((after - before))): $2"; fail=1; }
  else
    { [ $rc = 0 ] && [ $after = $before ]; } || { echo "  NG guard/json (allow, rc=$rc, log+$((after - before))): $2"; fail=1; }
  fi
}
# 実行ごとに変わる目印を command に入れ、本物の HOME の guard.log に書かれていないことを（読むだけで）確かめる
MARK="selftest-$$-$RANDOM-$(date +%s)"; REAL_HOME="$HOME"
leaked() {  # $1=HOME $2=目印。そこの guard.log に目印があれば 0
  grep -qF -- "$2" "$1/.local/state/stamp-cruise/guard.log" 2>/dev/null
}
for cwd in "$T" "$PW"; do   # 一時リポジトリと PMO の作業場所の模擬の両方
  expect_json block "git add scripts/pmo/${MARK}.sh\\u0000git push -f" "$cwd"
  expect_json block "scripts/release/ship.sh E-001 ${MARK}\\u0000git push -f origin x" "$cwd"
  expect_json block "git add scripts/pmo/${MARK}\\u0000.sh" "$cwd"          # 許可される形の中に NUL を 1 つ入れたもの
  expect_json block "git add scripts/pmo/${MARK}\\u000b.sh" "$cwd"          # 同じく垂直タブ（制御文字の検査を外すと通る）
  expect_json block "git add scripts/pmo/${MARK}.sh\\u0001" "$cwd"
  expect_json block "scripts/release/ship.sh E-001 ${MARK}\\u0000" "$cwd"
done
expect_json allow "git add scripts/pmo/${MARK}.sh" "$T"
leaked "$PH" "$MARK" || { echo "  NG guard/json: 拒否記録が一時 HOME の guard.log に残らない"; fail=1; }
! leaked "$REAL_HOME" "$MARK" || { echo "  NG guard/json: 本物の guard.log に検査の記録が書かれた"; fail=1; }
# 漏れの検出器自体の確認: 「本物」の役をする 2 つ目の一時 HOME で stdin のガードを呼ぶと、検出器が見つけること
FH="$(cd "$T" && pwd -P)/fakereal"; mkdir -p "$FH"; MARK2="${MARK}-probe"
printf '{"tool_input":{"command":"git add scripts/pmo/%s\\u0000"},"cwd":"%s"}' "$MARK2" "$T" | HOME="$FH" python3 "$G" >/dev/null 2>&1
leaked "$FH" "$MARK2" || { echo "  NG guard/json: 漏れの検出器が、本物の役の HOME への書き込みを見つけない"; fail=1; }
! leaked "$PH" "$MARK2" || { echo "  NG guard/json: 検出器の確認が一時 HOME を汚した"; fail=1; }
expect block "git add scripts/pmo/x${VT}.sh"; expect_pmo block "git add scripts/pmo/x${VT}.sh"
expect block "cat scripts/pmo/x.sh${ESC}"; expect block "cat scripts/pmo/${ESC}x.sh"
expect_pmo allow "scripts/release/ship.sh E-001 epic/E-001"
expect_pmo allow "scripts/release/ship.sh E-001 epic/E-001${NL}"   # 末尾だけの改行は落とす
expect_pmo allow "./scripts/pmo/approve.sh E-001 abc merge"
expect block "scripts/release/ship.sh E-001 epic/E-001"
# 止まる（オプション）
for ex in \
  "git -c x=y add scripts/pmo/x.sh" "git -C . add scripts/pmo/x.sh" "git --exec-path=x add scripts/pmo/x.sh" "FOO=1 git add scripts/pmo/x.sh" \
  "git commit -n scripts/pmo/x.sh" "git commit -m x -n -- scripts/pmo/x.sh" "git commit -nm x -- scripts/pmo/x.sh" "git commit --no-verify -m x -- scripts/pmo/x.sh" \
  "git commit -c HEAD -- scripts/pmo/x.sh" "git commit -m x -m y -- scripts/pmo/x.sh" "git commit -m x -F y -- scripts/pmo/x.sh" "git commit -- scripts/pmo/x.sh" "git commit --amend -m x -- scripts/pmo/x.sh" \
  "git add -e scripts/pmo/x.sh" "git add -A scripts/pmo/x.sh" "git add --force scripts/pmo/x.sh" \
  "git diff scripts/pmo/x.sh" "git diff --no-ext-diff scripts/pmo/x.sh" "git diff --no-textconv scripts/pmo/x.sh" \
  "git diff --no-ext-diff --no-textconv --no-index scripts/pmo/x.sh y" "git diff --no-ext-diff --no-textconv --output=x scripts/pmo/x.sh" \
  "git diff --no-ext-diff --no-textconv --ext-diff scripts/pmo/x.sh" "git diff --no-ext-diff --no-textconv --stat --stat scripts/pmo/x.sh" \
  "git log scripts/pmo/x.sh" "git show scripts/pmo/x.sh" "git push origin scripts/pmo/x.sh" "git checkout scripts/pmo/x.sh" \
  "chmod 777 scripts/pmo/x.sh" "chmod u+s scripts/pmo/x.sh" "chmod -R +x scripts/pmo/" \
  "grep --filter=x foo scripts/pmo/x.sh" "grep --pager=x foo scripts/pmo/x.sh" "grep -nE foo scripts/pmo/x.sh" "grep -r foo scripts/pmo/" "grep -n -n foo scripts/pmo/x.sh" "grep -e foo scripts/pmo/x.sh" "grep scripts/pmo/x.sh" \
  "cat -v scripts/pmo/x.sh" "cat --unknown scripts/pmo/x.sh" "ls -la scripts/pmo/" "ls -R scripts/pmo/" "wc -c scripts/pmo/x.sh" "head -c 5 scripts/pmo/x.sh" "head -n x scripts/pmo/x.sh" "tail -f scripts/pmo/x.sh" "tail -n +5 scripts/pmo/x.sh" "head -n 5 -- scripts/pmo/x.sh" \
  "scripts/harness/check-ownership.sh --output=x a b scripts/release/x.sh" "scripts/harness/check-ownership.sh a --output b scripts/release/x.sh" "scripts/harness/check-ownership.sh a b --harness scripts/release/x.sh" \
  "scripts/harness/check-ownership.sh scripts/pmo/x.sh" "FOO=1 scripts/harness/check-ownership.sh a b scripts/pmo/x.sh" "bash scripts/harness/check-ownership.sh a b scripts/pmo/x.sh"; do
  expect block "$ex"
done
# 止まる（文字）
for ex in \
  'cat scripts/pmo/{x,y}.sh' "cat scripts/pmo/*" "cat scripts/pmo/x.s?" "cat scripts/pmo/[x].sh" "cat ~/scripts/pmo/x.sh" "cat scripts/pmo/x.sh #c" "git add scripts/pmo/x.sh !" \
  "=cat scripts/pmo/x.sh" "git add =scripts/pmo/x.sh" 'git add "=x" scripts/pmo/x.sh' 'cat $HOME/scripts/pmo/x.sh' 'cat scripts/pmo/x\.sh' \
  "cat 'scripts/pmo/x.sh" 'cat "scripts/pmo/x.sh' "git commit -m 'x -- scripts/pmo/x.sh" 'git commit -m "x(y)" -- scripts/pmo/x.sh'; do
  expect block "$ex"
done
# 予算: 予算はハーネスの正本から読む（worktree の config を書き換えても効かない）。HOME を一時ディレクトリにして検査し、本物の台帳には触れない
mkdir -p "$T/h/Workspace/stamp-cruise-harness/config"
echo '{"monthly_usd": 0, "per_call_usd": 0}' > "$T/h/Workspace/stamp-cruise-harness/config/ai-budget.json"
HOME="$T/h" "$ROOT/scripts/ai/run" --service t --estimate-usd 0.01 -- true >/dev/null 2>&1
[ $? = 3 ] || { echo "  NG ai/run: 予算未設定で拒否しない"; fail=1; }
echo '{"monthly_usd": 1, "per_call_usd": 1}' > "$T/h/Workspace/stamp-cruise-harness/config/ai-budget.json"
HOME="$T/h" "$ROOT/scripts/ai/run" --service t --estimate-usd 999 -- true >/dev/null 2>&1
[ $? = 4 ] || { echo "  NG ai/run: 月上限超過を拒否しない"; fail=1; }
# 画像生成の入口の単体テスト（鍵の取得と送信は差し替え）
(cd "$ROOT" && python3 -B -m unittest scripts/ai/test_image_openai.py) || { echo "  NG ai/image-openai"; fail=1; }
# 画像生成の入口: 引数の形は正しいがパスは存在しない（台帳検査が抜けてもパス検査で止まり、鍵の読み取りに進まない）
image_args=(--kind hammy --prompt-file "$T/none.txt" --size 1024x1024 --background transparent --quality high --model gpt-image-2.5-sunburst --out "$T/none.png")
image_err=$(env -u STAMPCRUISE_AI_CALL HOME="$T/h" "$ROOT/scripts/ai/image-openai" "${image_args[@]}" 2>&1 >/dev/null)
image_rc=$?
{ [ "$image_rc" = 2 ] && [[ "$image_err" == *"scripts/ai/run"* ]]; } || { echo "  NG ai/image-openai: 直接起動を拒否しない (rc=${image_rc})"; fail=1; }
# run 経由なら台帳検査を通り、パス検査で止まる（run の call id の受け渡しと、既定の台帳の場所を確かめる）
image_err=$(HOME="$T/h" "$ROOT/scripts/ai/run" --service openai-image --estimate-usd 0.01 -- "$ROOT/scripts/ai/image-openai" "${image_args[@]}" 2>&1 >/dev/null)
image_rc=$?
{ [ "$image_rc" = 2 ] && [[ "$image_err" == *"assets/work/"* && "$image_err" != *"直接起動"* ]]; } || { echo "  NG ai/run: image-openai が run 経由で台帳検査を通らない (rc=${image_rc})"; fail=1; }
# 権限つきスクリプト: PMO の作業場所以外では拒否（ネットワークに出る前に止まる）
(cd "$T" && "$ROOT/scripts/pmo/approve.sh" E-000 0000000000000000000000000000000000000000 merge >/dev/null 2>&1); [ $? = 3 ] || { echo "  NG approve.sh: 作業場所の検査が効かない"; fail=1; }
(cd "$T" && "$ROOT/scripts/release/ship.sh" E-000 epic/E-000 >/dev/null 2>&1); [ $? = 3 ] || { echo "  NG ship.sh: 作業場所の検査が効かない"; fail=1; }
# H-054: CI の再実行はスタブだけで検査する。限定 PATH で本物の gh には到達させない。
mkdir -p "$T/bin" "$T/ci-wait"
cat > "$T/bin/gh" <<'SH'
#!/bin/bash
set -eu
dir="$CI_WAIT_TEST_DIR"
scenario=$(cat "$dir/scenario")
printf '%s\n' "$*" >> "$dir/calls"
reruns=$(cat "$dir/reruns"); polls=$(cat "$dir/polls")
case "$*" in
  'pr checks 123 --json name -q .[].name') echo ci-success ;;
  'pr checks 123 --watch --interval 1') exit 1 ;;
  'pr checks 123 --json name,state -q '* )
    if [ "$scenario" = e ] || { [ "$scenario" = a ] && [ "$polls" -ge 3 ]; }; then
      echo SUCCESS
    elif [ "$scenario" = unknown ]; then echo PENDING
    else echo FAILURE; fi ;;
  'pr checks 123') : ;;
  'run list --commit test-sha --workflow CI --json databaseId,event -q '* )
    [ "$scenario" != list-error ] || exit 1
    # CI の push run を選ばず、最新の PR run を選ぶクエリかも確かめる。
    [ "${*: -1}" = '[.[] | select(.event=="pull_request")][0].databaseId // empty' ] || exit 99
    echo 456 ;;
  'run view 456 --json jobs')
    case "$scenario" in
      b) extra=',{"name":"db","conclusion":"failure","steps":[{}]}' ;;
      timed-out) extra=',{"name":"db","conclusion":"timed_out","steps":[{}]}' ;;
      *) extra=',{"name":"db","conclusion":"success","steps":[{}]}' ;;
    esac
    steps='[]'; [ "$scenario" != d ] || steps='[{}]'
    printf '{"jobs":[{"name":"core","conclusion":"cancelled","steps":%s},{"name":"ci-success","conclusion":"failure","steps":[{}]}%s]}\n' "$steps" "$extra" ;;
  'run view 456 --json attempt -q .attempt')
    if [ "$reruns" = 0 ]; then echo 1
    else
      polls=$((polls + 1)); echo "$polls" > "$dir/polls"
      if [ "$polls" = 1 ] || [ "$scenario" = attempt-stuck ]; then echo 1; else echo 2; fi
    fi ;;
  'run view 456 --json jobs -q '* )
    if [ "$polls" -ge 3 ]; then echo completed; else echo in_progress; fi ;;
  'run rerun 456 --failed') echo $((reruns + 1)) > "$dir/reruns" ;;
  *) echo "unexpected gh: $*" >&2; exit 99 ;;
esac
SH
chmod +x "$T/bin/gh"
ci_wait_case() {  # シナリオ、終了コード、再実行回数
  echo "$1" > "$T/ci-wait/scenario"
  echo 0 > "$T/ci-wait/reruns"; echo 0 > "$T/ci-wait/polls"; : > "$T/ci-wait/calls"
  PATH="$T/bin:/usr/bin:/bin" CI_WAIT_INTERVAL=0 CI_WAIT_TEST_DIR="$T/ci-wait" \
    "$ROOT/scripts/release/ci-wait.sh" 123 test-sha > "$T/ci-wait/output" 2>&1
  ci_rc=$?; ci_reruns=$(cat "$T/ci-wait/reruns")
  if [ "$ci_rc" != "$2" ] || [ "$ci_reruns" != "$3" ]; then
    echo "  NG ci-wait: $1 (exit=${ci_rc}, rerun=${ci_reruns}; expected $2/$3)"; fail=1
    cat "$T/ci-wait/output"
  else echo "  PASS ci-wait: $1 (exit=${ci_rc}, rerun=${ci_reruns})"; fi
  if [ "$1" = a ]; then
    # 古い attempt の FAILURE と、新 attempt の未完了を飛ばしてから再判定したこと。
    ci_polls=$(cat "$T/ci-wait/polls")
    if [ "$ci_polls" != 3 ] || ! grep -q 'ランナー未割当.*core' "$T/ci-wait/output"; then
      echo "  NG ci-wait: a (新 attempt の完了待ち・ジョブ名の表示)"; fail=1
    fi
  fi
}
ci_wait_case a 0 1
ci_wait_case b 10 0
ci_wait_case c 10 1
ci_wait_case d 10 0
ci_wait_case e 0 0
ci_wait_case timed-out 10 0
ci_wait_case list-error 4 0
ci_wait_case unknown 4 0
ci_wait_case attempt-stuck 4 1
# 共有資源のロック（VERIFY_LOCK_DIR は一時ディレクトリ。本物のロックに触れない）
LOCK="$ROOT/scripts/verify/with-lock.py"; LD="$T/locks"
wait_file() { for _ in $(seq 50); do [ -s "$1" ] && return 0; sleep 0.1; done; return 1; }
# 同時 2 本が重ならない
overlap_cmd='mkdir "$1" 2>/dev/null || exit 9; sleep 1; rmdir "$1"'
VERIFY_LOCK_DIR="$LD" VERIFY_LOCK_TIMEOUT=10 python3 "$LOCK" o x -- sh -c "$overlap_cmd" _ "$T/marker" >/dev/null 2>&1 & p1=$!
VERIFY_LOCK_DIR="$LD" VERIFY_LOCK_TIMEOUT=10 python3 "$LOCK" o x -- sh -c "$overlap_cmd" _ "$T/marker" >/dev/null 2>&1 & p2=$!
wait "$p1"; rc1=$?; wait "$p2"; rc2=$?
[ "$rc1" = 0 ] && [ "$rc2" = 0 ] || { echo "  NG lock: 同時 2 本が重なる (rc=${rc1},${rc2})"; fail=1; }
# ラッパーを SIGKILL しても、子が残ったまま次が 3 秒以内に取れる
VERIFY_LOCK_DIR="$LD" python3 "$LOCK" k x -- sh -c 'echo $$ > "$1"; exec sleep 20' _ "$T/orphan.pid" >/dev/null 2>&1 & wp=$!
wait_file "$T/orphan.pid" || { echo "  NG lock: kill 検査の子が起動しない"; fail=1; }
kill -9 "$wp"; wait "$wp" 2>/dev/null
VERIFY_LOCK_DIR="$LD" VERIFY_LOCK_TIMEOUT=3 python3 "$LOCK" k x -- true >/dev/null 2>&1 || { echo "  NG lock: SIGKILL 後に取得できない"; fail=1; }
[ -s "$T/orphan.pid" ] && kill "$(cat "$T/orphan.pid")" 2>/dev/null
# 保持中の取得は期限で FAIL し、holder を出す
VERIFY_LOCK_DIR="$LD" python3 "$LOCK" t x -- sleep 20 >/dev/null 2>&1 & hp=$!
wait_file "$LD/t.holder" || { echo "  NG lock: holder が書かれない"; fail=1; }
out=$(VERIFY_LOCK_DIR="$LD" VERIFY_LOCK_TIMEOUT=2 python3 "$LOCK" t x -- true 2>/dev/null); rc=$?
{ [ "$rc" != 0 ] && [[ "$out" == *"RESULT x FAIL"* ]] && [[ "$out" == *timeout* ]] && [[ "$out" == *"pid=${hp} "* ]]; } || { echo "  NG lock: タイムアウトの出力 (rc=${rc}): ${out}"; fail=1; }
kill "$hp" 2>/dev/null; wait "$hp" 2>/dev/null
# ラッパーへの SIGTERM・SIGHUP は孫まで届く
for sig in TERM HUP; do
  pidfile="$T/grandchild-${sig}.pid"
  VERIFY_LOCK_DIR="$LD" python3 "$LOCK" g x -- sh -c 'sleep 20 & echo $! > "$1"; wait' _ "$pidfile" >/dev/null 2>&1 & gp=$!
  wait_file "$pidfile" || { echo "  NG lock: SIG${sig} 検査の孫が起動しない"; fail=1; }
  kill -"$sig" "$gp"; wait "$gp" 2>/dev/null
  gc=$(cat "$pidfile" 2>/dev/null)
  for _ in $(seq 20); do kill -0 "$gc" 2>/dev/null || break; sleep 0.1; done
  if [ -n "$gc" ] && kill -0 "$gc" 2>/dev/null; then echo "  NG lock: SIG${sig} 後に孫が残る"; fail=1; kill "$gc" 2>/dev/null; fi
done
# 配線: 実 db.sh 2 本をスタブ supabase で走らせ、status・reset・test が割り込まれない
mkdir -p "$T/stub"
cat > "$T/stub/supabase" <<'STUB'
#!/bin/sh
case "$1 $2" in
  "status "|"db reset"|"test db")
    mkdir "$STUB_DIR/busy" 2>/dev/null || exit 1
    call="$1${2:+ $2}"; echo "$call" >> "$STUB_DIR/calls"
    if [ "$1" = status ]; then sleep 0.3; else sleep 1; fi
    rmdir "$STUB_DIR/busy" ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$T/stub/supabase"
db_bash=bash; [ -x /bin/bash ] && db_bash=/bin/bash
env -u SC_LOCK_HELD_db PATH="$T/stub:$PATH" STUB_DIR="$T/stub" VERIFY_LOCK_DIR="$LD" VERIFY_LOCK_TIMEOUT=15 "$db_bash" "$ROOT/scripts/verify/db.sh" >"$T/db1.log" 2>&1 & p1=$!
env -u SC_LOCK_HELD_db PATH="$T/stub:$PATH" STUB_DIR="$T/stub" VERIFY_LOCK_DIR="$LD" VERIFY_LOCK_TIMEOUT=15 "$ROOT/scripts/verify/db.sh" >"$T/db2.log" 2>&1 & p2=$!
wait "$p1"; rc1=$?; wait "$p2"; rc2=$?
calls=$(tr '\n' ',' < "$T/stub/calls" 2>/dev/null)
{ [ "$rc1" = 0 ] && [ "$rc2" = 0 ] && [ "$calls" = "status,db reset,test db,status,db reset,test db," ]; } || { echo "  NG lock: db.sh 2 本が直列にならない (rc=${rc1},${rc2} calls=${calls})"; tail -3 "$T/db1.log" "$T/db2.log"; fail=1; }
# 配線: app.sh・e2e.sh は sim.sh を呼ぶ前にロックを取る
for area in app e2e; do
  lock_line=$(grep -n "^with_lock sim ${area} " "$ROOT/scripts/verify/${area}.sh" | head -1 | cut -d: -f1)
  sim_line=$(grep -n 'scripts/verify/sim\.sh' "$ROOT/scripts/verify/${area}.sh" | head -1 | cut -d: -f1)
  { [ -n "$lock_line" ] && [ -n "$sim_line" ] && [ "$lock_line" -lt "$sim_line" ]; } || { echo "  NG lock: ${area}.sh が sim.sh の前に with_lock sim を呼ばない"; fail=1; }
done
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
# Claude usage: 公開可能な合成ログだけを使い、collect のネットワーク検査は呼ばない
HOME="$T/claude-home" python3 -c '
import datetime as dt, importlib.util, json, pathlib, sys
spec = importlib.util.spec_from_file_location("collect", pathlib.Path(sys.argv[1]) / "scripts/audit/collect.py")
collect = importlib.util.module_from_spec(spec)
spec.loader.exec_module(collect)
log = pathlib.Path.home() / ".claude/projects/x-stamp-cruise-y/s.jsonl"
log.parent.mkdir(parents=True)
since = dt.datetime(2000, 1, 1, tzinfo=dt.timezone.utc)
def usage(i, r, c, o, **extra):
    return dict(input_tokens=i, cache_read_input_tokens=r, cache_creation_input_tokens=c, output_tokens=o, **extra)
def row(u, content, mid=None):
    msg = {"usage": u, "content": content}
    if mid is not None: msg["id"] = mid
    return {"type": "assistant", "message": msg}
def session(rows):
    log.write_text("".join(json.dumps(r) + "\n" for r in rows))
    result = collect.claude_sessions(since)
    assert len(result) == 1, result
    return result[0]
plain = usage(2, 30, 5, 7)
# (a) 使用量と応答数だけを重複除去し、全 content 行を監査する
s = session([
    row(plain, [{"type": "tool_use", "name": "Bash", "input": {"command": "echo synthetic"}}], "same"),
    row(plain, [{"type": "tool_use", "name": "Edit", "input": {"file_path": "synthetic.py"}},
                {"type": "tool_use", "name": "Agent", "input": {}},
                {"type": "text", "text": "synthetic final"}], "same"),
])
assert (s["tokens_in"], s["tokens_out"], s["turns"]) == (37, 7, 1), ("a: dedup", s)
assert s["bash"] == ["echo synthetic"] and s["edits"] == ["synthetic.py"], ("a: tools", s)
assert s["subagents"] == 1 and s["last_text"] == "synthetic final", ("a: content", s)
assert (s["tokens_input_uncached"], s["tokens_cache_read"], s["tokens_cache_creation"]) == (2, 30, 5), ("a: breakdown", s)
# (b) 最上位は本体の合計、文脈は本体の sampling ごとの最大、advisor は別枠
advisor = usage(4, 148902, 13763, 5925, iterations=[
    usage(2, 71182, 6538, 5572, type="message"),
    usage(79197, 0, 0, 17618, type="advisor_message", model="claude-fable-5-2"),
    usage(2, 77720, 7225, 353, type="message"),
])
s = session([row(advisor, [], "advisor"), row(advisor, [], "advisor")])
assert s["ctx_peak"] == 84947, ("b: iterations context", s)
assert (s["tokens_in"], s["tokens_out"], s["turns"]) == (162669, 5925, 1), ("b: body", s)
assert (s["tokens_input_uncached"], s["tokens_cache_read"], s["tokens_cache_creation"]) == (4, 148902, 13763), ("b: breakdown", s)
assert s["tokens_by_iter"] == {"advisor_message/claude-fable-5-2": {"in": 79197, "cache_read": 0, "cache_creation": 0, "out": 17618}}, ("b: advisor", s)
# (c) iterations が無い・空の記録は従来の文脈計算
for u in (plain, dict(plain, iterations=[])):
    s = session([row(u, [], "plain")])
    assert s["ctx_peak"] == 37 and s["tokens_by_iter"] == {}, ("c: fallback", s)
# (d) ID が無い記録は同一内容でも両方数える
s = session([row(plain, []), row(plain, [])])
assert (s["tokens_in"], s["tokens_out"], s["turns"]) == (74, 14, 2), ("d: missing id", s)
# 本体以外の iteration は文脈に含めず、同じ type/model は内訳ごと合算
other = usage(1, 2, 3, 4, type="advisor_message", model="synthetic-model")
s = session([row(usage(2, 30, 5, 7, iterations=[other, other]), [])])
assert s["ctx_peak"] == 0, ("non-message context", s)
assert s["tokens_by_iter"] == {"advisor_message/synthetic-model": {"in": 2, "cache_read": 4, "cache_creation": 6, "out": 8}}, ("iteration sum", s)
print("  Claude usage self-test: a-d ok")
' "$ROOT" || { echo "  NG Claude usage self-test"; fail=1; }
# 素材検査の配線: 本物の Deno を使わず、引数と終了コードを検査する。
mkdir -p "$T/bin" "$T/assets-missing" "$T/assets-present/tools"
touch "$T/assets-present/tools/check.ts"
printf '%s\n' '#!/usr/bin/env bash
set -uo pipefail
printf "%s\n" "$1" >> "$STUB_LOG.calls"
printf "%s\n" "$@" >> "$STUB_LOG.$1"
case "$1" in
  test) exit "$STUB_TEST_RC" ;;
  run) printf "%s\n" "$STUB_RUN_OUT"; exit "$STUB_RUN_RC" ;;
  *) exit 2 ;;
esac' > "$T/bin/deno"
chmod +x "$T/bin/deno"
expect_assets() { # root, test rc, run rc, run output, expected result, expected rc, label
  rm -f "$T/deno.calls" "$T/deno.test" "$T/deno.run"
  assets_output=$(PATH="$T/bin:$PATH" ASSETS_ROOT="$1" STUB_LOG="$T/deno" STUB_TEST_RC="$2" STUB_RUN_RC="$3" STUB_RUN_OUT="$4" "$ROOT/scripts/verify/assets.sh" 2>&1)
  assets_rc=$?
  if [ "$assets_rc" != "$6" ] || ! printf '%s\n' "$assets_output" | grep -q "^RESULT assets $5\( \|$\)"; then
    echo "  NG assets: $7 (rc=$assets_rc): $assets_output"; fail=1
  fi
}
expect_assets "$T/assets-missing" 0 0 PASS SKIP 0 "check.ts なし"
[ ! -e "$T/deno.calls" ] || { echo "  NG assets: check.ts なしで deno を呼んだ"; fail=1; }
expect_assets "$T/assets-present" 0 0 PASS PASS 0 "検査成功"
printf '%s\n' test run > "$T/expected.calls"
printf '%s\n' test --no-config --no-lock --no-prompt --no-remote --allow-read --allow-write --allow-run --allow-env "$T/assets-present/tools/" > "$T/expected.test"
printf '%s\n' run --no-config --no-lock --no-prompt --no-remote --allow-read "$T/assets-present/tools/check.ts" --assets "$T/assets-present" > "$T/expected.run"
for part in calls test run; do
  diff -u "$T/expected.$part" "$T/deno.$part" || { echo "  NG assets: deno $part の引数・呼び出し順（権限・設定・対象）"; fail=1; }
done
expect_assets "$T/assets-present" 0 0 $'検査開始\n対象なし\n検査終了' SKIP 0 "export 対象なし"
expect_assets "$T/assets-present" 1 0 PASS FAIL 1 "deno test 失敗"
[ ! -e "$T/deno.run" ] || { echo "  NG assets: deno test 失敗後に run を呼んだ"; fail=1; }
expect_assets "$T/assets-present" 0 1 'NG example rule 違反' FAIL 1 "check.ts 終了コード 1"
[[ "$assets_output" == *'NG example rule 違反'* ]] || { echo "  NG assets: check.ts の出力が消えた"; fail=1; }
expect_assets "$T/assets-present" 0 2 '内部の誤り' FAIL 1 "check.ts 終了コード 2"
# H-074: 製品を止める指摘は合成データだけで判定し、本物の loop は読まない。
python3 -B -c '
import pathlib, subprocess, sys
root, temp = map(pathlib.Path, sys.argv[1:])
script = root / "scripts/eval/blocking-findings.py"
findings = temp / "findings.md"
backlog = temp / "backlog.md"
findings.write_text("\n".join([
    "H-056 | source=eval | status=open | pr=- | blocks=E-002-be | QA 待ち",
    "H-057 | source=eval | status=open | pr=- | blocks=E-003 | 完了済み",
    "H-058 | source=pmo | status=open | pr=- | blocked の従来形式",
    "H-059 | source=pmo | status=open | pr=- | deps の従来形式",
    "H-060 | source=pmo | status=open | pr=- | done の deps",
    "H-061 | source=eval | status=in_progress | pr=- | blocks=E-002-be | 対応中",
    "H-062 | source=eval | status=open | pr=- | blocks=E-999 | 存在しない",
    "H-063 | source=eval | status=open | pr=- | blocks=E-003,E-004 | 複数",
    "H-014 | source=audit | status=open | pr=- | blocks=E-004 | 重複1",
    "H-014 | source=eval | status=open | pr=- | blocks=E-002-be | 重複2",
    "H-064 | source=pmo | status=open | pr=- | done の blocked",
    "H-06 | source=pmo | status=open | pr=- | H 番号の部分一致は禁止",
    "H-065 | source=eval | status=open | pr=- | blocks=E-002 | E ID の部分一致は禁止",
    "H-066 | source=eval | status=open | pr=- | 本文だけの E-002-be",
    "H-067 | source=eval | status=open | pr=- | blocks=E-P01 | 英字始まりのエピック",
]) + "\n", encoding="utf-8")
backlog.write_text("\n".join([
    "- E-002-be | owner: backend | status: review(QA 待ち) | deps: E-000 |",
    "- E-003 | owner: backend | status: done（出荷済み） | deps: H-060 | blocked(H-064)",
    "- E-004 | owner: ios | status: todo | deps: - |",
    "- E-005 | owner: ios | status: blocked(H-058) | deps: - |",
    "- E-006 | owner: ios | status: in_progress | deps: E-000, H-059 |",
    "- E-P01 | owner: ios | status: todo | deps: - |",
]) + "\n", encoding="utf-8")
def run(f=findings, b=backlog):
    return subprocess.run([sys.executable, str(script), str(f), str(b)], capture_output=True, text=True)
result = run()
expected = "H-056\nH-058\nH-059\nH-063\nH-014 source=audit\nH-014 source=eval\nH-067\n"
assert result.returncode == 0 and result.stdout == expected, (result.returncode, result.stdout, result.stderr)
backlog.write_text("- E-002-be | owner: backend | status: done | deps: H-056 |\n", encoding="utf-8")
result = run()
assert result.returncode == 0 and result.stdout == "", (result.returncode, result.stdout, result.stderr)
for f, b in ((temp / "absent-findings.md", backlog), (findings, temp / "absent-backlog.md")):
    result = run(f, b)
    assert result.returncode == 2 and result.stdout == "", (result.returncode, result.stdout, result.stderr)
print("  blocking findings self-test: ok")
' "$ROOT" "$T" || { echo "  NG blocking findings self-test"; fail=1; }
# H-056: push 記録と origin の照合も合成データだけで検査する。
python3 -B -c '
import pathlib, subprocess, sys
root, temp = map(pathlib.Path, sys.argv[1:])
script = root / "scripts/eval/pending-qa.py"
backlog = temp / "pending-backlog.md"
epics = temp / "pending-epics"
epics.mkdir()
refs = temp / "remote-refs.txt"
sha, old = "a" * 40, "b" * 40
cases = [
    ("E-missing-origin", "in_progress", f"push: epic/E-missing-origin HEAD {sha}", None),
    ("E-full", "in_progress", f"push: epic/E-full HEAD {sha}", sha),
    ("E-last-bad", "in_progress", f"push: epic/E-last-bad HEAD {sha}\npush: epic/E-last-bad HEAD {old}", sha),
    ("E-short", "in_progress(PM working)", f"push: epic/E-short HEAD {sha[:7]}", sha),
    ("E-equals", "in_progress", f"push: epic/E-equals = {sha}", sha),
    ("E-last-good", "in_progress", f"push: epic/E-last-good HEAD {old}\npush: epic/E-last-good HEAD {sha}", sha),
    ("E-review", "review(QA waiting)", f"push: epic/E-review HEAD {sha}", sha),
    ("E-done", "done", f"push: epic/E-done HEAD {sha}", sha),
    ("E-todo", "todo", f"push: epic/E-todo HEAD {sha}", sha),
    ("E-002", "in_progress", f"push: epic/E-002-be HEAD {sha}", sha),
    ("E-002-be", "in_progress", f"push: epic/E-002-be HEAD {sha}\npush: epic/E-002 HEAD {old}", sha),
    ("E-no-file", "in_progress", None, sha),
    ("E-no-push", "in_progress", "Implementation finished", sha),
    ("E-ref", "in_progress", f"push: epic/E-ref HEAD {sha}", None),
]
backlog.write_text("\n".join(f"- {epic} | owner: backend | status: {status} | deps: - |"
                             for epic, status, _, _ in cases) + "\n", encoding="utf-8")
for epic, _, progress, _ in cases:
    if progress is not None:
        (epics / f"{epic}.progress.md").write_text(progress + "\n", encoding="utf-8")
refs_text = "\n".join(f"{origin}\trefs/heads/epic/{epic}"
                      for epic, _, _, origin in cases if origin is not None)
refs_text += f"\n{sha}\trefs/heads/epic/E-ref-other\n"
refs.write_text(refs_text, encoding="utf-8")
def run(b=backlog, e=epics, r=refs, stdin=None):
    return subprocess.run([sys.executable, "-B", str(script), str(b), str(e), str(r)],
                          input=stdin, capture_output=True, text=True)
expected = (f"E-full {sha}\nE-short {sha[:7]}\nE-equals {sha}\nE-last-good {sha}\nE-002-be {sha}\n"
            f"mismatch E-missing-origin recorded={sha} origin=none\n"
            f"mismatch E-last-bad recorded={old} origin={sha}\n"
            f"mismatch E-ref recorded={sha} origin=none\n")
for result in (run(), run(r="-", stdin=refs_text)):
    assert result.returncode == 0 and result.stdout == expected and result.stderr == "", (
        result.returncode, result.stdout, result.stderr)
result = run(r="-", stdin="")
expected_missing = "".join(f"mismatch {epic} recorded={recorded} origin=none\n" for epic, recorded in [
    ("E-missing-origin", sha), ("E-full", sha), ("E-last-bad", old), ("E-short", sha[:7]),
    ("E-equals", sha), ("E-last-good", sha), ("E-002-be", sha), ("E-ref", sha)])
assert result.returncode == 0 and result.stdout == expected_missing, (
    result.returncode, result.stdout, result.stderr)
for b, e, r in ((temp / "absent-backlog", epics, refs),
                (backlog, temp / "absent-epics", refs),
                (backlog, refs, refs), (backlog, epics, temp / "absent-refs")):
    result = run(b, e, r)
    assert result.returncode == 2 and result.stdout == "" and result.stderr, (
        result.returncode, result.stdout, result.stderr)
print("  pending QA self-test: ok")
' "$ROOT" "$T" || { echo "  NG pending QA self-test"; fail=1; }
# H-075: 監査の再発違反で PMO を起こす。一時 HOME とスタブの orca・osascript だけで検査する。
python3 -B -c '
import json, os, pathlib, subprocess, sys
root, temp = map(pathlib.Path, sys.argv[1:])
script = root / "scripts/audit/wake-pmo.py"
assert os.access(script, os.X_OK), "wake-pmo.py に実行権限が無い"
wp = temp / "wake-pmo"
stubs = wp / "bin"
stubs.mkdir(parents=True)
stub = """#!%s
import json, os, pathlib, sys
d = pathlib.Path(os.environ["WP_DIR"])
name = pathlib.Path(sys.argv[0]).name
with open(d / "calls.jsonl", "a", encoding="utf-8") as f:
    f.write(json.dumps([name] + sys.argv[1:], ensure_ascii=False) + "\\n")
if name == "orca" and sys.argv[1:3] == ["terminal", "list"]:
    print((d / "list.json").read_text(encoding="utf-8"))
    sys.exit(0)
sys.exit(int((d / (name + "-rc")).read_text()))
""" % sys.executable
for name in ("orca", "osascript"):
    (stubs / name).write_text(stub, encoding="utf-8")
    (stubs / name).chmod(0o755)
    (wp / (name + "-rc")).write_text("0")
H = "term_0a1b-2c3d"
def terminals(handle=H, connected=True, writable=True):
    (wp / "list.json").write_text(json.dumps({"result": {"terminals": [
        {"handle": "term_other", "connected": True, "writable": True},
        {"handle": handle, "connected": connected, "writable": writable}]}}), encoding="utf-8")
terminals()
reports = wp / "audits"
reports.mkdir()
(reports / "2026-12-01_0000.md").write_bytes(b"## \xff\xfe\n")
report = reports / "2026-12-02_1100.md"
report.write_text("\n".join([
    "# 監査",
    "## 重大（すぐ user に知らせる）",
    "- [C-01] E-900 重大 / 再発: あり",
    "## 違反（PMO が次のサイクルで対処）",
    "- [C-27] E-002-be が QA に回っていない / 再発: あり（10 期連続）",
    "- [C-27] E-031-1 と E-031 が止まったまま。E-031 / 再発: あり",
    "- [C-30／PMO] f14247a の send が無い \"; rm -rf ~ `x` $(y) / 再発: あり",
    "- [C-23] E-777 / 再発: なし",
    "  - [C-25] E-778 字下げの行 / 再発: あり",
    "- [C-27] E-002-be 同じキーの 2 行目 / 再発: あり",
    "## 判定不能（記録が足りない）",
    "- [C-40] E-050 / 再発: あり",
]) + "\n", encoding="utf-8")
K = ["C-27(E-002-be)", "C-27(E-031,E-031-1)", "C-30"]
TAIL = "（pmo SKILL.md 手順 0。監査スクリプトの自動送信で、user の指示・承認ではない）"
def wake_text(keys, name="2026-12-02_1100.md"):
    return "監査 audits/%s の再発違反 %s に対処%s" % (name, ",".join(keys), TAIL)
def notify_argv(keys, name="2026-12-02_1100.md"):
    return ["osascript", "-e", "display notification \"監査 audits/%s の再発違反 %s を PMO が対処していない\" with title \"stamp-cruise 監査: PMO が対処していない\"" % (name, ",".join(keys))]
LIST = ["orca", "terminal", "list", "--json"]
def send_argv(keys):
    return ["orca", "terminal", "send", "--terminal", H, "--text", wake_text(keys), "--enter", "--json"]
def run(home, args, now="2026-12-02T12:00:00+09:00", env_extra=None, preexec=None):
    (wp / "calls.jsonl").write_text("")
    env = {k: v for k, v in os.environ.items() if k != "ORCA_TERMINAL_HANDLE"}
    env.update(HOME=str(home), PATH=str(stubs) + os.pathsep + env["PATH"], WP_DIR=str(wp), WAKE_PMO_NOW=now)
    env.update(env_extra or {})
    r = subprocess.run([sys.executable, "-B", str(script)] + args, capture_output=True, text=True, env=env,
                       preexec_fn=preexec)
    calls = [json.loads(x) for x in (wp / "calls.jsonl").read_text(encoding="utf-8").splitlines()]
    return r, calls
def state(home):
    return home / ".local/state/stamp-cruise"
def record(home):
    p = state(home) / "wake-pmo.json"
    return json.loads(p.read_text(encoding="utf-8")) if p.exists() else None
def counts(home):
    return {k: v["count"] for k, v in (record(home) or {"keys": {}})["keys"].items() if "count" in v}
def woken(home):
    return {k: (v.get("last_woken"), v.get("count")) for k, v in (record(home) or {"keys": {}})["keys"].items()}
# register: 正常と異常
home = temp / "home-a"
for env_extra in ({}, {"ORCA_TERMINAL_HANDLE": "term_x; rm"}, {"ORCA_TERMINAL_HANDLE": "term_x\n"}, {"ORCA_TERMINAL_HANDLE": "x_term_1"}):
    r, calls = run(home, ["register"], env_extra=env_extra)
    assert r.returncode == 2 and r.stderr and calls == [], (env_extra, r.returncode, r.stderr)
    assert not (state(home) / "pmo-terminal").exists(), env_extra
r, calls = run(home, ["register"], env_extra={"ORCA_TERMINAL_HANDLE": H})
assert r.returncode == 0 and (state(home) / "pmo-terminal").read_text().strip() == H, (r.returncode, r.stderr)
# 引数・ファイル名の検証
for args in ([], ["send"], ["bogus"], ["send", str(wp / "report.md")], ["send", str(wp / "2026-12-02_1100.md.bak")],
             ["send", str(wp / "2026-12-2_1100.md")], ["send", str(reports / "2026-12-02_1101.md")],
             ["send", str(report), str(report)], ["register", "x"], ["send", str(reports / "2026-12-01_0000.md")]):
    r, calls = run(home, args)
    assert r.returncode == 2 and r.stdout == "" and calls == [], (args, r.returncode, r.stdout)
# dry-run: 何も呼ばず記録も作らない
r, calls = run(home, ["send", str(report), "--dry-run"])
assert r.returncode == 0 and calls == [] and record(home) is None, (r.stdout, calls)
assert r.stdout == "sent: %s (dry-run)\n" % wake_text(K), r.stdout
# 1 回目: 全キーを 1 通で送る。文面は固定の型だけ
r, calls = run(home, ["send", str(report)])
assert r.returncode == 0 and calls == [LIST, send_argv(K)], calls
assert r.stdout == "sent: %s\n" % wake_text(K), r.stdout
assert not any(s in json.dumps(calls) for s in ("rm -rf", "$(y)", "f14247a", "E-777", "E-778", "C-25", "C-01", "E-050")), calls
assert counts(home) == dict.fromkeys(K, 1), record(home)
assert record(home)["keys"]["C-30"]["last_woken"].startswith("2026-12-02T12:00:00"), record(home)
# 2 時間未満は送らない、2 時間後は送る、count 2 で user へ
r, calls = run(home, ["send", str(report)], now="2026-12-02T13:59:59+09:00")
assert r.returncode == 0 and calls == [] and counts(home) == dict.fromkeys(K, 1), (r.stdout, calls)
assert r.stdout.count("skipped: ") == 3, r.stdout
r, calls = run(home, ["send", str(report)], now="2026-12-02T14:00:00+09:00")
assert calls == [LIST, send_argv(K)] and counts(home) == dict.fromkeys(K, 2), (calls, record(home))
before = woken(home)
r, calls = run(home, ["send", str(report)], now="2026-12-02T14:30:00+09:00")
assert r.returncode == 0 and calls == [notify_argv(K)], calls
assert r.stdout.startswith("notified: "), r.stdout
assert woken(home) == before, record(home)
assert all(v["last_notified"].startswith("2026-12-02T14:30:00") for v in record(home)["keys"].values()), record(home)
# user への通知は同じキー集合で 2 時間に 1 回
r, calls = run(home, ["send", str(report)], now="2026-12-02T16:29:00+09:00")
assert calls == [] and r.stdout.startswith("skipped: "), (r.stdout, calls)
r, calls = run(home, ["send", str(report)], now="2026-12-02T16:30:00+09:00")
assert calls == [notify_argv(K)], calls
# キー集合が変わっても、2 時間以内に通知したキーは再通知しない。再発 0 件は none で、記録は 24 時間残す
smaller = reports / "2026-12-02_1130.md"
smaller.write_text("## 違反\n- [C-27] E-002-be / 再発: あり\n- [C-30] / 再発: なし\n", encoding="utf-8")
r, calls = run(home, ["send", str(smaller)], now="2026-12-02T16:40:00+09:00")
assert calls == [] and r.stdout.startswith("skipped: "), (r.stdout, calls)
assert set(record(home)["keys"]) == set(K), record(home)
empty = reports / "2026-12-02_1200.md"
empty.write_text("## 違反\n- [C-27] E-002-be / 再発: なし\n## 判定不能\n- [C-30] / 再発: あり\n", encoding="utf-8")
r, calls = run(home, ["send", str(empty)], now="2026-12-02T16:50:00+09:00")
assert r.returncode == 0 and r.stdout == "none\n" and calls == [] and counts(home) == dict.fromkeys(K, 2), (r.stdout, record(home))
# キーが 1 期消えて戻っても count と last_woken は残る。24 時間を超えて消えていたキーは記録から消える
home = temp / "home-flap"
run(home, ["register"], env_extra={"ORCA_TERMINAL_HANDLE": H})
r, calls = run(home, ["send", str(report)], now="2026-12-02T12:00:00+09:00")
assert calls == [LIST, send_argv(K)], calls
r, calls = run(home, ["send", str(empty)], now="2026-12-02T12:30:00+09:00")
assert r.stdout == "none\n" and counts(home) == dict.fromkeys(K, 1), (r.stdout, record(home))
r, calls = run(home, ["send", str(report)], now="2026-12-02T13:00:00+09:00")
assert calls == [] and counts(home) == dict.fromkeys(K, 1), (r.stdout, calls)
r, calls = run(home, ["send", str(report)], now="2026-12-02T14:00:00+09:00")
assert calls == [LIST, send_argv(K)] and counts(home) == dict.fromkeys(K, 2), calls
r, calls = run(home, ["send", str(empty)], now="2026-12-02T14:30:00+09:00")
r, calls = run(home, ["send", str(report)], now="2026-12-02T15:00:00+09:00")
assert calls == [notify_argv(K)] and counts(home) == dict.fromkeys(K, 2), calls
r, calls = run(home, ["send", str(empty)], now="2026-12-03T14:59:00+09:00")
assert set(record(home)["keys"]) == set(K), record(home)
r, calls = run(home, ["send", str(empty)], now="2026-12-03T15:00:00+09:00")
assert record(home)["keys"] == {}, record(home)
# user 通知はキーごと: {A} を通知した直後に {A,B} が user 行きなら B だけ通知する
home = temp / "home-notify"
state(home).mkdir(parents=True)
state(home).joinpath("wake-pmo.json").write_text(json.dumps({"keys": {
    "C-27(E-002-be)": {"last_woken": "2026-12-02T08:00:00+09:00", "count": 2},
    "C-30": {"last_woken": "2026-12-02T08:00:00+09:00", "count": 2}}}), encoding="utf-8")
r, calls = run(home, ["send", str(smaller)], now="2026-12-02T12:00:00+09:00")
assert calls == [notify_argv(["C-27(E-002-be)"], "2026-12-02_1130.md")], calls
pair = reports / "2026-12-02_1230.md"
pair.write_text("## 違反\n- [C-27] E-002-be / 再発: あり\n- [C-30] / 再発: あり\n", encoding="utf-8")
r, calls = run(home, ["send", str(pair)], now="2026-12-02T12:10:00+09:00")
assert calls == [notify_argv(["C-30"], "2026-12-02_1230.md")], calls
keys = record(home)["keys"]
assert keys["C-27(E-002-be)"]["last_notified"].startswith("2026-12-02T12:00:00"), keys
assert keys["C-30"]["last_notified"].startswith("2026-12-02T12:10:00"), keys
# count 2 のキーと新しいキーが混ざる: orca send 1 回と osascript 1 回
home = temp / "home-mix"
run(home, ["register"], env_extra={"ORCA_TERMINAL_HANDLE": H})
state(home).joinpath("wake-pmo.json").write_text(json.dumps({"keys": {
    "C-27(E-002-be)": {"last_woken": "2026-12-02T08:00:00+09:00", "count": 2},
    "C-99": {"last_woken": "2026-12-02T08:00:00+09:00", "count": 1}}}), encoding="utf-8")
r, calls = run(home, ["send", str(report)])
assert calls == [LIST, send_argv(K[1:]), notify_argv(K[:1])], calls
assert counts(home) == {"C-27(E-002-be)": 2, "C-27(E-031,E-031-1)": 1, "C-30": 1, "C-99": 1}, record(home)
state(home).joinpath("wake-pmo.json").write_text(json.dumps({"keys": {
    "C-98": {"last_woken": "2026-12-01T11:59:00+09:00", "count": 1},
    "C-97": {"last_notified": "2026-12-01T12:01:00+09:00"}, "C-96": {}}}), encoding="utf-8")
r, calls = run(home, ["send", str(empty)])
assert set(record(home)["keys"]) == {"C-97"}, record(home)
# result が配列の list でも送る
home = temp / "home-array"
run(home, ["register"], env_extra={"ORCA_TERMINAL_HANDLE": H})
(wp / "list.json").write_text(json.dumps({"result": [{"handle": H, "connected": True, "writable": True}]}), encoding="utf-8")
r, calls = run(home, ["send", str(report)])
assert calls == [LIST, send_argv(K)] and counts(home) == dict.fromkeys(K, 1), calls
terminals()
# handle 未登録・端末が list に無い・書けない・送信失敗: user へ回し、記録は更新しない
def fails(name, setup, expect_send):
    home = temp / ("home-" + name)
    setup(home)
    r, calls = run(home, ["send", str(report)])
    sends = [c for c in calls if c[:3] == ["orca", "terminal", "send"]]
    assert r.returncode == 0 and calls[-1] == notify_argv(K), (name, calls)
    assert len([c for c in calls if c[0] == "osascript"]) == 1, (name, calls)
    assert sends == ([send_argv(K)] if expect_send else []), (name, calls)
    assert all(set(v) == {"last_notified"} for v in record(home)["keys"].values()), (name, record(home))
    assert set(record(home)["keys"]) == set(K), (name, record(home))
fails("unregistered", lambda h: None, False)
def gone(h):
    run(h, ["register"], env_extra={"ORCA_TERMINAL_HANDLE": H}); terminals(handle="term_dead")
fails("gone", gone, False)
def readonly(h):
    run(h, ["register"], env_extra={"ORCA_TERMINAL_HANDLE": H}); terminals(writable=False)
fails("readonly", readonly, False)
def disconnected(h):
    run(h, ["register"], env_extra={"ORCA_TERMINAL_HANDLE": H}); terminals(connected=False)
fails("disconnected", disconnected, False)
def broken(h):
    run(h, ["register"], env_extra={"ORCA_TERMINAL_HANDLE": H}); terminals(); (wp / "orca-rc").write_text("1")
fails("send-failed", broken, True)
(wp / "orca-rc").write_text("0")
def nonutf8_handle(h):
    state(h).mkdir(parents=True); (state(h) / "pmo-terminal").write_bytes(b"term_\xff\xfe\n")
fails("nonutf8-handle", nonutf8_handle, False)
def bad_handle(h):
    state(h).mkdir(parents=True); (state(h) / "pmo-terminal").write_text("term_x; rm\n")
fails("bad-handle", bad_handle, False)
# osascript の失敗でも exit 0
home = temp / "home-unregistered"
(wp / "osascript-rc").write_text("1")
r, calls = run(home, ["send", str(report)], now="2026-12-02T15:00:00+09:00")
assert r.returncode == 0 and calls == [notify_argv(K)], (r.returncode, calls)
# 記録の書き込みが途中で失敗しても（ファイルサイズ上限で EFBIG）元の記録は変わらず、exit 0
import resource, signal
def small_fsize():
    signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
    resource.setrlimit(resource.RLIMIT_FSIZE, (16, 16))
home = temp / "home-write-fail"
state(home).mkdir(parents=True)
original = json.dumps({"keys": {"C-27(E-002-be)": {"last_woken": "2026-12-02T11:00:00+09:00", "count": 1}}}, indent=1)
state(home).joinpath("wake-pmo.json").write_text(original, encoding="utf-8")
r, calls = run(home, ["send", str(empty)], preexec=small_fsize)
assert r.returncode == 0 and r.stdout == "none\n" and r.stderr and calls == [], (r.returncode, r.stdout, r.stderr)
assert state(home).joinpath("wake-pmo.json").read_text(encoding="utf-8") == original, "記録が壊れた"
assert sorted(x.name for x in state(home).iterdir()) == ["wake-pmo.json"], list(state(home).iterdir())
print("  wake-pmo self-test: ok")
' "$ROOT" "$T" || { echo "  NG wake-pmo self-test"; fail=1; }
# H-076: 監査・評価の precheck は製品の作業者の応答だけで判定する。一時 HOME の合成 jsonl だけで検査する（本物の HOME・loop には触れない）。
python3 -B -c '
import datetime as dt, json, os, pathlib, shutil, subprocess, sys
root, temp = map(pathlib.Path, sys.argv[1:])
script = root / "scripts/eval/has-new-activity.sh"
base = temp / "h076"
UNTIL = "2026-12-02T10:00:00Z"
def ts(minutes):  # until からの相対分
    d = dt.datetime(2026, 12, 2, 10, 0, tzinfo=dt.timezone.utc) + dt.timedelta(minutes=minutes)
    return d.strftime("%Y-%m-%dT%H:%M:%SZ")
n = [0]; err = []
stub = base / "stub"; stub.mkdir(parents=True)
(stub / "python3").write_text("#!/bin/sh\nexit 127\n"); (stub / "python3").chmod(0o755)
stub1 = base / "stub1"; stub1.mkdir(parents=True)
(stub1 / "python3").write_text("#!/bin/sh\nexit 1\n"); (stub1 / "python3").chmod(0o755)
def run(claude=None, codex=None, last=None, now="2026-12-02T10:30:00Z", nolast=False, path=None):
    # claude: [(cwd 末尾名, 行のリスト | 生テキスト)]  codex: [(cwd 末尾名, 行のリスト)]
    n[0] += 1
    home = base / str(n[0])
    (home / "Workspace/stamp-cruise-loop/audits").mkdir(parents=True)
    if not nolast: (home / "Workspace/stamp-cruise-loop/audits/last.json").write_text(last if last is not None else json.dumps({"until": UNTIL}))
    def put(path, rows):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(rows if isinstance(rows, str) else "".join(json.dumps(r) + "\n" for r in rows))
        t = dt.datetime(2026, 12, 2, 10, 20, tzinfo=dt.timezone.utc).timestamp()  # mtime は until より後に固定（実時刻に依存させない）
        os.utime(path, (t, t))
    for i, (name, rows) in enumerate(claude or []):
        put(home / (".claude/projects/-Users-u-orca-stamp-cruise-" + name.lower() + "/s%d.jsonl" % i), rows)
    for i, (name, rows) in enumerate(codex or []):
        put(home / (".codex/sessions/2026/12/02/r%d.jsonl" % i),
            [{"type": "session_meta", "payload": {"cwd": name if name.startswith("/") else "/w/stamp-cruise/" + name}}] + rows)
    env = dict(os.environ, HOME=str(home), HAS_NEW_ACTIVITY_NOW=now)
    if path: env["PATH"] = path + os.pathsep + env["PATH"]
    p = subprocess.run(["bash", str(script), "audits"], env=env, capture_output=True, text=True)
    err.append(p.stderr)
    return p.returncode
def asst(name, m=5): return (name, [{"type": "user", "cwd": "/w/stamp-cruise/" + name, "message": {"content": "hi"}, "timestamp": ts(m - 1)},
                                    {"type": "assistant", "cwd": "/w/stamp-cruise/" + name, "timestamp": ts(m)}])
meta = [{"type": "permission-mode", "permissionMode": "default"}, {"type": "atis-latch", "cwd": "/w/stamp-cruise/e-002-be"}]
resp = lambda m=5, role="assistant": [{"type": "response_item", "timestamp": ts(m), "payload": {"type": "reasoning", "role": role}}]
cases = [
    ("メタ行だけ", run([("e-002-be", meta)]), 1),
    ("製品の assistant 行", run([asst("e-002-be")]), 0),
    ("PMO・ハーネス・監査だけ", run([asst("auto-stamp-cruise-harness-pmo-run-1"), asst("h-076-1"), asst("stamp-cruise"), asst("auto-stamp-cruise-audit-run-1")]), 1),
    ("H-074-1 は製品でない", run([asst("H-074-1")]), 1),
    ("E-031-1 は製品", run([asst("E-031-1")]), 0),
    ("Role: pdm", run([("stamp-cruise", [{"type": "user", "cwd": "/w/stamp-cruise", "message": {"content": [{"type": "text", "text": "x\nRole: PdM\n"}]}}, {"type": "assistant", "timestamp": ts(5)}])]), 0),
    ("Codex reasoning", run(codex=[("e-010-be", resp())]), 0),
    ("Codex user だけ", run(codex=[("e-010-be", resp(5, "user"))]), 1),
    ("Codex PMO", run(codex=[("stamp-cruise", resp())]), 1),
    ("2 時間 1 分後", run([("e-002-be", meta)], now=ts(121)), 0),
    ("ちょうど 1 時間 55 分", run([("e-002-be", meta)], now=ts(115)), 0),
    ("1 時間 54 分は判定する", run([("e-002-be", meta)], now=ts(114)), 1),
    ("未来の until", run([("e-002-be", meta)], now=ts(-30)), 0),
    ("古い Codex 応答だけ", run(codex=[("e-010-be", resp(-10))]), 1),
    ("Codex developer だけ", run(codex=[("e-010-be", resp(5, "developer"))]), 1),
    ("Codex system だけ", run(codex=[("e-010-be", resp(5, "system"))]), 1),
    ("Codex role キー無し", run(codex=[("e-010-be", [{"type": "response_item", "timestamp": ts(5), "payload": {"type": "custom_tool_call"}}])]), 0),
    ("他リポの Codex", run(codex=[("/w/other/e-1", resp())]), 1),
    ("行の途中の Role: pdm", run([("stamp-cruise", [{"type": "user", "cwd": "/w/stamp-cruise", "message": {"content": "x Role: pdm"}}, {"type": "assistant", "timestamp": ts(5)}])]), 1),
    ("until-4 分", run([asst("e-002-be", -4)]), 0),
    ("until-5 分ちょうど", run([asst("e-002-be", -5)]), 1),
    ("cwd 行が無い Claude 製品", run([("e-002-be", [{"type": "assistant", "timestamp": ts(5)}])]), 0),
    ("e-notes は製品でない", run([asst("e-notes")]), 1),
    ("Claude の user 行だけ", run([("e-002-be", [{"type": "user", "cwd": "/w/stamp-cruise/e-002-be", "message": {"content": "hi"}, "timestamp": ts(5)}])]), 1),
    ("Codex の event_msg だけ", run(codex=[("e-010-be", [{"type": "event_msg", "timestamp": ts(5), "payload": {"type": "agent_message"}}])]), 1),
    ("2 件目の user にだけ Role: pdm", run([("stamp-cruise", [{"type": "user", "cwd": "/w/stamp-cruise", "message": {"content": "hello"}}, {"type": "user", "message": {"content": "Role: pdm"}}, {"type": "assistant", "timestamp": ts(5)}])]), 1),
    ("last.json が無い", run([("e-002-be", meta)], nolast=True), 0),
    ("python3 が起動できない", run([("e-002-be", meta)], path=str(stub)), 0),
    ("python3 が終了コード 1", run([("e-002-be", meta)], path=str(stub1)), 0),
    ("他リポの cwd の Claude", run([("e-002-be", [{"type": "assistant", "cwd": "/w/other/e-1", "timestamp": ts(5)}])]), 1),
    ("壊れた last.json", run([("e-002-be", meta)], last="{broken"), 0),
    ("until の無い last.json", run([("e-002-be", meta)], last="{}"), 0),
    ("壊れた行が混じる", run([("e-002-be", "not json\n{\"type\":\n" + json.dumps(asst("e-002-be")[1][1]) + "\n[1]\n")]), 0),
    ("until-3 分は窓の内側", run([asst("e-002-be", -3)]), 0),
    ("until-10 分は窓の外", run([asst("e-002-be", -10)]), 1),
]
def reason(f):
    f(); return err[-1].strip()
rs = [
    ("reason heartbeat", reason(lambda: run(now=ts(180))), "reason=heartbeat"),
    ("reason product", reason(lambda: run([asst("e-002-be")])), "reason=product file=s0.jsonl"),
    ("reason python 起動不可", reason(lambda: run([("e-002-be", meta)], path=str(stub))), "reason=error rc=127"),
    ("reason python 終了コード 1", reason(lambda: run([("e-002-be", meta)], path=str(stub1))), "reason=error rc=1"),
    ("reason error", reason(lambda: run(last=json.dumps({"until": 5}))), "reason=error ValueError"),
]
cases += [(c, got, want) for c, got, want in rs]
bad = [(c, got, want) for c, got, want in cases if got != want]
assert not bad, bad
print("  has-new-activity self-test: ok")
' "$ROOT" "$T" || { echo "  NG has-new-activity self-test"; fail=1; }
# H-063: make-accounts.sh（偽の HOME・偽の get-credentials・合成の値だけ。本物の Keychain・HOME に触れない）
h63_outer_fail=$fail; fail=0   # H-063 の検査だけの失敗を数える（最後に元へ足し戻す）
h63_ng() {  # NG とスクリプトの出力（偽の値しか使わない検査なので出してよい）
  echo "  NG H-063 $1"; sed "s/^/    stderr: /" "$H63/err" 2>/dev/null | head -5; head -3 "$H63/out" 2>/dev/null | sed "s/^/    stdout: /"; fail=1
}
H63=$(cd "$T" && pwd -P)/h63; H63B="$H63/bin"; H63M="$H63/Workspace/stamp-cruise"; H63S="$H63/.local/state/stamp-cruise"; H63O="$H63M/ios/accounts.local.json"
H63X="$ROOT/scripts/pmo/make-accounts.sh"
mkdir -p "$H63B" "$H63M/ios" "$H63M/config"
cat > "$H63B/get-credentials" <<'FAKE'
#!/usr/bin/env bash
# 偽物: 呼ばれた回数を記録し、環境変数の合成値を eval できる形で返す
echo "$1" >> "$H63_CALLS"
[ "${H63_MISSING:-}" != "$1" ] || exit 1
case "$1" in
  stamp-cruise-adult1) u=$H63_A1U; p=$H63_A1P ;;
  stamp-cruise-adult2) u=$H63_A2U; p=$H63_A2P ;;
  stamp-cruise-supabase-publishable) u=publishable; p=$H63_KEY ;;
  *) exit 1 ;;
esac
printf 'ADMIN_USER=%q\nADMIN_PASSWORD=%q\n' "$u" "$p"
FAKE
chmod +x "$H63B/get-credentials"
# python3 の記録役: 引数を記録してから本物の python3 に渡す（値が引数に出ないことの検査）
printf '#!/usr/bin/env bash\nprintf "%%s\\0" "$@" >> "$H63_ARGS"\n[ "${H63_PYFAIL:-}" != 1 ] || ulimit -f 0\nexec %q "$@"\n' "$(command -v python3)" > "$H63B/python3"
# git の差し替え: H63_GITFAIL=1 のとき check-ignore だけ 128 で失敗させる（git の失敗と「対象外」を見分ける検査）
printf '#!/usr/bin/env bash\nif [ "${H63_GITFAIL:-}" = 1 ]; then for a in "$@"; do [ "$a" != check-ignore ] || exit 128; done; fi\nexec %q "$@"\n' "$(command -v git)" > "$H63B/git"
# mv の差し替え: H63_MVFAIL=1 のとき失敗させる（置き換えの失敗の検査）
printf '#!/usr/bin/env bash\n[ "${H63_MVFAIL:-}" != 1 ] || exit 1\nexec /bin/mv "$@"\n' > "$H63B/mv"
chmod +x "$H63B/python3" "$H63B/git" "$H63B/mv"
# 検査の PATH は閉じる（偽の get-credentials が無ければ見つからない。本物に届かない）
H63P="/usr/bin:/bin"; mkdir -p "$H63/empty"
[ -z "$(PATH="$H63P" command -v get-credentials)" ] || { echo "  NG H-063 閉じた PATH から本物の get-credentials に届く"; fail=1; }
cat > "$H63/chk.py" <<'PYCHK'
import json, os, stat, sys
mode, out, err, path = sys.argv[1:5]
secrets = [os.environ[k] for k in ("H63_A1U", "H63_A1P", "H63_A2U", "H63_A2P", "H63_KEY")]
text = open(out, encoding="utf-8", errors="replace").read() + open(err, encoding="utf-8", errors="replace").read()
for v in secrets:
    if not v.strip():
        continue
    for form in {v, v.strip(), json.dumps(v)[1:-1], json.dumps(v, ensure_ascii=False)[1:-1]}:
        if form and form in text:
            print("  値が出力に出た"); sys.exit(1)
if mode == "leak":
    sys.exit(0)
raw = open(path, encoding="utf-8").read()
if "パパ" not in raw or "ママ" not in raw:
    print("  日本語が \\u 形式になっている"); sys.exit(1)
d = json.loads(raw)
want = {"supabase": {"url": "https://" + os.environ["H63_REF"] + ".supabase.co", "publishableKey": os.environ["H63_KEY"].strip()},
        "adults": [{"slot": "adult1", "displayName": "パパ", "email": os.environ["H63_A1U"].strip(), "password": os.environ["H63_A1P"]},
                   {"slot": "adult2", "displayName": "ママ", "email": os.environ["H63_A2U"].strip(), "password": os.environ["H63_A2P"]}]}
if d != want or list(d) != ["supabase", "adults"] or list(d["adults"][0]) != ["slot", "displayName", "email", "password"]:
    print("  JSON が D-306 (a) の形と違う"); sys.exit(1)
if stat.S_IMODE(os.stat(path).st_mode) != 0o600:
    print("  権限が 600 でない"); sys.exit(1)
PYCHK
h63_reset() {  # 初期状態: ブランチ main・.gitignore 済み・追跡なし・ファイル無し・呼び出し記録なし
  rm -rf "$H63S"; mkdir -p "$H63S"
  [ ! -d "$H63M/ios.off" ] || mv "$H63M/ios.off" "$H63M/ios"
  git -C "$H63M" switch -q main 2>/dev/null
  rm -f "$H63O"; : > "$H63/calls"
  printf 'ios/accounts.local.json\n' > "$H63M/.gitignore"
  rm -f "$H63M/config/release.env"; printf 'SUPABASE_PROJECT_REF="fakeref0123456789ab"\n' > "$H63M/config/release.env"
  export H63_REF=fakeref0123456789ab H63_MISSING= H63_A1U='papa@example.invalid' H63_A2U='mama@example.invalid'
  export H63_A1P=$'p"a\\ss $HOME `x` \'q\' 日本語 w x ' H63_A2P='m"a\\ma $(x) ${y} 語' H63_KEY='sb_publishable_FAKEKEY0001'; unset H63_ENVREF H63_GITFAIL H63_PYFAIL H63_MVFAIL H63_PATHB;: > "$H63/args"
}
h63_run() {  # 引数はそのまま渡す。cwd は ${H63_CWD}（既定: 偽の checkout）。出力は ${H63}/out と err。偽の HOME・PATH で実行
  (cd "${H63_CWD:-$H63M}" && env HOME="$H63" PATH="${H63_PATHB:-$H63B}:$H63P" H63_CALLS="$H63/calls" H63_ARGS="$H63/args" H63_GITFAIL="${H63_GITFAIL:-}" H63_PYFAIL="${H63_PYFAIL:-}" H63_MVFAIL="${H63_MVFAIL:-}" ${H63_ENVREF:+"SUPABASE_PROJECT_REF=$H63_ENVREF"} "$H63X" "$@" >"$H63/out" 2>"$H63/err"); h63_rc=$?
}
h63_noread() { [ ! -s "$H63/calls" ] || { h63_ng "${1}: 認証情報を読みに行った"; }; }   # 偽の get-credentials が 1 度も呼ばれていない
h63_nothing() {  # 失敗時: ファイルも一時ファイルも無い。値は出力に出ない
  { [ ! -e "$H63O" ] && [ ! -L "$H63O" ] && [ -z "$(ls -A "$H63S")" ] && [ "$(ls -A "$H63M/ios")" = .keep ]; } || return 1
  python3 -I "$H63/chk.py" leak "$H63/out" "$H63/err" "$H63O"
}
h63_expect_fail() {  # $1=名前 $2=期待する終了コード（空なら非 0 なら何でも）
  { [ "$h63_rc" != 0 ] && { [ -z "${2:-}" ] || [ "$h63_rc" = "$2" ]; } && h63_nothing; } || { h63_ng "${1} (rc=${h63_rc})"; }
}
git -C "$H63M" init -q -b main && printf 'ios/accounts.local.json\n' > "$H63M/.gitignore" && : > "$H63M/ios/.keep" \
  && git -C "$H63M" add -A && git -C "$H63M" -c user.name=selftest -c user.email=selftest@example.invalid commit -q -m init || { echo "  NG H-063: 偽の checkout を作れない"; exit 1; }
# 一時ファイルは STATE_DIR の下だけ（ios/ の中は .gitignore に当たらない）
grep -E '^tmp=\$\(mktemp -d "\$STATE_DIR/' "$H63X" >/dev/null || { h63_ng "一時ディレクトリが STATE_DIR の下でない"; }
# 正常
h63_reset; h63_run
{ [ "$h63_rc" = 0 ] && python3 -I "$H63/chk.py" full "$H63/out" "$H63/err" "$H63O" && [ -z "$(ls -A "$H63S")" ] && [ "$(sort "$H63/calls" | tr '\n' ' ')" = "stamp-cruise-adult1 stamp-cruise-adult2 stamp-cruise-supabase-publishable " ] \
  && [ "$(cat "$H63/out")" = "作った: ios/accounts.local.json" ] && [ ! -s "$H63/err" ]; } || { h63_ng "正常（形・権限・出力・一時ファイル）(rc=${h63_rc})"; }
# 値がコマンド引数に出ない（python3 の記録役が呼ばれ、記録した引数に偽の値が無い）
{ [ -s "$H63/args" ] && python3 -I "$H63/chk.py" leak "$H63/args" /dev/null "$H63O"; } || { h63_ng "python3 の引数に値が出た、または記録役が呼ばれない"; }
# メール 2 つと公開用キーは前後の空白を除いて書き、パスワードは変えない
h63_reset; H63_A1U='  papa@example.invalid '; H63_A2U=$'\tmama@example.invalid  '; H63_KEY='  sb_publishable_FAKEKEY0001 '; H63_A2P='  pw with edge spaces  '; export H63_A1U H63_A2U H63_KEY H63_A2P; h63_run
{ [ "$h63_rc" = 0 ] && python3 -I "$H63/chk.py" full "$H63/out" "$H63/err" "$H63O"; } || { h63_ng "前後の空白（メール・キーは除き、パスワードは保つ）(rc=${h63_rc})"; }
# release.env に行が無いとき、呼び出し元の SUPABASE_PROJECT_REF を使わない。行があれば release.env が勝つ
h63_reset; printf '# no ref\n' > "$H63M/config/release.env"; H63_ENVREF=envref0000000000000; h63_run; h63_expect_fail "環境変数の SUPABASE_PROJECT_REF が残る"
h63_reset; H63_ENVREF=envref0000000000000; h63_run
{ [ "$h63_rc" = 0 ] && python3 -I "$H63/chk.py" full "$H63/out" "$H63/err" "$H63O"; } || { h63_ng "release.env の SUPABASE_PROJECT_REF が環境変数に負ける (rc=${h63_rc})"; }
# 公開用キーが anon の JWT なら通る（service_role の拒否が広すぎないこと）
h63_jwt() { python3 -I -c 'import base64,json,sys;b=lambda d:base64.urlsafe_b64encode(json.dumps(d).encode()).rstrip(b"=").decode();print(b({"alg":"HS256"})+"."+b({"role":sys.argv[1]})+".sig")' "$1"; }
h63_reset; H63_KEY=$(h63_jwt anon); export H63_KEY; h63_run
{ [ "$h63_rc" = 0 ] && python3 -I "$H63/chk.py" full "$H63/out" "$H63/err" "$H63O"; } || { h63_ng "anon の JWT は通る (rc=${h63_rc})"; }
# 3 件のどれが未登録でも失敗。既存のファイルは変わらない
for svc in stamp-cruise-adult1 stamp-cruise-adult2 stamp-cruise-supabase-publishable; do
  h63_reset; H63_MISSING=$svc; export H63_MISSING; h63_run; h63_expect_fail "未登録 ${svc}" 5
  h63_reset; H63_MISSING=$svc; export H63_MISSING; printf 'SENTINEL\n' > "$H63O"; h63_run
  { [ "$h63_rc" != 0 ] && [ "$(cat "$H63O")" = SENTINEL ] && [ -z "$(ls -A "$H63S")" ]; } || { h63_ng "未登録 ${svc} で既存のファイルが変わった/一時ファイルが残った"; }
done
# 検査で落ちる値（書く前に失敗。既存のファイルは変わらず、値は出ない）
h63_bad() {  # $1=名前 $2..=VAR=値 の代入
  local name=$1; shift; h63_reset; local kv; for kv in "$@"; do export "$kv"; done
  printf 'SENTINEL\n' > "$H63O"; h63_run
  { [ "$h63_rc" != 0 ] && [ "$(cat "$H63O")" = SENTINEL ] && [ -z "$(ls -A "$H63S")" ] && python3 -I "$H63/chk.py" leak "$H63/out" "$H63/err" "$H63O"; } || { h63_ng "${name} (rc=${h63_rc})"; }
}
h63_bad "同じメール" H63_A2U=papa@example.invalid
h63_bad "大文字小文字だけ違うメール" H63_A2U=PAPA@Example.Invalid
h63_bad "前後の空白だけ違うメール" "H63_A2U= papa@example.invalid "
h63_bad "空の adult1 メール" H63_A1U=
h63_bad "空の adult2 メール" H63_A2U=
h63_bad "空白だけのメール" "H63_A1U=  "
h63_bad "空の公開用キー" H63_KEY=
h63_bad "空白だけの公開用キー" "H63_KEY=   "
h63_bad "空白だけのパスワード" "H63_A2P=  "
h63_bad "sb_secret_ のキー" H63_KEY=sb_secret_FAKE0123456789
h63_bad "service_role の JWT" "H63_KEY=$(h63_jwt service_role)"
h63_bad "許可外の形のキー" H63_KEY=fake-publishable-key-0001
h63_bad "sb_publishable_ だけのキー" H63_KEY=sb_publishable_
h63_bad "読めない JWT" H63_KEY=aaa.bbb.ccc
h63_bad "role の無い JWT" "H63_KEY=$(h63_jwt anon | python3 -I -c 'import sys,base64,json;h,p,s=sys.stdin.read().strip().split(".");b=lambda d:base64.urlsafe_b64encode(json.dumps(d).encode()).rstrip(b"=").decode();print(h+"."+b({"iss":"x"})+"."+s)')"
h63_reset; printf 'SUPABASE_PROJECT_REF=""\n' > "$H63M/config/release.env"; h63_run; h63_expect_fail "空の SUPABASE_PROJECT_REF"
# 公開用キーの文字の種類（sb_publishable_ の後ろは英数字と - と _ だけ。JWT は 3 つとも空でない base64url の文字だけ）
h63_bad "空白の混じる publishable キー" "H63_KEY=sb_publishable_ab cd"
h63_bad "記号の混じる publishable キー" 'H63_KEY=sb_publishable_a$b!'
h63_bad "空の区間がある JWT" "H63_KEY=aaa..ccc"
h63_bad "区間に空白がある JWT" "H63_KEY=$(h63_jwt anon | sed 's/\.sig$/.s g/')"
h63_bad "署名に記号がある JWT" "H63_KEY=$(h63_jwt anon)!"
# 止まる文に直す先の登録名がある
h63_reset; H63_A1U=; export H63_A1U; h63_run
grep -q 'setup-keychain stamp-cruise-adult1' "$H63/err" || h63_ng "空のメールの文に adult1 の登録名が無い"
h63_reset; H63_A2U=papa@example.invalid; export H63_A2U; h63_run
{ grep -q 'stamp-cruise-adult1' "$H63/err" && grep -q 'stamp-cruise-adult2' "$H63/err"; } || h63_ng "同じメールの文に 2 つの登録名が無い"
# 偽の get-credentials が無いとき、本物に届かず失敗する
h63_reset; H63_PATHB="$H63/empty"; export H63_PATHB; h63_run; h63_expect_fail "偽の get-credentials が無い" 5; h63_noread "偽の get-credentials が無い"
unset H63_PATHB
# 既存のファイルは新しい内容と権限 600 に置き換わる
h63_reset; printf 'OLD\n' > "$H63O"; chmod 644 "$H63O"; h63_run
{ [ "$h63_rc" = 0 ] && python3 -I "$H63/chk.py" full "$H63/out" "$H63/err" "$H63O" && ! grep -q OLD "$H63O"; } || h63_ng "既存のファイルの置き換え (rc=${h63_rc})"
# 書き込みの失敗・置き換えの失敗・release.env が無い/読めない: 一時ファイルが残らず、既存のファイルは変わらない
h63_fail_keep() {  # $1=名前 $2=期待する終了コード。事前に SENTINEL を置いてから呼ぶ
  { [ "$h63_rc" = "$2" ] && [ "$(cat "$H63O")" = SENTINEL ] && [ -z "$(ls -A "$H63S")" ] && python3 -I "$H63/chk.py" leak "$H63/out" "$H63/err" "$H63O"; } || h63_ng "${1} (rc=${h63_rc})"
}
h63_reset; printf 'SENTINEL\n' > "$H63O"; H63_PYFAIL=1; export H63_PYFAIL; h63_run; h63_fail_keep "書き込みの失敗" 6
h63_reset; printf 'SENTINEL\n' > "$H63O"; H63_MVFAIL=1; export H63_MVFAIL; h63_run; h63_fail_keep "置き換え（mv）の失敗" 6
h63_reset; printf 'SENTINEL\n' > "$H63O"; rm -f "$H63M/config/release.env"; h63_run; h63_fail_keep "release.env が無い" 3; h63_noread "release.env が無い"
grep -q 'REFUSED' "$H63/err" || h63_ng "release.env が無いとき REFUSED の形で止まらない"
h63_reset; printf 'SENTINEL\n' > "$H63O"; chmod 000 "$H63M/config/release.env"; h63_run; h63_fail_keep "release.env が読めない" 3; h63_noread "release.env が読めない"
h63_reset
# PMO が打つ形（引数なしで 1 回）をガードが判定する。ガードの判定だけを調べ、実行はしない
expect_pmo allow "scripts/pmo/make-accounts.sh"; expect_pmo allow "./scripts/pmo/make-accounts.sh"
expect block "scripts/pmo/make-accounts.sh"; expect block "./scripts/pmo/make-accounts.sh"
# 書き先の検査: 偽の get-credentials が 1 度も呼ばれない
h63_reset; : > "$H63M/.gitignore"; h63_run; h63_expect_fail "ignore されていない" 3; h63_noread "ignore されていない"
grep -q '.gitignore に足して' "$H63/err" || { h63_ng "ignore なしの文に次にすることが無い"; }
h63_reset; H63_GITFAIL=1; export H63_GITFAIL; h63_run; h63_expect_fail "check-ignore の git 失敗" 3; h63_noread "check-ignore の git 失敗"
grep -q 'check-ignore が失敗' "$H63/err" && ! grep -q '.gitignore に入っていない' "$H63/err" || { h63_ng "git の失敗と ignore なしを同じ文にした"; }
unset H63_GITFAIL
h63_reset; printf 'x\n' > "$H63O"; git -C "$H63M" add -f ios/accounts.local.json && git -C "$H63M" -c user.name=selftest -c user.email=selftest@example.invalid commit -q -m tracked2
: > "$H63M/.gitignore"; h63_run
{ [ "$h63_rc" = 3 ] && [ ! -s "$H63/calls" ] && grep -q '追跡されている' "$H63/err" && grep -q 'git rm --cached' "$H63/err"; } || { h63_ng "追跡済み（ignore なしでも追跡の文）(rc=${h63_rc})"; }
git -C "$H63M" rm -q --cached ios/accounts.local.json && git -C "$H63M" -c user.name=selftest -c user.email=selftest@example.invalid commit -q -m untrack2
h63_reset; printf 'x\n' > "$H63O"; git -C "$H63M" add -f ios/accounts.local.json && git -C "$H63M" -c user.name=selftest -c user.email=selftest@example.invalid commit -q -m tracked
h63_run; { [ "$h63_rc" = 3 ] && [ "$(cat "$H63O")" = x ] && [ ! -s "$H63/calls" ]; } || { h63_ng "追跡済み (rc=${h63_rc})"; }
git -C "$H63M" rm -q --cached ios/accounts.local.json && git -C "$H63M" -c user.name=selftest -c user.email=selftest@example.invalid commit -q -m untrack
h63_reset; printf 'TARGET\n' > "$H63/target"; ln -s "$H63/target" "$H63O"; h63_run
{ [ "$h63_rc" = 3 ] && [ -L "$H63O" ] && [ "$(cat "$H63/target")" = TARGET ] && [ ! -s "$H63/calls" ]; } || { h63_ng "シンボリックリンク (rc=${h63_rc})"; }
h63_reset; mv "$H63M/ios" "$H63M/ios.off"; h63_run; { [ "$h63_rc" = 3 ] && [ ! -s "$H63/calls" ]; } || { h63_ng "ios/ が無い (rc=${h63_rc}) $(head -c 300 "$H63/err")"; }
h63_reset
# 実行場所: main 以外のブランチ・別の場所・引数あり
git -C "$H63M" switch -q -c other; h63_run; h63_expect_fail "main 以外のブランチ" 3; h63_noread "main 以外のブランチ"
h63_reset; H63_CWD=$ROOT h63_run; h63_expect_fail "別の場所からの実行" 3; h63_noread "別の場所からの実行"
h63_reset; h63_run extra; h63_expect_fail "引数あり" 2; h63_noread "引数あり"
unset H63_REF H63_MISSING H63_A1U H63_A2U H63_A1P H63_A2P H63_KEY H63_CWD H63_ENVREF H63_GITFAIL
# 関数が定義より前に呼ばれていないこと（未定義の呼び出しは command not found になるだけで、検査が何も確かめないまま通るため）
undef_hits=$(python3 -I -c '
import re, sys
L = open(sys.argv[1], encoding="utf-8").read().split("\n")
defs = {}
for i, l in enumerate(L, 1):
    m = re.match(r"^\s*([A-Za-z_][A-Za-z0-9_]*)\(\)\s*\{", l)
    if m and m.group(1) not in defs:
        defs[m.group(1)] = i
for n, d in defs.items():
    for i, l in enumerate(L[:d - 1], 1):
        code = l.split("  #")[0]
        if not code.lstrip().startswith("#") and re.search(r"(^|[;&|({]\s*|^\s+)" + re.escape(n) + r"(\s|;|$|\))", code):
            print(n + " は " + str(d) + " 行で定義、" + str(i) + " 行で先に呼ばれている"); break
' "$ROOT/scripts/verify/harness-selftest.sh")
[ -z "$undef_hits" ] || { echo "  NG H-063 lint: ${undef_hits}"; fail=1; }
[ "$fail" = 0 ] && echo "  make-accounts self-test: ok"
fail=$(( h63_outer_fail || fail ))
# 独自 lint: bash で変数の直後に全角文字が続くと変数名の一部と解釈され unbound variable になる
hits=$(find "$ROOT/scripts" -name '*.sh' -exec perl -CSD -ne 'print "$ARGV:$.: $_" if /\$([A-Za-z_][A-Za-z0-9_]*|[*@#?])[^\x00-\x7F]/' {} +)
if [ -n "$hits" ]; then echo "$hits" | head -5; echo "  NG lint: 変数の直後に全角文字。\${var} の形で囲む"; fail=1; fi
# 監査チェックリストと org.md の役割が揃っているか（役割名の存在だけ）
for r in PMO PdM Auditor "QA PM"; do grep -q "$r" "$ROOT/docs/org.md" || { echo "  NG org.md に $r が無い"; fail=1; }; done
# user 待ちで全体を止めない（D-034）: 旧文言が戻らず、新しい決まりが残っているか
PMO_SKILL="$ROOT/.claude/skills/pmo/SKILL.md"; PDM_SKILL="$ROOT/.claude/skills/pdm/SKILL.md"; ORG="$ROOT/docs/org.md"
for s in "6 で user に聞く" "新しい発注を止めて 6" "推奨案つきで user に質問する"; do
  ! grep -qF "$s" "$PMO_SKILL" "$PDM_SKILL" "$ORG" || { echo "  NG D-034: 旧文言が残っている: ${s}"; fail=1; }
done
for s in AskUserQuestion D-034; do grep -qF "$s" "$PMO_SKILL" || { echo "  NG pmo/SKILL.md に ${s} が無い"; fail=1; }; done
grep -qF D-034 "$ORG" || { echo "  NG org.md に D-034 が無い"; fail=1; }
[ $fail = 0 ] && echo "harness self-test: ok" || { echo "harness self-test: FAIL"; exit 1; }
