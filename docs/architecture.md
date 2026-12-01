# アーキテクチャ

## 全体

```
[iPhone (iOS 26+)]
 ├ App: SwiftUI + RealityKit（Liquid Glass）
 │   ├ StampCore（Swift Package: ドメインロジック・API クライアント境界。simulator 不要で swift test）
 │   ├ SwiftData（端末キャッシュ / 未送信押印キュー）
 │   └ 3D素材: USDZ（MVP 分は同梱）
 ├ Widget: WidgetKit + App Intents（今日の予定表示 / 押印）
 └ Push: APNs
        │ supabase-swift（HTTPS / WebSocket）
        ▼
[Supabase 東京 ap-northeast-1]
 ├ Auth: Sign in with Apple
 ├ Postgres + RLS（family_id 単位で分離）
 │   └ RPC: 押印・取消・航行・探索・抽選（トランザクション内で確定）
 ├ Realtime: stamps / family_state / voyages / explorations / diaries
 ├ Storage: diary-photos（非公開 + 署名付きURL）、assets（公開・後日）
 ├ Edge Functions (TypeScript/Deno): send-push / morning-digest / weekly-recap
 └ pg_cron: 朝通知 07:00 JST、月曜リキャップ 04:00 JST
[配布] TestFlight（外部テスト・リンク招待）
[CI] GitHub Actions（public リポ）
[バックアップ] GitHub Actions 日次 db dump（Free プランの間）
```

## 不変条件（レビューで [must]）

- ゲームのルール（エネルギー・抽選・救済・解放）はサーバー RPC でのみ確定する。クライアントは表示と楽観更新のみ
- 全 RPC は `family_state` を `FOR UPDATE` でロックしてから処理し、`client_id` で冪等にする
- `security definer` 関数は先頭で `is_family_member(family_id)` を確認する
- ゲーム系テーブル（stamps, energy_ledger, voyages, explorations, specimens, pity_counters, daily_bonuses）はクライアントから直接 INSERT/UPDATE/DELETE できない（RLS で拒否）
- エネルギー残高は `energy_ledger` の合計と `family_state.energy_balance` が常に一致する
- 秘密情報（service_role key、APNs .p8、API キー）はリポジトリ・クライアントに置かない。public リポジトリである

## テーブル（MVP）

```
families        id, name, timezone, day_start_hour, created_at
members         id, family_id, user_id(null=子ども), display_name, icon, role(adult/child)
invites         id, family_id, code, expires_at, used_by
device_tokens   id, user_id, apns_token, updated_at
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
pity_counters   family_id, planet_id, misses
diaries / diary_photos / weekly_recaps
```

## RPC

- `stamp(routine_id, member_id, date, client_id)` / `unstamp(stamp_id)`
- `set_destination(planet_id)` / `explore(planet_id, client_id)`
- `accept_invite(code)` / `get_today(family_id)`

## リポジトリ構成

```
ios/            XcodeGen project.yml、App、Widget、Packages/StampCore
supabase/       config.toml、migrations、seed、tests（pgTAP）、functions
assets/         生成素材（source/ は生成物、export/ は USDZ）
scripts/        verify / release / ai / guard
harness/        orca-review の観点（lenses）・テンプレート・監査チェックリスト
（loop ブランチ）  バックログ・エピック・承認記録・機能リスト・監査（docs/org.md）
docs/           仕様・構成・組織
```
