# E-069-ios 見た目と音の残り

Role: メンバー（PMO 直属。E-062-ios の担当が続けて行う）
元: origin/epic/E-064-ios 9c2a1ae（main に入ったら main を merge）。決定: D-549。
1. 超レアの金の雨が見えるようにする（明るい水面でも見分けられる色・大きさ・数。見本は scratchpad の fx/effects.html。音との秒数は変えない）
2. 明るい海の背景で、時刻など端末の上の表示を読めるようにする（探検中のホーム・到着・洞くつ・発見・アクアリウム）
3. アクアリウムで、生き物が画面の外に切れない。重なりすぎない
4. SoundPlayer.activateSession を、画面の処理を止めない形にする。ファイルを開けない失敗を記録に書く
5. 大きい文字で、見出しが惑星に重なっても読める
6. 一番小さい iPhone でも、やることが 2 行以上見える
7. アプリのアイコン: 今ある絵（宇宙の背景・アクアリス星・ハミー）を重ねて 1024 の 1 枚を作り、AppIcon に入れる。新しい絵を作らない。有料の生成は使わない。作り方の道具は ios/tools/ に置く
Ownership: ios/StampCruise/（生成物を除く）、ios/tools/。サーバー・テスト・StampCore のロジックは触らない。
テストを書かない・回さない。止められたら別の方法を試さず ask。業務の判断を端末に足さない（D-441）。
受入条件: make gen のあと make check A="app" が PASS。直した 1・2・3・5・6・7 を写真 1 枚以上で見せる。4 は、記録に警告が出なくなったことを確かめる。道具は D-547 のとおり。
完了: 新しいブランチでコミットし（本文に E-069-ios、末尾に Co-Authored-By: 実際のモデル名 <noreply@anthropic.com>）、`git push origin HEAD:refs/heads/epic/E-069-ios`（force なし、PR なし）。worker_done に SHA・make check の末尾・写真の場所・未確認。
