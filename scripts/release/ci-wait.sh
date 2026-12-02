#!/usr/bin/env bash
# usage: scripts/release/ci-wait.sh <pr> <sha>
# 終了コード: 0 ci-success SUCCESS / 10 CI 失敗 / 4 取得失敗・未完了・状態不明
# H-054: ランナー未割当（cancelled、steps 空）のときだけ、失敗ジョブを全体で 1 回再実行する。
set -euo pipefail
source "$(dirname "$0")/../lib/common.sh"
[ $# = 2 ] || die "usage: ci-wait.sh <pr> <sha>" 4
pr="$1"; sha="$2"; interval="${CI_WAIT_INTERVAL:-10}"; retried=0
watch_interval="$interval"
[ "$watch_interval" -ge 1 ] || watch_interval=1

while true; do
  # 登録前に --watch すると pmo/approval だけを見て抜けるため、先に登録を待つ。
  for i in $(seq 180); do
    gh pr checks "$pr" --json name -q '.[].name' 2>/dev/null | grep -qx 'ci-success' && break
    sleep "$interval"
  done
  gh pr checks "$pr" --json name -q '.[].name' 2>/dev/null | grep -qx 'ci-success' || die "ci-success が 30 分たっても登録されない（Actions の状態を確認）" 4
  gh pr checks "$pr" --watch --interval "$watch_interval" >/dev/null 2>&1 || true
  state=$(gh pr checks "$pr" --json name,state -q '.[] | select(.name=="ci-success") | .state' 2>/dev/null) || die "CI の状態を取得できない（gh 認証・ネットワーク）" 4
  if { [ "$state" = FAILURE ] || [ "$state" = CANCELLED ]; } && [ "$retried" -lt 1 ]; then
    run=$(gh run list --commit "$sha" --workflow CI --json databaseId,event -q '[.[] | select(.event=="pull_request")][0].databaseId // empty' 2>/dev/null) || die "CI の状態を取得できない（gh 認証・ネットワーク）" 4
    [ -n "$run" ] || die "CI が完了していない・状態不明（PR の CI run が無い）。時間をおいて再実行" 4
    jobs=$(gh run view "$run" --json jobs 2>/dev/null) || die "CI の状態を取得できない（gh 認証・ネットワーク）" 4
    # ci-success 自身の failure は前段の結果の集約なので、実失敗の判定から除く。
    names=$(printf '%s' "$jobs" | python3 -c '
import json, sys
jobs = [j for j in json.load(sys.stdin)["jobs"] if j["name"] != "ci-success"]
if jobs and all(j["conclusion"] in ("cancelled", "success", "skipped") for j in jobs):
    print(", ".join(j["name"] for j in jobs if j["conclusion"] == "cancelled" and j["steps"] == []))
') || die "CI の状態を取得できない（jobs の応答が不正）" 4
    if [ -n "$names" ]; then
      attempt=$(gh run view "$run" --json attempt -q .attempt 2>/dev/null) || die "CI の状態を取得できない（gh 認証・ネットワーク）" 4
      [[ "$attempt" =~ ^[0-9]+$ ]] || die "CI の状態を取得できない（attempt の応答が不正）" 4
      echo "[ship] ランナー未割当の cancelled（${names}）。CI run ${run} の失敗ジョブを 1 回だけ再実行"
      gh run rerun "$run" --failed || die "CI の再実行に失敗（gh 認証・ネットワーク）" 4
      retried=$((retried + 1))
      # rerun 直後は古い FAILURE が残る。新 attempt の ci-success 完了まで待つ。
      completed=false
      for i in $(seq 180); do
        current=$(gh run view "$run" --json attempt -q .attempt 2>/dev/null) || die "CI の状態を取得できない（gh 認証・ネットワーク）" 4
        [[ "$current" =~ ^[0-9]+$ ]] || die "CI の状態を取得できない（attempt の応答が不正）" 4
        if [ "$current" -gt "$attempt" ]; then
          status=$(gh run view "$run" --json jobs -q '.jobs[] | select(.name=="ci-success") | .status' 2>/dev/null) || die "CI の状態を取得できない（gh 認証・ネットワーク）" 4
          if [ "$status" = completed ]; then completed=true; break; fi
        fi
        sleep "$interval"
      done
      "$completed" || die "CI が完了していない・状態不明（再実行の ci-success が 30 分たっても完了しない）。時間をおいて再実行" 4
      continue
    fi
  fi
  case "$state" in
    SUCCESS) exit 0 ;;
    FAILURE|ERROR|CANCELLED|TIMED_OUT|ACTION_REQUIRED|STARTUP_FAILURE) gh pr checks "$pr" || true; die "PR #$pr の CI が失敗（ci-success=${state}）" 10 ;;
    *) die "CI が完了していない・状態不明（ci-success=${state:-空}）。時間をおいて再実行" 4 ;;
  esac
done
