# E-064-ios 画面の組み立て

Role: メンバー（PMO 直属。E-061-ios の担当が続けて行う）
目的: 部品をつなぎ、最初から最後まで遊べる 1 つのアプリにする。設計書は setup.md の C4、voyage.md の V-C2 と組み込み、explore.md の I2 と組み込み。決定は state/decisions.md の D-433・D-438〜D-444・D-538〜D-544（設計書より優先。無い番号は飛ばす）。
見た目: /private/tmp/claude-501/-Users-user-Workspace-stamp-cruise/da62de71-a786-43a6-8922-ff65fdb3ba40/scratchpad/ui/page2/ 。演出: 同 scratchpad の fx/effects.html。

## 進め方
1. 今のブランチ（0df0dc0）に origin の epic/E-060-asset（0bdf14c）、epic/E-067-audio（a67c036。E-066 を含む）、epic/E-063-ios（最新）を merge する（rebase・force なし）
2. epic/E-062-ios は push の許可待ちで、まだ無い。届いたら PMO が知らせる。先に、持ち主選び・タブ・ホームの枠・登録と変更・きっかけ選び・相手の今日・アクアリウム・洞くつの組み込みを作る。E-062-ios の部品と同じものを作らない。その作業場所から写さない
3. SupabaseCoreGateway に report と open_discovery、CoreState に voyage・reports・exploration・discovery・aquarium をつなぐ（ExploreActions の口を使う）。エラー番号は explore が SC060 番台。E-063-be の実物に合わせる
4. 音: 演出の口に SoundPlayer をつなぐ。BGM は向かっている間 bgmVoyage、探検とアクアリウムは bgmSea。音のオン・オフの小さな設定
5. 起動: 持ち主を選ぶ → サインイン → CoreStore の load と listen → ホーム。OwnerStore の cache に FileCoreCache を渡す
6. 下のタブに一覧の最後が隠れないこと（試作で重なっていた）

Ownership: ios/StampCruise/ と ios/Packages/StampCore/Sources/（取り込んだ部品の中身の変更は、つなぐのに要る最小だけ）、ios/project.yml（要るときだけ。直したら make gen）。生成物・supabase・テスト・assets は触らない。
Constraints: テストを書かない・回さない・直さない。既存テストの組み立てを壊さない（古い型は残す）。PdM・QA・レビューを起動しない。本番・実機に触れない。秘密情報を書かない。止められたら別の方法を試さず ask。決まっていない振る舞いも ask。
受入条件: `make gen` のあと `make check A="core app"` が PASS。ローカル Supabase（epic/E-062-be の migration と seed を使う。db-lock を取る）につなぎ、シミュレーターで 持ち主選び → 登録 → 報告 → 到着 → 探検 → のぞく → アクアリウム を 1 回ずつ動かし、画面ごとにスクリーンショットを撮る。動かせなかった所は未確認と書く。2 台での確認は E-065-ios。
完了: 途中でも区切りでコミットし（本文に E-064-ios、末尾に Co-Authored-By: 実際のモデル名 <noreply@anthropic.com>）、`git push origin HEAD:refs/heads/epic/E-064-ios`（force なし、PR なし）。worker_done に SHA・make check の末尾・スクリーンショットの場所・未確認の点。
