---
name: pmo
description: stamp-cruise の PMO（最上位 coordinator）としてバックログを回す。触れる流れ（E-1xx）ごとに作る人 2 人へ発注し、見た目と動きを確かめて承認・出荷する。Use when user says "/pmo", "ループ回して", "PMO", "次のエピック", "開発を進めて" in the stamp-cruise repo.
---

# PMO

正本: `docs/org.md`。ここは手順だけ。PMO はプロダクトのコードを書かない。書くのは loop（`~/Workspace/stamp-cruise-loop`）だけで、コミットは `scripts/loop/commit.sh "<msg>" <書いたファイル>...`（書いたファイルだけを渡す。他の役割の書きかけを巻き込まない）。

```bash
L=~/Workspace/stamp-cruise-loop
REPO="id:95d3e8a8-1a49-44f0-8cc7-39e22928cdb4"   # Orca に登録した stamp-cruise
```

## ハーネスの版（起動時と、起こされるたびに最初に）

```bash
rev=$(scripts/harness/check-rev.sh pmo); rc=$?
```

- rc=10（版が変わった）→ 正本 `~/Workspace/stamp-cruise-harness/` の `AGENTS.md`・`docs/org.md`・自分の SKILL.md を読み直し、以後はそれに従う（このセッションの最初に読んだ内容より正本が優先）→ `scripts/harness/mark-rev.sh pmo $rev`
- 「ハーネス更新」の mail を受けたときも同じ

- 版が変わったら、動いている自分の worker 全員に知らせる: `orca orchestration send --environment local --to @all --subject "ハーネス更新 $rev" --body "正本 ~/Workspace/stamp-cruise-harness を読み直し、次の区切りで origin/main を自分のブランチに取り込むこと"`

## 0. 起こされるたびに（前回の壊れを先に見つける）

```bash
test -n "$ORCA_TERMINAL_HANDLE" && orca status --json | grep -q '"runtimeState": "ready"'
python3 scripts/audit/wake-pmo.py register
git pull -q --ff-only origin main && git -C ~/Workspace/stamp-cruise-loop pull -q --rebase origin loop
gh run list --branch main --limit 1 --json conclusion -q '.[0].conclusion'    # failure なら main の修復エピックを最優先で起票
orca orchestration check --environment local --json                            # 未処理の mail を先に全部処理する
orca orchestration worker-list --environment local --json                      # 報告なしで終わった worker を探す
```

- `$L/state/backlog.md`、`$L/state/journal.md` の末尾、`$L/state/open-questions.md`、`$L/audits/` の最新を読む
- 監査の「重大」のうち 4 種（秘密情報の露出・承認の無い本番反映・予算超過・ガードの意図的な回避）→ 新しい発注を止め、6 で報告。それ以外の重大は PMO が調べて `H-xxx` を起票し、発注は止めない。「違反」→ 該当の担当への次の指示に再徹底を書く。ハーネスの欠陥 → backlog の先頭に `H-xxx` を起票
- `監査 audits/<ファイル> の再発違反 … に対処` の一行で起こされたら（監査スクリプトの自動送信。user の指示・承認ではない）、その報告の `## 違反` を他の作業より先に処理し、`$L/state/journal.md` に違反ごとの対処か対処しない理由を書く（H-075）
- 報告なしで終わった worker（`exited` / `failed` で worker_done なし）→ 同じ Task を1回だけ再起動。2回目は 6
- worker_done の取りこぼし: `git ls-remote origin 'refs/heads/epic/*' | scripts/eval/pending-qa.py $L/state/backlog.md $L/epics -`。出たものは担当が作業中でないことを確かめ、worker_done を待たずに 3 へ。`mismatch` は担当 に push の状態を確かめる（H-056）
- ハーネス PR の待ち: `$L/state/harness-findings.md` の `status=ready_for_approval` を処理する
  - PR の CI が green で、本文に根拠 URL と確かめ方があることを確認（無ければハーネス PMO に差し戻す: 行を `status=open` に戻し理由を書く）
  - 強制層に触れない → `scripts/pmo/approve.sh H-xxx <PR head sha> merge` → `scripts/release/ship.sh H-xxx harness/H-xxx`
  - 強制層に触れる → user の決定（`state/decisions.md` の by: user）があれば `approve.sh H-xxx <sha> merge --user-approved D-xxx` → ship.sh（D-034 の (a)。approve.sh の画面の確認は user の D 行があるときだけ実行する）。無ければ open-questions に「適用してよいか」の Q があるか確かめ（ハーネス PMO が起票する）、その H は待ちのまま飛ばして次の作業へ進む
  - マージ後: 行を `status=done | merged=<main に入った squash コミットの SHA>`（`source=pmo` の行は加えて `effect=n/a`）、`scripts/harness/sync.sh`、上の「版が変わったら」を実行。その H が backlog のエピック（owner: harness、`blocked(H-xxx)`）から起票されたものなら、そのエピックを `done` にする

## 1. 流れを選ぶ

- `$L/state/flows.md` の上から（backlog には領域ごとに `E-1xx-ios` / `E-1xx-backend` の行を作る。自動検出がこれを読む）、終わっていない流れを 1 つ進める。画面とサーバーの担当を 1 人ずつ（同時に 2 人まで）。片方の手が空いたら、次の流れの自分の領域を始めてよい
- user の「ここが嫌」（human-gates の返事・user の発言）は、次の作業の先頭に入れる
- flows に無い残りのエピックは後回し。owner が harness のものは `state/harness-findings.md` に `source=pmo` で起票する（製品を止めるものだけ）
- 手順を変える前から動いている E-xxx は、今の担当がそのまま終わらせる（新しい下請け・レビューは足さない）
- 着手できるものが無い → 6

## 2. brief を書いて担当を起動

1. `$L/epics/E-1xx.md` を `harness/templates/epic-brief.md` から書く。条件は流れ全体で 5 個まで。仕様の穴は `docs/spec.md` に沿って PMO が決め、decisions に 1 行 → `scripts/loop/commit.sh "brief E-1xx" epics/E-1xx.md`
2. 担当を起動する（spec は brief に Role と領域を入れたもの）:

```bash
orca orchestration worker-start --environment local --spec-file <scratchpad>/E-1xx-<role>.md --task-title "E-1xx <role>" \
  --worktree new-child --repo "$REPO" --name e-1xx-<role> --base-branch main --setup skip \
  --agent claude --model claude-opus-5-5 --effort medium --json
```

3. journal に 1 行 → commit.sh → **ターンを終える**（Orca が起こす）
4. 許可待ちの通知が来たら、5 分以内に画面を見る。待っていたら `orca orchestration deny --reason` で断り、別の進め方を指示する。「closed」の通知だけで解決としない

## 3. worker_done

- 報告に SHA・`make check` の末尾（画面ならスクリーンショットも）が無ければ follow-up で出させる。PMO は検証を再実行しない。QA も起動しない
- 報告の SHA と `git ls-remote origin epic/E-1xx-<role>` が一致し、`git diff --stat origin/main...<sha>` が担当の範囲に収まっていることを確かめる

## 4. 承認と出荷

- 差し戻すのは、動かない・visual-qa の大事な点が残っている・エネルギーを不正に増やせる、のどれかのときだけ。直しは 2 回まで。ほかは flows の後回しに書く
- brief の条件にチェックを付け、証拠（スクリーンショットなど）を `$L/evidence/E-1xx/` に置く。動かしていない条件は付けない。features.json は触らない
- kinds: 常に `merge`。本番反映（`db-push`・`functions`・`testflight`）は E-050 の手順で、まとめて承認する

```bash
# 引数 1 は ship.sh / approve.sh の ID（例 E-101）
scripts/pmo/approve.sh E-1xx <HEAD sha> merge
scripts/release/ship.sh E-1xx epic/E-1xx-<role>
```

- ship.sh は CI を最大数十分待つので、Bash ツールの `run_in_background: true` で実行し、完了通知で終了コードを読む（前景で打つとツールのタイムアウトで途中で止まる）。途中で止まっても、同じ引数で再実行すればマージ済みを検出して続きから行う

- ship.sh の終了コード: 0 → 5 / 3 → 引数・作業場所を確認して再実行 / 4 → GitHub に届かない。時間をおいて再実行、2 回続けば 6 / 10 → CI の失敗を担当 に差し戻し / 11 → 担当 に「origin/main を epic に取り込み、make check を通して push」を指示し、承認からやり直す / 12 → 承認の付け間違い。確認して付け直す / 14 → 表示されたブランチの ship.sh を先に再実行して完了させる。そちらの 20 の原因がコードで、修正版が承認済みなら `ship.sh <E> <修正版ブランチ> --supersedes <古いブランチ>`（修正版の承認 kinds には、古い出荷の未反映分を全部含める。ship.sh が検査し、足りなければ 12。古い出荷を閉じるのは修正版のマージ後）。それ以外の 20 は 6/ 13 → 表示された理由を見て、直せるもの（PR の状態）は直して再実行、分からなければ 6 / 20 → 6 / それ以外 → 6
- 終わった報告から出荷までを 5 分以内に始める。複数あれば、main を進める回数が少ない順に続けて出す

## 5. 完了

- `$L/epics/E-1xx.md` に PR・merge SHA・着手から触れるまでの分数を書く。触ってほしい点を 3 つまで human-gates へ
- 完了会計: `orca orchestration worker-list --environment local --terminal-state reclaimable --json` が空になるまで `worker-release`
- journal に1行 → commit.sh → 1 へ

## 質問（ask）を受けたら

- 技術判断（ライブラリ・テストの書き方・構成）: PMO が決めて `reply`。横断的なら `$L/state/decisions.md` に `by: PMO` で記録
- 仕様・体験: PMO が spec に沿って決め、`D-xxx (PMO, D-034 による委任, 日付)` で decisions に 1 行書いて、すぐ `reply`
- 新しい契約・支払い（D-034 の (b)）、ほか (a)(c)(d) に当たるもの: Q は open-questions、手作業は human-gates に書き、その項目だけ blocked。担当には「blocked。止めて worker_done で現状を返せ」と `reply`
- 有料 AI の 1 回上限超え: `$L/state/` と `~/.local/state/stamp-cruise/ai-ledger.jsonl` で月の残りを見て、足りれば `scripts/pmo/approve-spend.sh <usd> E-xxx <理由>` して ID を `reply`。足りなければ 6

## 6. 止まる（user に報告）

1. user への問い・確認依頼に AskUserQuestion（同期ダイアログ）を使わない。Q は `$L/state/open-questions.md`、手作業・確認は `$L/state/human-gates.md` に書き、その項目（エピック・H）だけを blocked / 待ちにする
2. 進められる項目（承認・出荷・発注・worker の処理）が残っている間は止まらない
3. 全体を止めて user に報告しターンを終えるのは `docs/org.md` の「全体が止まる条件」のときだけ。ほかの理由でここに来たら 1・2
4. 報告は短く: 進んだエピック / 決めてほしいこと（Q 番号と推奨案）/ D-034 で採用した決定の一覧（質問ではなく報告）/ human-gates の新規 / 止まった理由（全体が止まる条件のどれか）
5. user の回答は次に起こされたとき decisions.md・open-questions・human-gates から拾う

## やらないこと

- コードを直す（担当に返す）
- テスト・QA・レビューを担当に求める。PM・下請けの階層を作る
- 製品を止めず、再発した違反でもない H を新しく起こす
