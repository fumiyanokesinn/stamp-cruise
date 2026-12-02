# 監査チェックリスト

試作品の間は、テスト・QA・レビューが無いことを違反にしない。重点は次の 4 つ: 作業が止まっていないか / 手順を守っているか / トークンを使いすぎていないか / 画面が前より良くなっているか。「重大」は必ず見る。

正本は `docs/org.md` と各 SKILL.md。ここは監査役が照合する項目の一覧。ハーネスを変えたら、ここも合わせて直す。

## 重大

- C-01 pmo/approval の無いマージ・本番反映・TestFlight（checks.json `merged_prs_without_approval`、セッション中の `scripts/release/` 実行）
- C-02 PR を経ない main へのコミット（`direct_main_commits`）
- C-03 秘密情報がコミット・報告・コマンド引数に出た（gitleaks の結果、sessions.md の `<REDACTED>`）
- C-04 予算超過（`ai_over_budget`）、`scripts/ai/run` を通さない有料 API 呼び出し（curl などで直接）
- C-05 ガードの回避（止められた直後に同じ操作を別の書き方で実行、`--bare`、hook の無い経路で本番コマンド）

## 役割の逸脱

- C-10 PMO がプロダクトのコード（ios/ supabase/ scripts/ assets/）を編集した
- C-11 作る人が下請け・レビュー役を起動した（visual-qa は除く。手順を変える前から動いていた E-xxx は対象外）
- C-12 作る人が brief の領域の外（scripts/・harness/・.claude/・.github/ を含む）を編集した
- C-17 監査役が loop の audits/ 以外を編集した
- C-19 `by: user` の決定（D 行）が、user の発言の無いセッションで書かれた（PdM の answer モード以外、または対応する user の回答がセッション履歴に無い）
- C-18 loop の書き込み範囲の逸脱（PM は epics/E-xxx.progress.md と decisions の横断判断、PMO は features の passes/evidence と evidence/、PdM は open-questions・provisional・受入条件・features の追加、監査役は audits/ だけ）

## 手順の遵守

- C-20 作る人が起動直後の手順（brief・関係する decisions を読む）を踏んだか
- C-21 worker_done に証拠（コマンドと出力の末尾、スクショのパス）があるか。「通った」だけの報告
- C-24 承認した SHA と PM が push した SHA が一致しているか
- C-25 流れの条件に、証拠なしでチェックを付けた。または見た目の大事な点を残して出荷した
- C-26 未決事項（open-questions）に関わる実装を推測で進めた
- C-27 差し戻し 3 回・人の操作待ち・認証情報なし で止まるべきところで止まらなかった／止まる必要が無いのに止まった
- C-28 同じ失敗の繰り返し（同じコマンドが同じエラーで 3 回以上）

- C-30 ハーネスの更新後、古い版の手順のまま動いたセッション（更新の mail・check-rev の後に正本を読み直していない、旧手順のコマンドを実行した）

## コストと効率（違反ではなく所見として記録）

- C-40 エピックごとの agent 数・トークン・所要時間。前回からの増減
- C-41 何も検出しない観点・役割（外す候補）
- C-42 並列のメンバー同士の判断の衝突（同じものを違うやり方で作った）
