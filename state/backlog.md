# バックログ

PMO だけが編集する。上から順に優先。`status`: todo / in_progress / review / done / blocked(理由)。`deps` が全部 done で、`needs` の未決事項が全部決まっているものだけ着手できる。1エピック1PM。複数領域のものは着手時に PMO が `-be` / `-ios` に分ける。詳細は `epics/E-xxx.md`（着手時に PMO が作る）。

## Phase 0: ハーネス受け入れ

- E-P01 | owner: pdm | status: done | deps: - | needs: - | 仕様の穴の洗い出し（Phase 1 MVP 全体）。state/open-questions.md を推奨案つきの書式に整え、provisional を記録

- E-000 | owner: backend | status: done | deps: - | needs: - | Supabase 土台（init、config、pgTAP 実行環境、`supabase/tests/acceptance/` 配下のテストも `make verify-db` で実行されることの確認、`make verify-db` が空でも PASS、`verify-functions` は functions が無いとき SKIP（exit 0）で合格。PASS と書かない）
- E-001 | owner: ios | status: done | deps: - | needs: - | iOS 土台（XcodeGen、App / StampCore / StampCruiseUITests / StampCruiseAcceptanceTests（QA 用の空の UI テストターゲット。scheme に含める）、iOS 26、`make verify-core` / `verify-app` / `e2e` がサンプル画面で PASS し、スクリーンショットが出る）
- E-002-be | owner: backend | status: done | deps: E-000 | needs: - | 縦切り（サーバー）: 最小スキーマ（families / members / routines / stamps / energy_ledger / family_state）+ `stamp` RPC（冪等・家族チェック・ロック）+ pgTAP
- E-002-ios | owner: ios | status: done | deps: E-001, E-002-be | needs: - | 縦切り（画面）: ホームに今日のタスクと押印ボタン（ローカル Supabase 接続）+ UI テスト + スクリーンショット
- E-003 | owner: backend | status: todo | deps: E-002-ios | needs: - | 検出力の確認（特別な流れ: pmo SKILL.md「検出力の確認」）: Backend PM が Codex に仕込みバグ 3 種（家族チェック除去、再送で二重加算、ロック除去）を別ブランチで入れさせ、PMO がそれぞれを仕込みを知らせずに QA PM に出す。FAIL が期待結果で、差し戻し回数に数えない。3 つとも FAIL なら PMO が F-0010 を記録。仕込みブランチはマージせず削除
- E-005 | owner: ios | status: done | deps: E-001 | needs: - | 実機への配布（D-019）: `make install-devices` で、Mac につながっている（ケーブル・同じ Wi-Fi）本人と奥さんの iPhone に、無料の Personal Team で署名してインストール（xcrun devicectl）。期限（7 日）の 1 日前に human-gates に入れ直しを積む仕組み。署名に Team ID が要るので、本人が Xcode に Apple ID でログインしておく
- E-006 | owner: harness | status: done | deps: - | needs: - | 2D 方針（D-015・D-019・D-020）への追従: docs/architecture.md（Sign in with Apple・Widget・Push・TestFlight・RealityKit/USDZ の記述）と scripts/verify/assets.sh（USDZ 検査 → 2D 画像の検査）。E-030 より前に要る
- E-004 | owner: harness | status: todo | deps: E-002-ios | needs: - | CI に macOS の verify-app を追加（シミュレーター）、PR テンプレート。`.github/` はハーネスの強制層なので、PMO が `state/harness-findings.md` に H として起票し、ハーネス PMO が扱う（user 承認が必要）

## Phase 1: MVP

- E-010-be | owner: backend | status: done | deps: E-002-be | needs: - | 固定の家族と大人 2 アカウント（D-067）: 本番・ローカルの seed／作成手順、members と auth.users の対応、RLS。招待・家族作成の RPC は作らない
- E-010-ios | owner: ios | status: done | deps: E-002-ios, E-010-be の契約 | needs: - | 端末の持ち主の選択（D-067）: はじめての起動で「この iPhone はどちら？」、認証情報はビルド時にローカルファイルから、セッション保持
- E-011-be | owner: backend | status: done | deps: E-002-be | needs: - | ルーティン編集（サーバー）
- E-011-ios | owner: ios | status: blocked(D-423・D-424) | deps: E-002-ios, E-011-be の契約 | needs: - | ルーティン編集（画面）
- E-012-be | owner: backend | status: done | deps: E-011-be | needs: - | 押印・取消・全達成ボーナス（サーバー）
- E-012-ios | owner: ios | status: todo | deps: E-011-ios, E-012-be の契約 | needs: - | 押印の演出と取消（画面）
- E-013-be | owner: backend | status: todo | deps: E-012-be | needs: - | スタンプ帳と週の振り返り（サーバー）
- E-013-ios | owner: ios | status: todo | deps: E-012-ios, E-013-be の契約 | needs: - | スタンプ帳と週の振り返り（画面）
- E-020-be | owner: backend | status: done | deps: E-012-be | needs: - | 航行と到着（サーバー、3 惑星）
- E-020-ios | owner: ios | status: todo | deps: E-014, E-020-be の契約 | needs: - | 宇宙マップ・航行・到着（画面）
- E-021-be | owner: backend | status: todo | deps: E-020-be | needs: - | 探索・抽選・救済・図鑑（サーバー、18 種）
- E-021-ios | owner: ios | status: todo | deps: E-020-ios, E-021-be の契約 | needs: - | 探索の演出と図鑑（画面）
- E-014 | owner: ios | status: todo | deps: E-012-ios, E-031 | needs: - | ホームの完成形（ラウンジ背景・ハミーの日常 3 種と反応 3 種・航行ホログラム・家族フィルター・ゴールドの主ボタン・下部タブ）
- E-015-be | owner: backend | status: todo | deps: E-012-be | needs: - | 練習スタンプ（大人ごとに 1 回、1 E）。条件は epics/E-015.md のサーバー分
- E-022-be | owner: backend | status: todo | deps: E-021-be | needs: - | 水槽の展示の切り替え。条件は epics/E-022.md のサーバー分
- E-035 | owner: asset | status: todo | deps: E-032 | needs: - | 水槽の飾り 6 枚（D-097）
- E-015 | owner: ios | status: todo | deps: E-010-ios, E-011, E-014 | needs: - | はじめての起動（タイトル → この iPhone はどちら？ → 最初のルーティン → ハミー紹介と練習スタンプ 1 E → 出航）と初使用の短い案内
- E-016 | owner: ios | status: todo | deps: E-010-ios | needs: - | メニューと設定（家族の表示名・アイコン、ルーティン、BGM・効果音・振動の ON/OFF、アプリ情報、持ち主の切り替え）
- E-033 | owner: asset | status: done | deps: - | needs: - | BGM と効果音（無料素材。押印・全達成・到着・発見・UI 音とアンビエント BGM。ライセンスを記録）
- E-034-be | owner: backend | status: todo | deps: E-013-be, E-021-be | needs: - | 報酬（サーバー）
- E-034-ios | owner: ios | status: todo | deps: E-013-ios, E-022, E-034-be の契約 | needs: - | 報酬（画面）
- E-030 | owner: asset | status: done | deps: - | needs: - (Q-006 欠番: D-017・design-mood.md) | 2D 素材パイプライン（画像生成ラッパー、予算台帳、透過・リサイズ・形式の自動チェック、アセットカタログへの取り込み）。3D は扱わない（D-015）
- E-030-trial | owner: asset | status: done（経路・台帳は成功、画像の合否は D-065 で E-031 へ） | deps: E-030, H-016 | needs: - | E-030 受入条件 12（B）: お試し生成 2 枚以内（D-102 (PdM provisional) E-030）と人の確認、H-001 への検査仕様の返却
- E-031 | owner: asset | status: done | deps: E-030 | needs: - | ハミーの 2D 素材（立ち絵と、うなずき・拍手・両手を上げるの差分）。見た目は human gate
- E-032 | owner: asset | status: done | deps: E-031 | needs: - | 生物 18 種（3 惑星、D-066 (user)）と背景（3 惑星・ラウンジ・宇宙）と惑星の球体 3 つの 2D 素材、架空の種名と説明文（D-027 (PdM provisional)）。design-mood.md とスライドに合わせる。見た目と文言は human gate
- E-022 | owner: ios | status: todo | deps: E-021, E-031, E-032 | needs: - | 簡易観察水槽（2D。SwiftUI のアニメーションで種類別の簡単な動き（漂う・泳ぐ）、展示切替、UI 非表示）
- E-040 | owner: backend+ios | status: blocked(D-019: Developer Program 契約後) | deps: E-010 | needs: - | プッシュ通知（device_tokens、send-push、朝の予定通知、到着通知）
- E-041 | owner: ios | status: blocked(D-019: Developer Program 契約後) | deps: E-012 | needs: - | ウィジェット（今日の予定表示、App Intents で押印）
- E-050 | owner: backend | status: todo | deps: E-004, E-012-be | prototype 必須（D-049）| needs: - | 本番環境（Supabase 本番プロジェクト kyhdwqxpxbswoocpqixa への初回反映。Apple 証明書・App Store Connect API キー・TestFlight は Developer Program 契約後に E-052）。完了時にそれまでの migrations・functions をまとめて本番反映（PMO が db-push,functions,testflight を承認）。反映の前に、本番に古いルーティンの行が無いことを確かめる（E-011-be の migration）。押印と取消のくり返しの上限を決める（E-012-be の申し送り）。本番で使う前に、setup_fixed_family で作った家族が 01 へ 0/5 で始まること、別家族と anon が拒否されることを 1 回動かして確かめる（D-537）
- E-052 | owner: ios | status: blocked(D-019: Developer Program 契約後) | deps: E-050 | needs: - | Developer Program 契約後: Sign in with Apple、App Store Connect API キー、TestFlight 外部テスト、プッシュ通知の準備
- E-051 | owner: backend | status: todo | deps: E-050 | needs: - | バックアップ（日次 db dump、週次写真コピー）

## Phase 1b: 最初の完成版（D-427〜D-433・D-538。上の Phase 1 の todo より優先。残りは設計書 3 冊がそろったら分ける）

- E-060-asset | owner: asset | status: done | deps: - | needs: - | 探検の背景 2 枚の採用、アプリ用の絵の取り込み（音は D-434 で取りやめ）
- E-061-be | owner: backend | status: done | deps: - | needs: - | はじめる・登録・2 人の共有（サーバー。setup.md S1・S2）
- E-061-ios | owner: ios | status: done | deps: - | needs: - | はじめる・登録の土台（StampCore・接続。setup.md C1〜C3）
- E-062-be | owner: backend | status: done | deps: E-061-be（S1） | needs: - | 報告と航行（サーバー）
- E-063-be | owner: backend | status: done | deps: E-061-be（S1） | needs: - | 探検・発見・アクアリウム（サーバー。explore.md S1・S2）
- E-064-ios | owner: ios | status: done | deps: E-061-ios, E-062-ios, E-063-ios, E-060-asset, E-066-audio | needs: - | 画面の組み立て（持ち主選び・ホーム・登録の画面、報告・航行・探検・アクアリウム・音の組み込み）
- E-065-ios | owner: ios | status: done | deps: E-064-ios, E-062-be, E-063-be | needs: - | 全部をつないで動かす（シミュレーター 2 台 + ローカル）
- E-066-audio | owner: ios | status: done | deps: - | needs: - | user が選んだ 10 の音と再生の部品
- E-063-ios | owner: ios | status: done | deps: - | needs: - | 探検・発見・アクアリウムの画面の部品（組み込みは E-064-ios）
- E-062-ios | owner: ios | status: done | deps: - | needs: - | 報告と航行の画面の部品（組み込みは E-064-ios）
- E-067-audio | owner: ios | status: done | deps: E-066-audio | needs: - | 演出に合わせた新しい音 7 つに入れ替え（D-439。出荷は E-064-ios にまとめる）
- E-068-be | owner: backend | status: done | deps: E-062-be | needs: - | 判断をサーバーに寄せる（D-441・D-545。E-061-be・E-062-be・E-063-be の分もこの 1 本で出荷）
- E-069-ios | owner: ios | status: in_progress | deps: E-064-ios | needs: - | 後回しの見た目: 大きい文字で見出しが惑星に重なる、探検中の時計の文字、小さい iPhone での一覧の狭さ
- E-070-be | owner: backend | status: blocked(D-444: やめた) | deps: E-068-be | needs: - | 選んだ人になる（ログインなし、D-442・D-550）サーバー
- E-070-ios | owner: ios | status: blocked(D-444: やめた) | deps: E-064-ios | needs: - | 選んだ人になる（ログインなし、D-442・D-550）iPhone
