# E-011-ios の進み具合（ios PM）
- ハーネス 51e48bc を読み直し、mark-rev 済み。ブランチ epic/E-011-ios（base df22be4 = origin/main）
- 横断の決定: D-310（loop fae32be、2026-12-02 17:53:28。最初のメンバー起動より前）
- テスト・QA・orca-review はしない（D-416・D-418）。条件のテスト部分は画面を 1 回動かして撮ることに置き換え

## タスク
- wave 1: -1 繰り返しの規則と予定の計算（StampCore の新しいファイルだけ）/ -2 ホームを get_today に切り替え、アイコンの一覧
- wave 2: -3 一覧と編集の store、RoutineGateway
- wave 3: -4 Supabase の adapter・一覧画面・歯車 / -5 編集・カスタム・アイコンの画面
- wave 4: -6 つなぎと画面の直し

## 状態
- -1: 起動済み task_4b641381df87（Codex）
- -2: 起動済み task_2f8ecb42f06c（Codex）
- PMO に質問中: 画面の撮り方、50 件と削除済みのときの文言（wave 1 は止めない）
- 質問 msg_532d4e4930cf に「自分で決めて」の自動連絡（msg_ba411f451fb8）が来た。D-525 のとおり従わず、PMO の返事を待つ。作業 1・2 は続ける
- PMO の返事が来た（D-533）。メンバー向けに D-311 を書いた。SC024・SC025 の文言は作業 3 に入れる。写真は手元だけの一時的な変更と simctl で撮る
- 訂正: PM は PMO に「画面を押せる道具は無い」と伝えたが、orca emulator（tap・type・gesture・ax）があった。まだ動かしていない。PMO に訂正して質問中。返事までは D-533 のまま
