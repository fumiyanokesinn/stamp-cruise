# プロトタイプ作成の依頼（user → PMO、2026-12-01）

## 目的
スタンプクルーズの「根幹の遊び」が家族にとって毎日続けたくなるものかを、実機で確かめる。
根幹の遊び: ルーティン登録 → 押印 → エネルギー → 航行 → 惑星到着 → 探索 → 生物発見 → 図鑑・簡易水槽。

## 範囲（決定済み。state/decisions.md）
- 2D のみ（D-015）。生物・ハミー・背景・水槽はすべて AI 生成の画像。3D・RealityKit は使わない
- 配布は無料の Apple ID で本人の iPhone 13 と奥さんの iPhone 14 に Mac から入れる（D-019）。Developer Program は未契約
- ログインはメールアドレス＋パスワード、確認メールなし（D-020）。Sign in with Apple・プッシュ通知・ウィジェットは作らない
- 惑星・生物の数は PdM が Q-004 で推奨案を出し、user が決める（目安: 1 惑星・5 種前後）

## 雰囲気
- `state/design-mood.md`（色・UI・ハミー・生物・言葉づかい・音）と main の `docs/slides/` の画像を、画面と素材を作る前に必ず見る。PdM の受入条件と QA の目視（visual-qa）もこれを基準にする

## 使える外部サービス（認証情報は Keychain。値は表示しない）
- Supabase: プロジェクト ref kyhdwqxpxbswoocpqixa（東京、Free）。stamp-cruise-supabase-token / stamp-cruise-supabase-db
- OpenAI API（画像生成）: stamp-cruise-openai。プリペイドで残高が上限（D-017）。呼び出しは scripts/ai/run 経由
- 効果音は無料素材

## 完了の定義（プロトタイプ）
- 2 台の iPhone で、夫婦がそれぞれログインし、同じ家族として押印を共有できる
- 押印でエネルギーがたまり、1 惑星に到着し、探索で生物を発見して図鑑と簡易水槽に並ぶ
- 上の流れがシミュレーターの UI テストとスクリーンショットで確認でき、実機に `make install-devices` で入る
- 手応え（演出・効果音・テンポ）と見た目は human-gates で user が確認

## 進め方
- バックログの Phase 0（E-P01 → E-000 / E-001 → E-002 → E-003 → E-005）から。Phase 1 はプロトタイプの範囲（上）に入るものだけを優先し、範囲外（E-040/041/052 など）は触らない
- user への質問は state/open-questions.md に推奨案つきでまとめ、止まるときに一度に出す
- user への報告は日本語・簡潔に
