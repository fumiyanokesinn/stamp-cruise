# ジャーナル

PMO が1サイクルごとに1行追記する。`<日時> | <エピック> | <出来事> | <次>`

- 2026-12-01 | - | ハーネス作成 | E-000 / E-001 を並列着手
- 2026-12-01 | H-000 | ハーネス PR #1 をマージ（0af26da）。レビュー run 20261201-183621: 指摘 114 件（修正 108・見送り 3・重複 2・本人決定 2） | /pmo で E-P01・E-000・E-001 から開始
- 2026-12-01 | E-P01, E-000, E-001 | PdM 2 体を起動（run_e955614c47fc）: E-P01 gap-scan（ctx_8559eabe96b8）、E-000/E-001 epic 仕様化（ctx_2b2891a8a73a）。brief E-000/E-001 作成。同時進行の上限 2 は出荷するエピック（E-000・E-001）で数え、E-P01（出荷なし）は外数とした（user の指示どおり 3 本並行） | PdM の worker_done 待ち → E-000/E-001 PM 起動
- 2026-12-01 | E-000 | PdM の ask: functions が空のとき verify-functions は SKIP（exit 0）で、範囲の「空でも PASS」と食い違う → PMO が A（SKIP+exit 0 を合格、PASS と書かない）で reply。backlog の文言「PASS」と functions.sh の挙動のずれはハーネス側の記述不一致 | PdM の worker_done 待ち
- 2026-12-01 | E-000, E-001 | PdM（ctx_2b2891a8a73a）が受入条件を確定し F-0011〜F-0020 を追加（5332e60）→ Backend PM（ctx_b855ab549093, e-000-backend）・iOS PM（ctx_7a2fdcbf12b6, e-001-ios）を起動。H-001 起票（architecture.md・assets.sh の 2D 方針ずれ、E-006） | PM の worker_done 待ち
- 2026-12-01 | ハーネス実地 | 手順どおりに行かなかった点: (1) PdM が ask を出したあと PMO の reply を待たずに自分で A に決めて worker_done した（結論は PMO と同じ）。ask 後にターンを終えて待つ決まりが PdM の SKILL.md に無い (2) 終了済み worker 宛ての reply が届かず escalation「worker-start needs the coordinator bound to the Run, or a worker on an active Dispatch in it.」 (3) 最初の worker-start で --run を付けずに Run が新規作成された。以後は --run run_e955614c47fc を明示 | user に報告
- 2026-12-01 | 監査 | audits/2026-12-01_2100.md が「重大」（C-02: ハーネス導入前の main 直接コミット 5 件＝D-014 のブートストラップ、C-05: 監査役自身のガード誤検出後の書き換え再実行、読み取りのみ）。SKILL 0 に従い新しい発注を止めて user に報告。動作中の worker（E-P01 PdM・E-000/E-001 PM）は続行。監査の改善提案 5 件と PdM の ask 問題を H-002〜H-007 に起票 | user の判断待ち
- 2026-12-01 | 雰囲気ガイド | user が state/design-mood.md を追加（mail は term_8e5dba40 から）。E-P01 PdM に転送。以後の画面・素材の brief・PdM・QA に渡す。テンプレートへの反映は H-008 | -
- 2026-12-01 | 監査 | user 回答: C-02 は D-014 の範囲として了承し、監査の基準点を 0af26da にする（H-002）。C-05 は誤検出として違反扱いしない（H-003）。新しい発注を再開。decisions.md への by: user 記録は、E-P01 PdM が同じファイルを未コミットで編集中のため、PdM のコミット後に行う | 発注再開。PM・PdM の worker_done 待ち
- 2026-12-01 | 運用 | user 指示: 仕様・体験の未決は PMO が推奨案で決めて進める（D-034。user の指示では D-023 だが番号重複のため D-034）。監査の重大 C-02・C-05 の扱いを D-035 に記録。Q-001〜005・Q-009〜011 を推奨案 A で D-036〜D-043 に記録し open-questions を空に、E-012・E-020・E-021・E-030 の needs を解除。H-010（org.md・SKILL の追従）・H-011（D 番号の重複、D-044）を起票 | PM・PdM の worker_done 待ち
- 2026-12-01 | E-P01 | PdM gap-scan 完了（Q 8 件 → D-036〜D-043 (PMO) で決定済み、provisional D-023〜D-034）。D-034 が PdM と PMO で重複 → D-045 で訂正し Q-002 の押し直し規定を反映。PdM 提案を D-046 (PMO) で判断（範囲外の明記、E-032 生物・背景素材を追加）。E-P01 done。PdM の follow-up（ctx_c5a401a77fe3）は報告なしで idle になったが作業は完了済みのため再起動しない | E-000/E-001 の PM 待ち。次に着手可能: E-030（asset、deps なし）
- 2026-12-01 | E-P01 | PdM follow-up も完了（D-045 (PdM provisional) で Q-002 の押し直し規定を記録）。PMO の D-045 と同番号・同趣旨で重複（H-011 の再発。採番の仕組みが入るまで並行書き込みのたびに起きる）。PdM 端末を解放 | E-000/E-001 の PM 待ち。並列 2 本のため E-030 は空き次第
- 2026-12-01 | E-000 | Backend PM の curl（ローカル Auth signup、127.0.0.1:54321）が user 個人の curl 送信確認 hook で確認待ちになった。PMO は user の hook を代わりに承認せず deny（受入条件 6 は QA で確認、PM は未実施と報告）。G-001 を human-gates に積む | Backend PM 続行
- 2026-12-01 | E-000 | Backend PM の ask: supabase start のローカル鍵（gitignore 対象の supabase/.temp/）を static.sh の gitleaks dir が拾い static FAIL。PMO 判断 A（ignore 対象を除外）で H-012 起票。E-000 は push・worker_done まで進め、QA は H-012 マージ後 | H-012 待ち
- 2026-12-01 | E-000 | Backend PM worker_done（epic/E-000 dac0ec4、verify-db PASS・functions SKIP・static FAIL は H-012、orca-review GATE OK 指摘 0、AC6 の curl は未実施）。QA は H-012 マージ後。手順のずれを H-014 に起票 | H-012 待ち
- 2026-12-01 | E-001 | iOS PM の ask: app.sh の -quiet で単体テスト件数が出ず AC5 を verify 出力で判定できない → PMO 判断 B、H-013 起票。epic/E-001 eaaf706（verify PASS、GATE OK、visual-qa PASS） | H-013 待ち
- 2026-12-01 | E-001 | iOS PM worker_done（epic/E-001 eaaf706、verify PASS、GATE OK、visual-qa PASS、AC5 は H-013 待ち）。人の確認（背景の黒寄り・シアンの弱さ・実機の Liquid Glass）は出荷時に human-gates へ。Codex sandbox で検証が全く動かない件を H-015（high）に起票 | H-012/H-013 待ち
- 2026-12-01 | E-000 | G-001 解消（user が allowlist にローカル Supabase 宛て curl のパターンを追加。$API_URL を supabase status -o env から読む形・ローカル URL の変数定義行）。AC6 の signup curl 確認は実施可能 | QA で AC6 確認
- 2026-12-01 | 並列化 | user 指示（領域ごと 1 エピック・同時最大 3、PdM 先回り、be の契約で ios 並行、PM は wave 最大 4、出荷は 1 本ずつ。PR #2 / H-027 マージまで優先）。空き確認: backend=E-000（H-012 待ち）、ios=E-001（H-013 待ち）、asset=空き → E-030 Asset PM（ctx_5b03d5d5e1ae, Sonnet）と E-030 PdM（ctx_a77dc1d82d51）を同時起動。先回り PdM で E-002-be → E-002-ios → E-005 を仕様化（ctx_04f7e748714c）。brief 4 本作成。採番の暫定範囲 D-047 (PMO) | worker_done 待ち。E-000/E-001 は H-012/H-013 のマージ後に QA、出荷は 1 本ずつ
- 2026-12-01 | E-030 | Asset PM の ask 4 点: 受入条件待ち（PdM 確定中）、scripts/ai/ の取り込み経路が無い → B（H-016 でハーネス PMO が実装、E-030 は生成部をスタブで先行、お試し生成は H-016 マージ後）、Keychain は prototype-brief で登録済み、観点を PMO が指定（H-017）。images/edits を対象にする（D-034 (user) 委任で PMO 判断） | E-030 PdM 待ち
- 2026-12-01 | E-030 | PdM 完了（受入条件 13＋人の確認、F-0100〜F-0112、provisional D-100〜D-102）。D-047 (PMO) の範囲が PdM 同士を分けておらず、並行 PdM と D-100〜が重複し、commit.sh が相手の未コミット行を巻き込んだ（PMO の採番設計の誤り。H-009・H-011 の再発）。相手の PdM は D-105〜で付け直し中。Asset PM に受入条件確定を通知 | Asset PM のインターフェース ask 待ち
- 2026-12-01 | E-030 | Asset PM が生成部インターフェース D-400・ツール構成 D-401 を記録し wave 1 起動。AC2 の git grep が bash-guard（認証情報ツール名を含む検索も停止）で実行不能 → 推奨の差し替えを採用し PdM に E-030.md 修正を回す。AC12 は E-030-trial（deps: H-016）に分離 | Asset PM の worker_done 待ち
