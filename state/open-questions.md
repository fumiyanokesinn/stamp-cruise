# 未決事項（user が決める）

D-034 以後: PdM が推奨案つきで起票した Q は、PMO が推奨案（理由が弱ければ別案）を採用して decisions.md に D-xxx（by: PMO、D-034 による委任）で記録し、ここから消す。blocked にしない。user は後から覆せる。user に聞くのは D-034 の (a)〜(d) だけ。決まったら `state/decisions.md` に記録し、ここから消す。

番号: Q-006 は使わない（旧 Q-006 の AI 予算・サービスは D-017 で決定済み、素材の画風は state/design-mood.md で決定済み）。Q-007（アプリ名、D-018）と Q-008（権限分離、D-016）は過去に使ったので欠番。


## 一覧

（なし。Q-001〜Q-005・Q-009〜Q-011 は D-036〜D-043、Q-012・Q-013 は D-048・D-049、Q-014〜Q-016 は D-052〜D-054 で決定）
- Q-017 H-016 (pmo)（513746ce、PR #6）を適用してよいか（強制層 scripts/ai/ に触れる。影響: E-030-trial・E-031・E-032）
  - A: 適用する（推奨）— D-400 どおりの画像生成の入口 scripts/ai/image-openai と、scripts/ai/run が予約 id を子に渡す 1 行。run を通さない直接起動は台帳の予約が無いので課金前に止まる。make verify・orca-review（GATE: OK、指摘 7 件 修正 5・見送り 1・却下 1）済み。本物の鍵・API での実行は E-030-trial（お試し 2 枚）で人が確かめる
  - B: 適用しない — E-030-trial 以降の素材生成が止まったまま
- Q-018 H-027 (pmo)（85e3732e、PR #2）を適用してよいか（D-402・D-055 は旧 SHA dc743e20 への決定。PMO の差し戻しを直して SHA が変わったため、approve.sh の照合に新 SHA の user 決定が要る。強制層: .claude/skills/harness-eval/、.github/workflows/ci.yml、harness/eval-thresholds.json、scripts/ai/__pycache__ の .pyc 削除）
  - A: 適用する（推奨）— D-402/D-055 で認めた内容に、差し戻し対応（.pyc 3 件削除と .gitignore、main 取り込み、本文の根拠・確かめ方・強制層の列挙は PR コメント）と orca-review 指摘の修正（decide.sh の改行・直接編集の拒否、push 失敗時の ID 出力、並行採番の selftest、org.md の追従）を足しただけ。make verify PASS、orca-review GATE: OK（must 0、見送りは H-043）
  - B: 適用しない — 並列化の手順・decide.sh・CI の CLI 版固定が入らず、D 番号の重複（H-011）と CI の初回失敗（H-034）が続く
- Q-019 H-025 (eval)（361feeb7、PR #10）を適用してよいか（強制層 .claude/skills/harness-pmo/ に触れる。ハーネス PMO が自分の選定手順を書き換える）
  - A: 適用する（推奨）— 手順 1 に「製品エピックを止めている指摘を最優先」と「承認待ち PR が 2 件以上なら製品ブロッカー以外は新規着手せず、承認待ち一覧を PMO に送って終える」を足すだけ（スクリプトなし）。PMO 停止中に承認待ちが 5 件積み上がり 1 サイクル約 8M が効果 0 で待つ状態（H-048）を止める。verify-static PASS、orca-review GATE: OK（imo 1 件 修正）
  - B: 適用しない — PMO が止まっている間もハーネス PR が毎時増え、製品のブロッカーが他の指摘の後ろに並ぶ
