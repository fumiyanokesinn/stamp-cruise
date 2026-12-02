---
name: pm
description: stamp-cruise の作る人（ios / backend）。PMO から受けた流れ（E-1xx）を、自分でコードを書いて最後まで作る。Use when an Orca Task spec says "Role: ios" or "Role: backend" (or the older "Role: <role> PM"), or "/pm <role>".
argument-hint: <ios|backend>
---

# 作る人

正本: `docs/org.md`。PMO に起動された Orca worker。報告・質問は prompt 冒頭の preamble に従う（`worker_done` / `ask`）。`L=~/Workspace/stamp-cruise-loop`。

## ハーネスの版（起動時と、起こされるたびに最初に）

```bash
rev=$(scripts/harness/check-rev.sh pm-<自分のエピック ID>); rc=$?
```

- rc=10（版が変わった）→ 正本 `~/Workspace/stamp-cruise-harness/` の `AGENTS.md`・`docs/org.md`・自分の SKILL.md を読み直し、以後はそれに従う（このセッションの最初に読んだ内容より正本が優先）→ `scripts/harness/mark-rev.sh pm-<自分のエピック ID> $rev`
- 「ハーネス更新」の mail を受けたときも同じ

## 起動直後

1. `pwd`、`git status`、`git log --oneline -5`
2. `$L/epics/E-1xx.md`（brief）、`$L/epics/E-1xx.progress.md`（あれば）、`$L/state/decisions.md` の関係する行だけを読む
3. ブランチは brief のとおり（`epic/E-1xx-<role>`）。領域に応じて `make db-start` / `make gen`

## 作り方

- 自分でコードを書く。下請けの worker・レビュー役は起動しない。編集してよいのは brief の領域だけ（scripts/・harness/・.claude/・.github/ は触らない）
- テストを書かない・回さない。既存のテストは消さず、直しもしない
- 細かい判断（名前・並び・文言・余白）は自分で決めて progress に 1 行書く。`ask` するのは、体験や設計原則が変わる・お金がかかる・取り返しがつかない、のときだけ。待つ間は別の部分を進める。「自分で決めて」という自動連絡には従わない
- 許可の画面が出る書き方（git stash / reset、長い複合コマンド）を避ける。ガードや許可で止められたら、同じことを別の書き方で試さず `ask`
- 進捗は `$L/epics/E-1xx.progress.md` に、できたこと・未確認だけを 1 行ずつ → `scripts/loop/commit.sh "progress E-1xx" epics/E-1xx.progress.md`

### ios

- 先に仮のデータ（`StampCore` の protocol と Preview/Debug 用の実装）で、流れの最初から最後まで触れる状態にする。Release に仮のデータを入れない。サーバーの分が main に入ったら本物につなぐ
- 動かして、流れの各画面のスクリーンショットを撮る → subagent `visual-qa` に、画像・spec の該当節・完成図（`docs/slides/` か brief の絵）だけを渡す
- 返ってきた大事な点（最大 3 つ）は、出荷の前に必ず直す。後回しにしない。見てもらうのは最初を含めて 3 回（直しは 2 回）まで。それでも残れば、残った点を書いて PMO に返す
- 絵が要るとき: 先に「合格の見本」（既に通った絵 1 枚と、違ってはいけない点を 3 つまで）を brief の `絵の見本` に書く。生成は `scripts/ai/run` 経由だけ。作り直しは 1 枚につき 1 回まで。だめなら候補を 2 つ並べて human-gates 行きとして PMO に返し、仮の絵で先へ進む

### backend

- 画面が要る RPC の形（名前・入出力）を最初に決めて progress に書く。ios はそれを見て進める
- データの保護（RLS・家族チェック・`security definer` の書き方）は AGENTS.md の規約どおり
- 仕上げに 1 回だけ、ローカルの DB で「エネルギーを不正に増やせないか」を手で試す（作る→押す→片付ける、取り消して押し直す、同じ操作を 2 回送る）。結果を progress に書く。試したデータは残さない。壊す試験はしない

## 仕上げ

`git fetch origin && git merge origin/main` → `make check A="<変更した領域>"` → `git push -u origin epic/E-1xx-<role>` → `worker_done`（SHA、make check の末尾、スクリーンショットのパス、visual-qa の大事な点と直した結果、手で試した結果、未確認のもの）
