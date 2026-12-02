# 人の確認待ち

ループが機械的に検証できないもの。PMO はここに積み、完了報告では「未確認」と明記する。user が確認したら結果を書いて閉じる。

確認が必要な種類:

- 実機の手応え（振動・効果音・押印演出のテンポ）
- 実機の発熱・電池・フレームレート（iPhone 13 / 14）
- 素材の好み（ハミー・生物・背景の見た目）
- Sign in with Apple の実ログイン
- 本物のプッシュ通知（APNs production）の受信
- TestFlight で家族端末にインストールできること（契約後）
- 実機への入れ直し（D-019。無料の Apple ID の署名は 7 日で切れる。Mac につないで `make install-devices`）
- 文言・トーン

## 待ち一覧

- G-005 (2026-12-02, E-030-trial) | 見た目の好み | お試し 2 枚（実 API 生成）の見た目。(a) creature（ミズクラゲ、透過）を群青の背景に重ねて、発光の外周が硬く見えないか・淡い青白が埋もれないか (b) background は雛形のせいでラウンジ室内・水槽・生き物まで入った（宇宙だけにはなっていない）。この絵をラウンジ場面に回すか、E-031 の雛形修正後に作り直すか (c) background を原寸で見て、遠景に文字のようなものが紛れていないか。規則・雛形の修正は PMO が D-065 で E-031 に入れる。急がない — 証拠: evidence/E-030-trial/（report.md、trial-jellyfish.png、creature-checker.png、trial-space.png）

## 解消済み

- G-001 (2026-12-01, E-000 の QA 前に必要) | user の手作業 | user 個人の hook（~/.claude/hooks の curl 送信確認）が、worker のローカル Supabase（http://127.0.0.1:54321）への curl を確認待ちにして止める。E-000 受入条件 6（確認メールなしの signup）と以後の Auth・RPC の確認で毎回止まる。推奨: ~/.claude/hooks/allowlist.txt に 127.0.0.1:54321 宛ての curl だけを許すパターンを足す（user の設定なので PMO は触らない）。それまで E-000 Backend PM の curl 確認は deny して未実施扱い
  - 解消 2026-12-01（user）: 原因は URL が変数（curl "$API_URL/auth/v1/signup"）で既存の localhost 許可パターンに一致しなかったこと。user が ~/.claude/hooks/allowlist.txt に 2 パターン追加: (1) 同じ行で `supabase status -o env` から API_URL を読み curl "$API_URL/..." する形、(2) `API_URL=` / `SUPABASE_URL=` が localhost・127.0.0.1 の定義行。元のコマンドは guard で allow を確認、外部ホスト宛ては従来どおり確認対象。E-000 AC6 の signup curl 確認は実施可能（QA で実施）
- G-002 (2026-12-01) | user の操作（支払い） | Codex（OpenAI）のワークスペースのクレジット切れ。補充するまでメンバーは Claude で代替（D-051 (PMO)）。補充したら PMO に知らせる
- G-003 (2026-12-01, E-001) | 見た目の好み | サンプル画面の雰囲気が design-mood・スライドと離れている（平坦な紺・シアンのガラスが弱い・ゴールド/ホログラムなし）。実機での Liquid Glass の見え方も未確認。本番画面は E-002-ios 以降で作るので、E-002-ios 出荷後のスクリーンショットでまとめて確認してよい — 証拠: evidence/E-001/screenshots/
- G-004 (2026-12-02, E-005) | user の手作業 | 実機への配布の準備と確認: (a) Xcode に Apple ID でログインして Team ID を STAMPCRUISE_TEAM_ID か ios/signing.local に置く (b) 本人の iPhone 13 と奥さんの iPhone 14 をケーブルでつなぎ、信頼・デベロッパモードを ON (c) `ios/tools/install-devices`（H-018 のマージ後は `make install-devices`）で 2 台に入り、開発元を信頼して起動できる (d) 入れ直しで署名期限が延びるか。手順は evidence/E-005/qa-report.md。終わったら PMO が Team ID の git grep（F-0400）を確認する
- G-006 (2026-12-02, E-031) | 見た目の好み | ハミー 7 枚（タブレットを持って座る・ソファ・居眠り・水槽を眺める・うなずき・拍手・両手を上げる）。気になる点: 居眠りの目（閉じた弧）、うなずきが横向きのお辞儀に見えるか、両手を上げるの手の高さ、透過の縁、『水槽を眺める』が水槽を眺めているように見えるか、服の差（足首の帯が 3 本と 2 本、下腹の縫い目線）。素材のページ https://claude.ai/artifact/FLJTzGnKBbJZ2w2fcGkTsS で見られるようにする
- G-007 (2026-12-02, E-002-ios) | 見た目・実機 | ホーム: ガラスの見え方、書体、「早めに寝る」の余白、ストレッチの左右矢印が伝わるか。実機での前面復帰・日付またぎ・圏外・大きい文字。証拠: evidence/E-002-ios/screenshots/
- G-008 (2026-12-02, E-032) | 見た目・文言 | 生物 18 種・背景 5 枚・惑星 3 つと、種名・説明文。特に: サンゴルムの 3 種の質感、浮遊貝の目、シードラゴンの骨っぽさ、エイの構図、クダクラゲの細さ、ラウンジの暗さと窓の外の惑星、小さい表示での惑星の見分け、名前の商標。追加（QA 3 回目）: ウミウシの大きな目と開いた口に見える所、ラウンジの水槽の底の暗い形、カニの不透明なコーラル色
- G-009 (2026-12-02, H-063・E-050) | user の手作業 | Keychain に 3 件を登録: stamp-cruise-adult1（パパ）、stamp-cruise-adult2（ママ）、stamp-cruise-supabase-publishable（公開用キー）。まだ不要。アカウントを作る E-050 のときに手順を知らせる
- G-010 (2026-12-02, E-033) | 音の選択 | 7 つの場面から 1 つずつ選ぶ。試聴ページ: https://claude.ai/artifact/8vJ3evRAT8tqEDN3fSyyCD （private） | 解決: user が PMO に任せた（D-532）。出来上がりを耳で確かめるのは未確認
- G-011 (2026-12-02, E-010-ios) | 実機・見た目 | 本番の家族と 2 アカウントを作った後の iPhone 2 台の確認（条件 12）、Liquid Glass、VoiceOver、起動時間、見た目の好み
- G-012 (2026-12-02, E-062-ios) | user の許可 | 光の粒の部品の commit と `git push origin HEAD:refs/heads/epic/E-062-ios` を、Claude Code の安全チェックが止めた（理由の表示は Destructive or Unwanted Actions）。E-062-ios の端末で user が許可するまで待つ。E-063-ios の粒の演出と E-064-ios が後ろで待つ | 解消 2026-12-02: user が許可（D-440）、56687ea を push 済み
