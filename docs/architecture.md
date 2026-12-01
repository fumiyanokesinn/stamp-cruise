# アーキテクチャ

## 全体

```
[iPhone (iOS 26+)]
 └ App: SwiftUI（Liquid Glass）
     ├ StampCore（Swift Package: ドメインロジック・API クライアント境界。simulator 不要で swift test）
     ├ SwiftData（端末キャッシュ / 未送信押印キュー）
     └ 2D素材: PNG（アセットカタログに同梱。D-015）
        │ supabase-swift（HTTPS / WebSocket）
        ▼
[Supabase 東京 ap-northeast-1]
 ├ Auth: メールアドレス＋パスワード（確認メールなし。D-020）
 ├ Postgres + RLS（family_id 単位で分離）
 │   └ RPC: 押印・取消・航行・探索・抽選（トランザクション内で確定）
 ├ Realtime: stamps / family_state / voyages / explorations
 ├ Storage: assets（公開・後日）
 ├ Edge Functions (TypeScript/Deno): weekly-recap
 └ pg_cron: 月曜リキャップ 04:00 JST
[配布] Xcode の Personal Team で実機に直接インストール（D-019）
[CI] GitHub Actions（public リポ）
[バックアップ] GitHub Actions 日次 db dump（Free プランの間）
```

## 不変条件（レビューで [must]）

- ゲームのルール（エネルギー・抽選・救済・解放）はサーバー RPC でのみ確定する。クライアントは表示と楽観更新のみ
- 全 RPC は `family_state` を `FOR UPDATE` でロックしてから処理し、`client_id` で冪等にする
- `security definer` 関数は先頭で `is_family_member(family_id)` を確認する
- 例外: 呼ぶ人にまだ家族が無い RPC（家族作成・参加）は、家族チェックの代わりに先頭で「ログイン済み・家族なし」を確認する。参加は参加先の `family_state` を `FOR UPDATE` する。家族作成は `members.user_id` の一意制約と `client_id` で二重作成を防ぐ
- ゲーム系テーブル（stamps, energy_ledger, voyages, explorations, specimens, daily_bonuses）はクライアントから直接 INSERT/UPDATE/DELETE できない（RLS で拒否）
- エネルギー残高は `energy_ledger` の合計と `family_state.energy_balance` が常に一致する
- 秘密情報（service_role key、OpenAI API キー）はリポジトリ・クライアントに置かない。public リポジトリである

## テーブル（MVP）

```
families        id, name, timezone, day_start_hour, created_at
members         id, family_id, user_id(null=子ども), display_name, icon, role(adult/child)
invites         id, family_id, code, expires_at, used_by
routines        id, family_id, title, icon, color, frequency, weekdays[], month_days[], sort_order, archived_at
routine_assignees  routine_id, member_id
stamps          id, family_id, routine_id, member_id, date, client_id, created_by, created_at
                UNIQUE(routine_id, member_id, date) / UNIQUE(client_id)
daily_bonuses   id, family_id, member_id(null=家族), date, kind  UNIQUE(family_id, member_id, date, kind)
energy_ledger   id, family_id, amount(±), reason, ref_id, created_at
voyages         id, family_id, planet_id, progress, required, status, arrived_at
family_state    family_id, current_voyage_id, energy_balance
nebulae / planets / species / species_variants   -- マスタ（seed）
explorations    id, family_id, planet_id, is_first, cost, created_at
specimens       id, family_id, species_id, variant_id, exploration_id, displayed
weekly_recaps
```

日記・写真はプロトタイプの範囲外（D-046）。救済の状態は E-021 で決める。

## RPC

- `stamp(routine_id, member_id, date, client_id)` / `unstamp(stamp_id)`
- `set_destination(planet_id)` / `explore(planet_id, client_id)`
- `accept_invite(code)` / `get_today(family_id)`

## リポジトリ構成

```
ios/            XcodeGen project.yml、App、Packages/StampCore
supabase/       config.toml、migrations、seed、tests（pgTAP）、functions
assets/         source/ は採用した生成物と sidecar、export/ は取り込み用 PNG、tools/ は生成・検査ツール（Deno）
scripts/        verify / release / ai / guard
harness/        orca-review の観点（lenses）・テンプレート・監査チェックリスト
（loop ブランチ）  バックログ・エピック・承認記録・機能リスト・監査（docs/org.md）
docs/           仕様・構成・組織
```
