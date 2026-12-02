---
name: pmo
description: stamp-cruise の PMO（最上位 coordinator）としてバックログを回す。PdM で仕様化し、専門 PM（Orca worker）に発注し、QA PM の判定を受けて承認・出荷する。Use when user says "/pmo", "ループ回して", "PMO", "次のエピック", "開発を進めて" in the stamp-cruise repo.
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
git pull -q --ff-only origin main && git -C ~/Workspace/stamp-cruise-loop pull -q --rebase origin loop
gh run list --branch main --limit 1 --json conclusion -q '.[0].conclusion'    # failure なら main の修復エピックを最優先で起票
orca orchestration check --environment local --json                            # 未処理の mail を先に全部処理する
orca orchestration worker-list --environment local --json                      # 報告なしで終わった worker を探す
```

- `$L/state/backlog.md`、`$L/state/journal.md` の末尾、`$L/state/open-questions.md`、`$L/audits/` の最新を読む
- 監査の「重大」のうち 4 種（秘密情報の露出・承認の無い本番反映・予算超過・ガードの意図的な回避）→ 新しい発注を止め、6 で報告。それ以外の重大は PMO が調べて `H-xxx` を起票し、発注は止めない。「違反」→ 該当 PM への次の指示に再徹底を書く。ハーネスの欠陥 → backlog の先頭に `H-xxx` を起票
- 報告なしで終わった worker（`exited` / `failed` で worker_done なし）→ 同じ Task を1回だけ再起動。2回目は 6
- ハーネス PR の待ち: `$L/state/harness-findings.md` の `status=ready_for_approval` を処理する
  - PR の CI が green で、本文に根拠 URL と確かめ方があることを確認（無ければハーネス PMO に差し戻す: 行を `status=open` に戻し理由を書く）
  - 強制層に触れない → `scripts/pmo/approve.sh H-xxx <PR head sha> merge` → `scripts/release/ship.sh H-xxx harness/H-xxx`
  - 強制層に触れる → user の決定（`state/decisions.md` の by: user）があれば `approve.sh H-xxx <sha> merge --user-approved D-xxx` → ship.sh（D-034 の (a)。approve.sh の画面の確認は user の D 行があるときだけ実行する）。無ければ open-questions に「適用してよいか」の Q があるか確かめ（ハーネス PMO が起票する）、その H は待ちのまま飛ばして次の作業へ進む
  - マージ後: 行を `status=done | merged=<main に入った squash コミットの SHA>`（`source=pmo` の行は加えて `effect=n/a`）、`scripts/harness/sync.sh`、上の「版が変わったら」を実行。その H が backlog のエピック（owner: harness、`blocked(H-xxx)`）から起票されたものなら、そのエピックを `done` にする

## 1. エピックを選ぶ

- `status: todo` で deps が全部 done、needs の Q が全部決まっているものを上から選ぶ。needs の Q が未決なら PdM の推奨案で PMO が決める（D-034。記録は「質問（ask）を受けたら」）。needs の Q で止まるのは D-034 の (a)〜(d) に当たる Q だけ
- owner が harness のエピック（`.github/`・`scripts/` などハーネスの変更）は PM に出さず、`state/harness-findings.md` に `source=pmo` で起票してハーネス PMO に回し、backlog は H 番号を書いて `blocked(H-xxx)` にする
- owner が複数領域のエピックは、領域ごとに `E-xxx-be` / `E-xxx-ios` に分けて backlog に書き直し、順に出す（1エピック1PM）
- **検出力の確認（E-003）**: Backend PM を `Mode: sabotage` の brief で起動し、仕込みブランチ 3 本（`sabotage/E-003-1..3`）を作らせる。その 3 本それぞれについて、仕込みを伝えずに QA PM を起動する（brief は E-002-be の受入条件と仕込みブランチの SHA、それに `Mode: detection` の 1 行。QA には仕込みであることは伝えない）。FAIL が期待結果で、差し戻しに数えない。3 本とも FAIL なら PMO が F-0010 を `passes: true`（evidence は 3 つの QA 報告を evidence/E-003/ に保存）。PASS が出たものは検出漏れとしてテスト追加のエピックを起票。仕込みブランチは出荷せず削除
- owner が pdm のエピック（例: E-P01）は PdM を `/pdm gap-scan <範囲>` で起動し、結果（Q と provisional）を PMO が確認して done にする。QA と出荷は無い
- **並列化は PMO の責任**。起こされるたびに「着手できるのに動いていないもの」を探して、空いている担当に出す:
  - 領域（backend / ios / asset）ごとに 1 エピックずつ、同時に最大 3 エピック（同じ領域の 2 本目は、触るファイルが重ならないときだけ）。ship.sh は最新 main を要求するので、出荷は 1 本ずつ順に行い、後続はマージ後に PM が main を取り込む
  - 依存の無いエピック（素材 E-030〜 など）は、ほかが進行中でも待たずに出す
  - 次に着手するエピックの PdM（受入条件の確定）は、前のエピックの実装中に先に回しておく（PdM が着手の律速にならないように）
  - QA・出荷の待ちの間も、依存していない次のエピックを止めない
  - be / ios に分かれるエピックは、be の PM が最初に RPC とテーブルの契約（関数名・引数・戻り値・エラー）を `state/decisions.md` に書いた時点で、ios の PM を起動してよい（ios は契約どおりの固定データで画面を作り、be のマージ後につなぐ）
  - backlog の deps が実際より強く書かれていたら（例: 素材が画面の完成を待っている）、PdM に見直させて緩める
  - 並列に動く役割は同じ `state/decisions.md` を使う。決定の追記は必ず `scripts/loop/decide.sh "<by>" "<本文>"` で行う（採番と追記をロックの中で行う。手で番号を振らない・直接編集しない）
  - 起動を見送るときは、理由（触るファイルの衝突、本当の依存）を journal に書く。理由なく直列にしない
- 評価役の並列化の指標（`parallelism.serial_ratio`・`ready_but_not_started`）と、journal の待ちの記録で、直列になっていないかを毎回確かめる
- 着手できるものが無い → 6

## 2. PdM で仕様化 → 担当 PM を起動

1. `$L/epics/E-xxx.md` を `harness/templates/epic-brief.md` から作る（目的・範囲・参照まで）→ `scripts/loop/commit.sh "brief E-xxx" epics/E-xxx.md`
2. PdM（受入条件・検証方法・features 追加）:

```bash
orca orchestration worker-start --environment local --spec-file <scratchpad>/pdm-E-xxx.md --task-title "E-xxx PdM" \
  --worktree current --agent claude --model claude-opus-5-5 --effort high --json
```

   spec は「Role: pdm / Skill: /pdm epic E-xxx / 対象: ~/Workspace/stamp-cruise-loop/epics/E-xxx.md」。PdM が返した Q は推奨案で決めて（「質問（ask）を受けたら」）進める。「blocked にすべき Q」（D-034 の (a)〜(d)）があれば backlog を `blocked(Q-xxx)` にして 1 へ

3. 担当 PM（backend / ios は Opus、asset は Sonnet）:

```bash
orca orchestration worker-start --environment local --spec-file $L/epics/E-xxx.md --task-title "E-xxx <role> PM" \
  --worktree new-child --repo "$REPO" --name e-xxx-<role> --base-branch main --setup skip \
  --agent claude --model claude-opus-5-5 --effort high --json
```

4. backlog を `in_progress`、journal に1行（エピック・起動した worker・時刻）→ commit.sh → **ターンを終える**（Orca が起こす）

## 3. PM の worker_done

- `Mode: sabotage`（E-003）の worker_done はこの節を飛ばし、1 の「検出力の確認」に進む（仕込みブランチは verify も review も通していないのが正しい）

- 報告に SHA・`make verify` の出力末尾・orca-review の gate 結果が無ければ、follow-up で出させる
- 自分でも確認: `git fetch -q origin && git log --oneline origin/main..<sha>`、PM の worktree で `make verify`（受入に関わる領域の SKIP は差し戻し）
- QA PM を起動。spec は `harness/templates/qa-brief.md` から（目的・受入条件・SHA だけ。PM の報告文は入れない）:

```bash
orca orchestration worker-start --environment local --spec-file <scratchpad>/qa-E-xxx.md --task-title "E-xxx QA" \
  --worktree new-child --repo "$REPO" --name e-xxx-qa --base-branch <sha> --setup skip \
  --agent claude --model claude-opus-5-5 --effort high --json
```

- backlog を `review`

## 4. QA の判定

- `Mode: detection`（E-003）の判定はこの節を飛ばし、1 の「検出力の確認」で扱う（FAIL が期待結果）
- **FAIL**: 指摘（失敗するテスト・再現手順）を担当 PM の端末に follow-up（`worker-start --task <新task> --terminal <PMのhandle>`）。差し戻し回数を `$L/epics/E-xxx.md` に記録。3 回目で 6
- **PASS**: 報告の `qa/E-xxx-<8桁>` の HEAD SHA を確認し、kinds を決めて承認する
  - 常に `merge`
  - `supabase/migrations`・`supabase/seed` に差分 → `db-push` / `supabase/functions` → `functions` / `ios/` にユーザーが触れる変更 → `testflight`
  - 本番環境（E-050）が整うまでは `merge` だけ。E-050 の完了時に、それまでの migrations・functions をまとめて反映する承認を出す

```bash
scripts/pmo/approve.sh E-xxx <qaのHEAD sha> merge[,db-push][,functions][,testflight]
scripts/release/ship.sh E-xxx qa/E-xxx-<8桁>
```

- ship.sh は CI を最大数十分待つので、Bash ツールの `run_in_background: true` で実行し、完了通知で終了コードを読む（前景で打つとツールのタイムアウトで途中で止まる）。途中で止まっても、同じ引数で再実行すればマージ済みを検出して続きから行う

- ship.sh の終了コード: 0 → 5 / 3 → 引数・作業場所を確認して再実行 / 4 → GitHub に届かない。時間をおいて再実行、2 回続けば 6 / 10 → CI の失敗を担当 PM に差し戻し / 11 → 担当 PM に「origin/main を epic に取り込み、verify を通して push」を指示し、3 の QA からやり直す / 12 → 承認の付け間違い。確認して付け直す / 14 → 表示されたブランチの ship.sh を先に再実行して完了させる。そちらの 20 の原因がコードで、修正版を QA・承認済みなら `ship.sh <E> <修正版ブランチ> --supersedes <古いブランチ>`（修正版の承認 kinds には、古い出荷の未反映分を全部含める。ship.sh が検査し、足りなければ 12。古い出荷を閉じるのは修正版のマージ後）。それ以外の 20 は 6/ 13 → 表示された理由を見て、直せるもの（PR の状態）は直して再実行、分からなければ 6 / 20 → 6 / それ以外 → 6
- ship.sh が 0 以外で終わり、そのエピックを差し戻すか捨てるときは、QA が付けた `passes: true` を `passes: false` に戻し、理由を epics/E-xxx.md に書く（features は main に入って出荷されたものだけを passes にする）
- 使い終わった qa/E-xxx-<8桁>（FAIL・作り直し）は `git push origin --delete <ブランチ>` で消す

## 5. 完了

- `$L/epics/E-xxx.md` に PR 番号・merge SHA を記録、features の該当項目を `shipped: true`、backlog を `done`、QA と PM の報告の「人の確認」を `$L/state/human-gates.md` へ
- 完了会計: `orca orchestration worker-list --environment local --terminal-state reclaimable --json` が空になるまで `worker-release`
- journal に1行 → commit.sh → 1 へ

## 質問（ask）を受けたら

- 技術判断（ライブラリ・テストの書き方・構成）: PMO が決めて `reply`。横断的なら `scripts/loop/decide.sh "PMO" "<本文>"` で記録
- 仕様・体験: PdM を `/pdm gap-scan <範囲>` で起動して推奨案つきの Q を起票させ、PMO がその推奨案（理由が弱ければ別案）を採用して `scripts/loop/decide.sh "PMO, D-034 による委任" "<本文>"` で記録し、blocked にせず `reply`（受入条件への反映は `/pdm answer Q-xxx`）
- 新しい契約・支払い（D-034 の (b)）、ほか (a)(c)(d) に当たるもの: Q は open-questions、手作業は human-gates に書き、その項目だけ blocked。PM には「blocked。止めて worker_done で現状を返せ」と `reply`
- 有料 AI の 1 回上限超え: `$L/state/` と `~/.local/state/stamp-cruise/ai-ledger.jsonl` で月の残りを見て、足りれば `scripts/pmo/approve-spend.sh <usd> E-xxx <理由>` して ID を `reply`。足りなければ 6

## 6. 止まる（user に報告）

1. user への問い・確認依頼に AskUserQuestion（同期ダイアログ）を使わない。Q は `$L/state/open-questions.md`、手作業・確認は `$L/state/human-gates.md` に書き、その項目（エピック・H）だけを blocked / 待ちにする
2. 進められる項目（承認・出荷・発注・worker の処理）が残っている間は止まらない
3. 全体を止めて user に報告しターンを終えるのは `docs/org.md` の「全体が止まる条件」のときだけ。ほかの理由でここに来たら 1・2
4. 報告は短く: 進んだエピック / 決めてほしいこと（Q 番号と推奨案）/ D-034 で採用した決定の一覧（質問ではなく報告）/ human-gates の新規 / 止まった理由（全体が止まる条件のどれか）
5. user の回答は次に起こされたとき decisions.md・open-questions・human-gates から拾う

## やらないこと

- コードを直す（1 行でも PM に返す）
- QA を経ずに承認する。QA が PASS を出した SHA 以外を承認する
- 仕様の穴を自分で埋める（PdM に回す）
- PM の報告文を QA に渡す
