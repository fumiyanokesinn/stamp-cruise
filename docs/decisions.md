# 決定記録

決定は追記のみ。覆すときは新しい番号で「D-xxx を置き換える」と書く。`by` は決めた主体（user / PMO）。PMO が決めてよいのは技術的な判断だけで、仕様・体験・予算は user が決める。

- D-001 (user, 2026-12-01): クライアントは iOS ネイティブのみ（SwiftUI + RealityKit）。Android・Web は当面作らない
- D-002 (user, 2026-12-01): 配布は Apple Developer Program（年12,980円）+ TestFlight
- D-003 (user, 2026-12-01): バックエンドは Supabase（東京）。自前サーバーは持たない
- D-004 (user, 2026-12-01): 対象端末は iPhone 13 / iPhone 14（A15、6.1インチ、60Hz 前提）
- D-005 (user, 2026-12-01): 最低対応 iOS 26
- D-006 (user, 2026-12-01): UI は Liquid Glass に対応する（標準部品 + glassEffect、ホログラム調はシアンの tint）
- D-007 (user, 2026-12-01): GitHub は public リポジトリ（個人アカウント）
- D-008 (user, 2026-12-01): 開発は PMO → PM → メンバーの組織で Orca・Claude・Codex を使って自律ループする。マージ・本番反映・TestFlight 配布まで自動。承認権は PMO が持つ（`docs/org.md`）
- D-009 (user, 2026-12-01): 有料 AI サービスは予算上限内で自動実行。上限は user が `config/ai-budget.json` で決める
- D-010 (user, 2026-12-01): 言語は Swift / SQL(PL/pgSQL) / TypeScript(Deno) / YAML。Go は使わない
