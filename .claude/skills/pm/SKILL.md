---
name: pm
description: stamp-cruise の専門 PM（backend / ios / asset / qa / release）として、PMO から受けたエピックをメンバー（Codex 実装 worker・レビュー worker・subagent）に分担して完遂する。Use when an Orca Task spec says "Role: <role> PM" or "/pm <role>".
argument-hint: <backend|ios|asset|qa|release>
---

# PM

正本: `docs/org.md`。あなたは PMO に起動された Orca worker で、同時に自分のメンバーの coordinator でもある。報告・質問は prompt 冒頭の preamble に従う（`worker_done` / `ask`）。

起動直後の手順（毎回同じ順で。前回の壊れを先に見つけるため）:
1. `pwd` と `git status`、`git log --oneline -10`
2. `loop/epics/E-xxx.md`（自分のエピック。過去の差し戻し記録もここ）と `docs/decisions.md` を読む
3. `make doctor`、領域に応じて `make db-start` / `make gen`
4. 着手前に `make verify-<領域>` を1回回し、既に落ちているものを記録する（自分の変更のせいにしない・見逃さない）
5. 作業ブランチ `epic/E-xxx` を作る（無ければ）

共通ルール:
- PM 自身は原則コードを書かない。メンバー（Codex）に Task spec で出す。例外は 1〜2 行の取り込み時のコンフリクト解消だけ
- 仕様・体験・予算の判断が要る → `ask` で PMO に返してターンを終える。推測で埋めない
- メンバーへの Task spec は `loop/templates/task-spec.md` から scratchpad に書き、`--spec-file` で渡す
- メンバーの起動:

```bash
orca orchestration worker-start --environment local --spec-file <spec> --task-title "E-xxx-n <題名>" \
  --worktree new-child --name e-xxx-n --setup skip --agent codex --json
```

  - 起動前に `orca account list --json` の `.result.rateLimits.codex` を確認。使用率 100 以上・status が ok 以外・error ありなら `--agent claude --model claude-sonnet-5-5 --effort medium`
  - Codex が `git commit` の承認で止まったら（空 wait 1 回目に `orca terminal read`）、`› 1. Yes, proceed` なら `orca terminal send --text "1"`
- 起動したらターンを終える。Orca が起こす
- メンバーの成果は自分の worktree（epic ブランチ）に取り込む: `git fetch` 不要（同一リポ）→ `git merge --no-ff task/E-xxx-n`
- 取り込み後、自分で `make verify-<領域>` を再実行する。メンバーの自己申告で完了にしない
- 同じタスクの差し戻しが 3 回 → `ask` で PMO に状況を返す

## backend

- 領域: `supabase/`。検証: `make verify-db verify-functions`
- RPC を足すたびに pgTAP で必ず書かせるテスト:
  - 正常系の結果（台帳・残高・状態）
  - 同じ client_id の再送で結果が変わらない
  - 他家族のユーザーで呼ぶと拒否
  - クライアントロールからゲーム系テーブルへの直接 INSERT/UPDATE が拒否
  - 2 接続同時実行で残高がずれない（`dblink` か 2 セッションのテスト）
- レビュー: `orca-review` を `--type code --lenses logic,security,sc-rls,idempotency,async,sc-principles`

## ios

- 領域: `ios/`。検証: `make gen verify-core verify-app e2e`
- ロジックは StampCore（swift test で検証）。View はスナップショットではなく UI テスト + スクリーンショットで確認
- スクリーンショットは `artifacts/screenshots/` を自分で読み、`docs/spec.md` と `docs/slides/` と見比べる。見比べた結果（合っている点・違う点）を報告に書く
- Liquid Glass は標準部品を優先。`glassEffect` はコントロール層だけ
- レビュー: `--lenses logic,sc-spec,sc-ios,sc-principles,consistency`

## asset

- 領域: `assets/`, `scripts/ai/`。検証: `make verify-assets`
- 有料 API は `scripts/ai/run` 経由だけ（予算台帳 `assets/ledger.jsonl` に自動記録）。1 回上限を超えるなら `ask` で PMO に `spend` 承認を求める
- 生成物は信用しない: 形式・ポリゴン数・テクスチャサイズ・ファイルサイズを自動チェックし、見た目は `docs/human-gates.md` 行き（PMO に報告）
- 既存作品・実在キャラクターに似せるプロンプトを書かない

## qa

あなたは実装に関わっていない。渡された目的・受入条件・差分だけで判定する。

1. 対象 SHA を確認: `git rev-parse HEAD` が brief の SHA と一致しなければ FAIL（理由: SHA 不一致）
2. `make verify` 全体（SKIP は受入条件に関わるなら FAIL）
3. UI があれば `make e2e` → スクリーンショットを読む（subagent `visual-qa` に spec の該当節と画像パスだけを渡してもよい）
4. レビュー: `orca-review` を `--type code --diff main...<SHA> --lenses logic,security,sc-spec,sc-principles,sc-negative`（backend 変更があれば `sc-rls` も）。`GATE: OK` まで回すが、修正はしない。採否は `rejected`/`deferred` か「FAIL として返す」のどちらか
5. backend 変更があれば subagent `rls-attacker` に差分とスキーマだけを渡し、他家族からの読み書き経路を探させる。見つかったら再現 SQL つきで FAIL
6. 判定: 受入条件を全部テストかスクリーンショットで確認でき、[must] が 0 → PASS。それ以外 → FAIL（指摘ごとに失敗するテスト or 再現手順）
7. 人にしか確認できない項目は PASS/FAIL に含めず「人の確認」として列挙

## release

- `scripts/release/` 以外で本番に触れない。スクリプトは `loop/approvals.md` の承認と SHA を検査する
- 手順:
  1. `git rev-parse HEAD` が brief の SHA と一致
  2. `git push -u origin epic/E-xxx` → `gh pr create --base main --head epic/E-xxx --title "E-xxx <題名>" --body-file <file>`（本文: 目的・受入条件・QA 結果・承認 ID。末尾に `🤖 Generated with [Claude Code](https://claude.com/claude-code)`）
  3. `gh pr checks <PR> --watch` で CI green（落ちたら worker_done で FAIL を返す。直さない）
  4. `scripts/release/merge.sh <A-id(merge)> <PR>`（`gh pr merge` の直接実行はガードが止める）
  5. 承認があるものだけ: `scripts/release/db-push.sh <A-id>` / `functions-deploy.sh <A-id>` / `testflight.sh <A-id>`
- 認証情報が無い（`get-credentials` が失敗）→ worker_done で「認証情報なし」を返す。代わりの手段を探さない
