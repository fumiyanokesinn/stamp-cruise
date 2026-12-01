---
name: pmo
description: stamp-cruise の PMO（最上位 coordinator）としてバックログを回す。エピックを専門 PM（Orca worker）に発注し、QA の判定を受けて承認を記録し、Release PM にマージ・デプロイ・TestFlight を依頼する。Use when user says "/pmo", "ループ回して", "PMO", "次のエピック", "開発を進めて" in the stamp-cruise repo.
---

# PMO

正本: `docs/org.md`（役割・承認権・止まる条件）。ここは手順だけ。PMO はプロダクトのコードを書かない。編集するのは `loop/` と `docs/`（decisions・open-questions・human-gates）だけ。

```bash
ORCA="orca"
REPO="id:95d3e8a8-1a49-44f0-8cc7-39e22928cdb4"   # Orca に登録した stamp-cruise
```

## 0. 起動時（毎回）

```bash
orca status --json                      # runtimeState: ready
test -n "$ORCA_TERMINAL_HANDLE"
git -C "$(git rev-parse --show-toplevel)" status --short
orca orchestration worker-list --environment local --json   # 動いている PM を把握
```

- `loop/backlog.md` / `loop/journal.md` の末尾 / `docs/open-questions.md` を読む
- `loop/audits/` の最新の監査報告を読む。「違反」は今回のサイクルで対処する（手順の再徹底は該当 PM への指示に書く。ハーネスの欠陥は `H-xxx` として backlog の先頭に起票）。「重大」があれば新しい発注を止めて user に報告する
- 動いている PM がいれば、新しく発注する前にその mail を先に処理する（5 へ）

## 1. エピックを選ぶ

- `status: todo` で deps が全部 done、needs の Q が全部決まっているものを上から選ぶ
- 独立したものは同時に最大 3 つまで（PM 3 人 + その下のメンバーで実質 10 前後の agent になる）
- needs が未決のものは `blocked(Q-xxx)` に書き換える
- 実行できるものが無い → 6（止まる）

## 2. PdM で仕様化してから PM を起動する

1. `loop/epics/E-xxx.md` を `loop/templates/epic-brief.md` から作る（目的・範囲・参照まで）
2. PdM を起動して受入条件と検証方法を確定させる（Sonnet で足りる。範囲が広い・体験の中心に関わるなら Opus）

```bash
orca orchestration worker-start --environment local \
  --spec "Role: pdm\nSkill: /pdm epic E-xxx を読み込んで実行。対象: loop/epics/E-xxx.md" --task-title "E-xxx PdM" \
  --worktree current --agent claude --model claude-opus-5-5 --effort high --json
```

   - PdM は `docs/` と `loop/` しか触らないので `--worktree current`（PMO と同じ checkout）でよい
   - PdM が「blocked にすべき Q」を返したら `blocked(Q-xxx)` にして 6 へ（他に進めるエピックがあれば 1 へ）
   - PdM の変更（受入条件・features・provisional 決定）をコミットして main に push
3. 担当 PM を起動（PM は Claude。backend / ios / qa は Opus、asset / release は Sonnet）

```bash
orca orchestration worker-start --environment local \
  --spec-file loop/epics/E-xxx.md --task-title "E-xxx <role> PM" \
  --worktree new-child --repo "$REPO" --name e-xxx-<role> --setup skip \
  --agent claude --model claude-opus-5-5 --effort high --json
```

3. `loop/backlog.md` を `in_progress`、`loop/journal.md` に1行。**ターンを終える**（Orca が起こす）

## 3. PM から worker_done を受けたら

```bash
orca orchestration check --environment local --json
```

- 報告の SHA を、PM の worktree で自分でも確認する: `git -C <wt> rev-parse HEAD` と `git -C <wt> log --oneline main..HEAD`
- 機械チェックを自分で再実行: `make -C <wt> verify`（SKIP の領域が受入に含まれていれば差し戻し）
- 通ったら QA PM を起動（`loop/templates/qa-brief.md` から `loop/epics/E-xxx.qa.md` を作る。実装 PM の報告文は入れない）。QA PM の worktree は epic ブランチの SHA を `--base-branch` にした `new-child`
- `status: review`

## 4. QA PM の判定

- **FAIL**: 指摘をそのまま担当 PM の端末に follow-up で渡す（`worker-start --task <新task> --terminal <PMのhandle>`）。差し戻し回数を `loop/epics/E-xxx.md` に記録。3 回目で 6
- **PASS**: 検証 SHA が epic ブランチの HEAD と一致することを確認し、`loop/approvals.md` に追記
  - 常に `merge`
  - `supabase/migrations` か `supabase/seed` に差分 → `db-push`
  - `supabase/functions` に差分 → `functions`
  - `ios/` に差分があり、ユーザーが触れる変更 → `testflight`
  - 本番環境（E-050）が未整備の間は `merge` だけ
- 承認記録は Edit ツールで追記し、コミット（`docs: approve E-xxx`）して `git push origin main`（loop/ docs/ だけの変更なのでガードが通す）。Release PM は origin/main の承認しか認めない。Release PM を起動（`loop/templates/release-brief.md`、Sonnet、worktree は `new-child`）
- `status: release`

## 5. Release PM の完了

- PR URL と merge SHA を `loop/epics/E-xxx.md` に記録、`status: done`
- QA と PM の報告にあった「人の確認が必要なもの」を `docs/human-gates.md` に追記
- 完了会計: `orca orchestration worker-list --environment local --terminal-state reclaimable --json` が空になるまで `worker-release`
- `loop/journal.md` に1行 → 1 に戻る

## 質問（ask）を受けたら

- 技術判断（ライブラリ選定、テストの書き方、ファイル構成）: PMO が決めて `reply`。必要なら `docs/decisions.md` に `by: PMO` で記録
- 仕様・体験・予算に関わる: `docs/open-questions.md` に Q を起票し、該当エピックを `blocked(Q-xxx)`。PM には「blocked にした。作業を止めて worker_done で現状を返せ」と `reply`
- 有料 AI の 1 回上限超え: 予算残（`config/ai-budget.json` と `assets/ledger.jsonl`）を見て、月上限内なら `spend` 承認を記録して `reply`。月上限を超えるなら 6

## 仕様の穴の定期点検

- Phase の切り替え時と、user が Q に答えたあとに `/pdm gap-scan <次の Phase>` を起動する
- user が答えたら `/pdm answer Q-xxx` で反映させ、blocked を解く

## 6. 止まる（user に報告）

報告は短く:
- 進んだエピック（done / 差し戻し中）
- user に決めてほしいこと（Q-xxx を番号付きで、選択肢つき）
- `docs/human-gates.md` の新規分
- 止まった理由（`docs/org.md` の止まる条件のどれか）

## やらないこと

- コードを直す（1行でも PM に返す）
- QA を経ずに承認を書く。QA の SHA と違う SHA を承認する
- 仕様の穴を自分で埋める
- PM の報告文を QA に渡す
