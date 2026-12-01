# バックログ

PMO だけが編集する。上から順に優先。`status`: todo / in_progress / review / done / blocked(理由)。`deps` が全部 done で、`needs` の未決事項が全部決まっているものだけ着手できる。1エピック1PM。複数領域のものは着手時に PMO が `-be` / `-ios` に分ける。詳細は `epics/E-xxx.md`（着手時に PMO が作る）。

## Phase 0: ハーネス受け入れ

- E-P01 | owner: pdm | status: done | deps: - | needs: - | 仕様の穴の洗い出し（Phase 1 MVP 全体）。state/open-questions.md を推奨案つきの書式に整え、provisional を記録

- E-000 | owner: backend | status: done | deps: - | needs: - | Supabase 土台（init、config、pgTAP 実行環境、`supabase/tests/acceptance/` 配下のテストも `make verify-db` で実行されることの確認、`make verify-db` が空でも PASS、`verify-functions` は functions が無いとき SKIP（exit 0）で合格。PASS と書かない）
- E-001 | owner: ios | status: done | deps: - | needs: - | iOS 土台（XcodeGen、App / StampCore / StampCruiseUITests / StampCruiseAcceptanceTests（QA 用の空の UI テストターゲット。scheme に含める）、iOS 26、`make verify-core` / `verify-app` / `e2e` がサンプル画面で PASS し、スクリーンショットが出る）
- E-002-be | owner: backend | status: in_progress | deps: E-000 | needs: - | 縦切り（サーバー）: 最小スキーマ（families / members / routines / stamps / energy_ledger / family_state）+ `stamp` RPC（冪等・家族チェック・ロック）+ pgTAP
- E-002-ios | owner: ios | status: in_progress | deps: E-001, E-002-be | needs: - | 縦切り（画面）: ホームに今日のタスクと押印ボタン（ローカル Supabase 接続）+ UI テスト + スクリーンショット
- E-003 | owner: backend | status: todo | deps: E-002-ios | needs: - | 検出力の確認（特別な流れ: pmo SKILL.md「検出力の確認」）: Backend PM が Codex に仕込みバグ 3 種（家族チェック除去、再送で二重加算、ロック除去）を別ブランチで入れさせ、PMO がそれぞれを仕込みを知らせずに QA PM に出す。FAIL が期待結果で、差し戻し回数に数えない。3 つとも FAIL なら PMO が F-0010 を記録。仕込みブランチはマージせず削除
- E-005 | owner: ios | status: review(QA ctx_365f6bf2ea62, fb20176) | deps: E-001 | needs: - | 実機への配布（D-019）: `make install-devices` で、Mac につながっている（ケーブル・同じ Wi-Fi）本人と奥さんの iPhone に、無料の Personal Team で署名してインストール（xcrun devicectl）。期限（7 日）の 1 日前に human-gates に入れ直しを積む仕組み。署名に Team ID が要るので、本人が Xcode に Apple ID でログインしておく
- E-006 | owner: harness | status: blocked(H-001) | deps: - | needs: - | 2D 方針（D-015・D-019・D-020）への追従: docs/architecture.md（Sign in with Apple・Widget・Push・TestFlight・RealityKit/USDZ の記述）と scripts/verify/assets.sh（USDZ 検査 → 2D 画像の検査）。E-030 より前に要る
- E-004 | owner: harness | status: todo | deps: E-002-ios | needs: - | CI に macOS の verify-app を追加（シミュレーター）、PR テンプレート。`.github/` はハーネスの強制層なので、PMO が `state/harness-findings.md` に H として起票し、ハーネス PMO が扱う（user 承認が必要）

## Phase 1: MVP

- E-010-be | owner: backend | status: todo | deps: E-002-be | needs: - | 認証と家族（サーバー）。家族作成・招待コード・参加 RPC・子どもメンバー
- E-010-ios | owner: ios | status: todo | deps: E-002-ios, E-010-be の契約 | needs: - | 認証と家族（画面）。メール＋パスワード（D-020）
- E-011 | owner: backend+ios | status: todo | deps: E-010 | needs: - | ルーティン編集（日次・曜日・月次・不定期、複数担当、並び替え）
- E-012 | owner: backend+ios | status: todo | deps: E-011 | needs: - (Q-001/002/005 → D-036/037/040) | 押印・取消・個人/家族全達成ボーナス・エネルギー台帳・押印演出（Liquid Glass + Core Haptics + SE）
- E-013 | owner: ios+backend | status: todo | deps: E-012 | needs: - | スタンプ帳（月カレンダー、担当者フィルター、日/月達成度）と週次振り返り（簡易）
- E-020 | owner: backend+ios | status: todo | deps: E-012 | needs: - (Q-004 → D-039) | 航行と宇宙マップ（目的地変更、進捗保持、到着）
- E-021 | owner: backend+ios | status: todo | deps: E-020 | needs: - (Q-003/004 → D-038/039) | 探索・抽選・救済・図鑑
- E-030 | owner: asset | status: review(QA ctx_4f90c1617a22, bd5a756) | deps: - | needs: - (Q-006 欠番: D-017・design-mood.md) | 2D 素材パイプライン（画像生成ラッパー、予算台帳、透過・リサイズ・形式の自動チェック、アセットカタログへの取り込み）。3D は扱わない（D-015）
- E-030-trial | owner: asset | status: todo | deps: E-030, H-016 | needs: - | E-030 受入条件 12（B）: お試し生成 2 枚以内（D-102 (PdM provisional) E-030）と人の確認、H-001 への検査仕様の返却
- E-031 | owner: asset | status: todo | deps: E-030 | needs: - | ハミーの 2D 素材（立ち絵と、うなずき・拍手・両手を上げるの差分）。見た目は human gate
- E-032 | owner: asset | status: todo | deps: E-030 | needs: - | 生物 5 種（D-039 (PMO)）と背景（アクアリス星・ラウンジ・宇宙）の 2D 素材、架空の種名と説明文（D-027 (PdM provisional)）。design-mood.md とスライドに合わせる。見た目と文言は human gate
- E-022 | owner: ios | status: todo | deps: E-021, E-031, E-032 | needs: - | 簡易観察水槽（2D。SwiftUI のアニメーションで種類別の簡単な動き（漂う・泳ぐ）、展示切替、UI 非表示）
- E-040 | owner: backend+ios | status: blocked(D-019: Developer Program 契約後) | deps: E-010 | needs: - | プッシュ通知（device_tokens、send-push、朝の予定通知、到着通知）
- E-041 | owner: ios | status: blocked(D-019: Developer Program 契約後) | deps: E-012 | needs: - | ウィジェット（今日の予定表示、App Intents で押印）
- E-050 | owner: backend | status: todo | deps: E-004 | prototype 必須（D-049）| needs: - | 本番環境（Supabase 本番プロジェクト kyhdwqxpxbswoocpqixa への初回反映。Apple 証明書・App Store Connect API キー・TestFlight は Developer Program 契約後に E-052）。完了時にそれまでの migrations・functions をまとめて本番反映（PMO が db-push,functions,testflight を承認）
- E-052 | owner: ios | status: blocked(D-019: Developer Program 契約後) | deps: E-050 | needs: - | Developer Program 契約後: Sign in with Apple、App Store Connect API キー、TestFlight 外部テスト、プッシュ通知の準備
- E-051 | owner: backend | status: todo | deps: E-050 | needs: - | バックアップ（日次 db dump、週次写真コピー）
