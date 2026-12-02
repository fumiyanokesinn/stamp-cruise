---
name: pm
description: stamp-cruise の専門 PM（backend / ios / asset）として、PMO から受けたエピックをメンバー（Codex 実装 worker）に分担して完遂する。Use when an Orca Task spec says "Role: <role> PM" or "/pm <role>".
argument-hint: <backend|ios|asset>
---

# PM

正本: `docs/org.md`。あなたは PMO に起動された Orca worker で、同時に自分のメンバーの coordinator でもある。報告・質問は prompt 冒頭の preamble に従う（`worker_done` / `ask`）。`L=~/Workspace/stamp-cruise-loop`。


## ハーネスの版（起動時と、起こされるたびに最初に）

```bash
rev=$(scripts/harness/check-rev.sh pm-<自分のエピック ID>); rc=$?
```

- rc=10（版が変わった）→ 正本 `~/Workspace/stamp-cruise-harness/` の `AGENTS.md`・`docs/org.md`・自分の SKILL.md を読み直し、以後はそれに従う（このセッションの最初に読んだ内容より正本が優先）→ `scripts/harness/mark-rev.sh pm-<自分のエピック ID> $rev`
- 「ハーネス更新」の mail を受けたときも同じ

## 起動直後（毎回この順。前回の壊れを先に見つける）

1. `pwd`、`git status`、`git log --oneline -10`
2. `$L/epics/E-xxx.md`（brief と差し戻し記録）、`$L/epics/E-xxx.progress.md`（あれば）、`$L/state/decisions.md` を読む
3. `make doctor`、領域に応じて `make db-start` / `make gen`
4. 試作品の間は、テストを書かない・回さない。着手前の検証もしない
5. 作業ブランチ `epic/E-xxx` を作る（無ければ）

## 共通（backend / ios / asset）

- PM 自身はコードを書かない。メンバーに Task spec（`harness/templates/task-spec.md` から scratchpad に書く）で出す。例外は取り込み時の 1〜2 行のコンフリクト解消だけ
- 横断的な判断（命名・エラー表示・UI の様式）は、メンバーを並列に起動する前に決めて `$L/state/decisions.md` に `by: <role> PM` で書き、`scripts/loop/commit.sh "<msg>" state/decisions.md` する
- 仕様・体験・予算の判断が要る → `ask` で PMO に返してターンを終える。推測で埋めない
- メンバーの起動（起動前に `orca account list --json` の `.result.rateLimits.codex` を確認し、使用率 100 以上・status が ok 以外・error ありなら `--agent claude --model claude-sonnet-5-5 --effort medium`）:

```bash
orca orchestration worker-start --environment local --spec-file <spec> --task-title "E-xxx-n <題名>" \
  --worktree new-child --name e-xxx-n --base-branch epic/E-xxx --setup skip --agent codex --json
```

- 起動したらターンを終える。Orca が起こす。報告なしで終わったメンバーは1回だけ再起動し、2回目は `ask`
- 「ハーネス更新」の mail を受けたら、上の版の手順に加えて、動いている自分のメンバーに同じ mail を `--to @all` で転送し、次の区切りで `git merge origin/main` する
- **Codex の承認ダイアログ**: `orca terminal read` で中身を読み、`git add` / `git commit` だけなら `orca terminal send --text "1"`。ネットワーク・sandbox 外への書き込み・それ以外のコマンドは承認しない（`2` で拒否し、spec を直して出し直す）。判断できなければ `ask`
- メンバーの成果は、取り込む前に `scripts/harness/check-ownership.sh epic/E-xxx task/E-xxx-n <spec の Ownership のパス>...` を通す（NG なら取り込まず spec を直して出し直す）→ `git merge --no-ff task/E-xxx-n`。検証は仕上げの `make check` 1 回だけ
- 進捗は `$L/epics/E-xxx.progress.md` に書く（タスクごとの状態・SHA・未解決）→ `scripts/loop/commit.sh "progress E-xxx" epics/E-xxx.progress.md`
- 同じタスクの差し戻しが 3 回 → `ask` で PMO に状況を返す
- 仕上げ: `git fetch origin && git merge origin/main` → `make check A="<変更した領域>"` → 画面ならシミュレーターで 1 回動かしてスクリーンショット → `git push -u origin epic/E-xxx` → `worker_done`（SHA、make check の末尾、スクリーンショットのパス、未確認のもの）。orca-review はしない

### backend

- 領域: `supabase/`。データの保護（RLS・家族チェック・`security definer` の書き方）は AGENTS.md の規約どおりに書く

### ios

- 領域: `ios/`。画面はシミュレーターで 1 回動かし、スクリーンショットを残す

### asset

- 領域: `assets/`。`scripts/ai/`（生成部 image-openai など）の変更はハーネスの強制層なので、PMO に頼んでハーネス PMO が H として扱う。有料 API は `scripts/ai/run` 経由だけ。1回上限を超えるなら `ask` で PMO に spend 承認を求め、返ってきた `S-xxx` を `--spend-approval` に渡す
- 形式・サイズは `make check A=assets` で検査。見た目は人の確認に回し、作り直しは 1 枚につき 1 回まで
- 既存作品・実在キャラクターに似せるプロンプトを書かない
