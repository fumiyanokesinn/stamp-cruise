# H-016 (pmo) 画像生成の入口 scripts/ai/image-openai

- source: pmo（backlog E-030 / E-030-trial の deps）/ severity: high / 強制層: あり（scripts/ai/）
- 番号は評価役の H-016（トークン内訳）と重複するため、ブランチ・ファイルは `H-016-pmo` と書く

## 指摘
E-030（2D 素材）の生成部 `scripts/ai/image-openai` が無く、E-030-trial（お試し生成 2 枚）が止まっている。インターフェースは decisions.md の D-400 (asset PM)。あわせて pm SKILL.md の asset 節「領域: assets/, scripts/ai/」が check-ownership.sh（scripts/ はハーネス PMO の --harness タスクだけ）と食い違う。

## 根拠（一次情報）
- edits は JSON・`images[].image_url` に data URL、1〜16 枚。応答 `data[].b64_json`、`usage.input_tokens_details.{text_tokens,image_tokens}`・`output_tokens`。単価 text $5 / image in $8 / output $30（1M あたり）で D-400 の式と一致: https://developers.openai.com/api/reference/resources/images/methods/edit 、https://developers.openai.com/api/reference/resources/images/methods/generate 、https://developers.openai.com/api/docs/pricing
- エラーは `error.code`（moderation_blocked あり）、`x-request-id` は記録推奨: https://developers.openai.com/api/docs/guides/image-generation 、https://developers.openai.com/api/docs/guides/error-codes 、https://developers.openai.com/api/reference/overview
- ツールは要点だけを返し、エラーは次の手が分かる短文に: https://www.anthropic.com/engineering/writing-tools-for-agents
- 資格情報はエージェントの文脈・環境に置かない（使う場所で付ける）: https://www.anthropic.com/engineering/claude-code-sandboxing 、子プロセスは環境の秘密を受け継ぐ: https://code.claude.com/docs/en/sandboxing
- Codex の workspace-write はネットワーク無し → Codex からは呼べない前提: https://learn.chatgpt.com/docs/sandboxing
- Python urllib はヘッダーをリダイレクト先にも付ける・timeout は操作ごと → http.client で固定ホストに 1 回だけ送り、全体の上限は別に持つ: https://docs.python.org/3/library/urllib.request.html
- 未確認: 2.6 系での任意 WxH・xhigh/max（リファレンスは 2.5 系だけ明記。呼ぶ側の既定 2.5-sunburst なら影響なし）、プロンプト 32,000 文字の上限の出典

## 案（最小）
1. `scripts/ai/image-openai`（Python 3 標準ライブラリだけ、1 ファイル）: D-400 どおり。鍵は `/usr/bin/security` の子プロセスの stdout で受け、引数・環境変数・出力に載せない。送信は `http.client.HTTPSConnection("api.openai.com")` に 1 回（リダイレクトを追う仕組みを持たない）、全体 540 秒。テスト用に `main(argv, root=, read_key=, send=)` で差し替えられるが、CLI からは差し替えられない（送信先・鍵の出所は固定）
2. `scripts/ai/test_image_openai.py`（unittest。ネットワーク・Keychain に触れない）を `harness-selftest.sh` から回す
3. `.claude/skills/pm/SKILL.md` の asset 節: 領域を `assets/` だけにし、`scripts/ai/` の変更はハーネス PMO（H 起票）と書く

## 確かめ方
- harness-selftest の unittest で: 引数の不正 → 2 と COST_USD=0.000000 / パス制限（assets/work 外・既存の --out・ref の許可外・中身が画像でない）→ 2 / 鍵なし → 10 / 401 → 11 / 400 moderation_blocked → 12（COST 行なし）/ 429・500・タイムアウト → 13（COST 行なし）/ 画像なし → 14（usage があれば実費）/ 成功 → PNG が --out にでき一時ファイルなし、最終行 COST_USD の値が式どおり / 鍵の文字列が stdout・stderr に出ない / ref 0 枚で generations、1 枚以上で edits（data URL、指定順）
- source=pmo なので effect は n/a

## 結果（2026-12-01 run-4）
- PR #6（harness/H-016-pmo、513746ce）。メンバーは Codex 枠 100% のため Claude（sonnet-5-5・medium、D-051）
- make verify（1da8730）: static・core・app・e2e PASS、db・functions・assets SKIP。修正と main 取り込み後 make verify-static PASS（unittest 46 件）
- orca-review 20261201-233524: must 2（run を通さない直接起動で予算検査が素通り）を修正 — run が call id を STAMPCRUISE_AI_CALL で渡し、image-openai が鍵を読む前に台帳の未精算予約を確かめる。imo 3 修正、1 見送り（run の子プロセス木での複数回呼び出し）、1 却下（同じユーザーの鍵の直接取得は org.md の残るリスク）。GATE: OK
- Task spec の COST の例 0.031100 は誤記（正 0.032100）。メンバーが ask で指摘
- 強制層: あり → open-questions Q-017
- 範囲外で見つけたもの: scripts/ai/__pycache__/*.pyc が git 管理に入っている（.gitignore に __pycache__ なし）
