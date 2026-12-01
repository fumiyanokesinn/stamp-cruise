# ジャーナル

PMO が1サイクルごとに1行追記する。`<日時> | <エピック> | <出来事> | <次>`

- 2026-12-01 | - | ハーネス作成 | E-000 / E-001 を並列着手
- 2026-12-01 | H-000 | ハーネス PR #1 をマージ（0af26da）。レビュー run 20261201-183621: 指摘 114 件（修正 108・見送り 3・重複 2・本人決定 2） | /pmo で E-P01・E-000・E-001 から開始
- 2026-12-01 | E-P01, E-000, E-001 | PdM 2 体を起動（run_e955614c47fc）: E-P01 gap-scan（ctx_8559eabe96b8）、E-000/E-001 epic 仕様化（ctx_2b2891a8a73a）。brief E-000/E-001 作成。同時進行の上限 2 は出荷するエピック（E-000・E-001）で数え、E-P01（出荷なし）は外数とした（user の指示どおり 3 本並行） | PdM の worker_done 待ち → E-000/E-001 PM 起動
- 2026-12-01 | E-000 | PdM の ask: functions が空のとき verify-functions は SKIP（exit 0）で、範囲の「空でも PASS」と食い違う → PMO が A（SKIP+exit 0 を合格、PASS と書かない）で reply。backlog の文言「PASS」と functions.sh の挙動のずれはハーネス側の記述不一致 | PdM の worker_done 待ち
