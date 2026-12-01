# 決定記録

決定は追記のみ。覆すときは新しい番号で「D-xxx を置き換える」と書く。`by` は決めた主体: user（仕様・体験・予算・強制層の変更）/ PMO（技術判断）/ PdM provisional（小さく可逆な仕様の穴。user はいつでも覆せる）/ <role> PM（そのエピック内の横断的な実装判断）。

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
- D-011 (user, 2026-12-01): PdM 役を置く。小さく可逆な仕様の穴は PdM が provisional で仮決定し、体験・原則・データの不可逆性に関わるものは推奨案つきで user に質問する
- D-012 (user, 2026-12-01): 監査役を置く。Orca automation で毎日 23:00 JST にセッション履歴を評価する
- D-013 (PMO, 2026-12-01): ハーネスレビュー round 1 の指摘を受け、承認の実体を GitHub commit status `pmo/approval` に、ループの状態を `loop` ブランチに移し、main をルールセット（PR・CI・承認・strict）で保護。Release PM を廃止して `scripts/release/ship.sh` にした
- D-014 (PMO, 2026-12-01): ハーネス初版はブートストラップとして main に直接コミットした（ルールセット適用前）。以後のハーネス変更は PR と承認を経る
- D-015 (user, 2026-12-01): プロトタイプ（根幹の遊びの検証）は 2D で作る。生物・ハミー・背景・水槽はすべて画像（AI 生成）。3D（RealityKit・Blender・3D 生成 API）は使わない。3D 化は遊びが固まってから別途判断する
- D-016 (user, 2026-12-01): Q-008 は A。エージェント間の権限分離は今のまま（ガード＋ルールセット＋監査で誤操作を止め、意図的な回避は監査で検出）
- D-017 (user, 2026-12-01): 画像生成は OpenAI API（個人アカウント・プリペイドのクレジット・自動チャージなし）。残高が上限になるので、ハーネスの予算ガード（config/ai-budget.json）は実質無制限。利用額は台帳に記録する。後払いのサービスを足すときは予算を決め直す
- D-018 (user, 2026-12-01): アプリの表示名は「スタンプクルーズ」、Bundle ID は `io.github.fumiyanokesinn.stampcruise`（本人が Claude に委任し、Claude が決定。GitHub ユーザー名は公開済みのため個人情報を新たに出さない）
- D-019 (user, 2026-12-01): プロトタイプの間は Apple Developer Program に入らない。配布は無料の Apple ID（Xcode の Personal Team）で、本人の iPhone 13 と奥さんの iPhone 14 を Mac につないで入れる（7 日ごとに入れ直し。初回はケーブル、以後は同じ Wi-Fi で無線も可）。これに伴い、プロトタイプではログインを Supabase のメールのリンク（マジックリンク）にし、Sign in with Apple・プッシュ通知・ウィジェットは作らない。家族に毎日使ってもらう段階で契約を判断する（D-002 の TestFlight はその時点に延期）
- D-020 (PMO, 2026-12-01): D-019 の補足。Supabase の無料のメール送信は宛先（組織のメンバーのみ）と回数（1 時間に数通）の制限があり、奥さんのアドレスに届かない可能性が高い。プロトタイプのログインはメールのリンクではなく、メールアドレス＋パスワードで確認メールを送らない形（Auth の confirm email をオフ）にする。メール送信サービスと独自ドメインの契約は不要
- D-021 (user, 2026-12-01): H-000 0cb9139b を適用する（PR #1。ハーネスのレビュー run 20261201-183621 の指摘対応、評価役・ハーネス PMO・更新の全セッション反映）。最後の再確認（failure-15.1/15.2 の対応）は本人の指示で省略してマージ
- D-022 (user, 2026-12-01): 定期実行（監査・評価・改善役）のため、電源アダプタ接続中は Mac をスリープさせない。~/Library/LaunchAgents/com.stampcruise.caffeinate.plist（caffeinate -s をログイン時に常駐）。バッテリー駆動中と、外部ディスプレイなしで蓋を閉じたときは従来どおりスリープする（その間の定期実行は止まる）
