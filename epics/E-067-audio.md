# E-067-audio 演出に合わせた新しい音に入れ替える

Role: メンバー（PMO 直属）
元の音（読むだけ）: /private/tmp/claude-501/-Users-user-Workspace-stamp-cruise/da62de71-a786-43a6-8922-ff65fdb3ba40/scratchpad/chosen2/（作り方は make.py と fx.py。fx.py は make.py の中の関数を読み込む）

| 元 | アプリの名前 | 鳴らし始め |
|---|---|---|
| f1.wav | reportDone（置き換え） | 星が灯る瞬間 |
| f2.wav | reportNotDone（置き換え） | 月が灯る瞬間 |
| f3.wav | allReported（新規） | 最後の報告の印が灯る瞬間 |
| f4.wav | arrive（置き換え） | 最後の報告の印が灯る瞬間 |
| f5.wav | foundCommon（置き換え） | 光へ近づき始める瞬間 |
| f6.wav | foundRare（置き換え） | 同上 |
| f7.wav | foundUltra（置き換え） | 同上 |

## やること
1. 今のブランチ（E-066-audio 25bd991）の続きで、上の 7 つを入れ替え・追加する。形式と大きさのそろえ方は前と同じ。長さ・頭の無音・音の感じは変えない（秒数が演出と合っているので、頭を詰めない）
2. SoundPlayer に allReported と、演出を飛ばしたときに短くフェードして止める `stop(_:)` を足す。報告を続けて押したとき前の音を急に切らない（重ねて鳴らす。上限 3 つ）。arrive・allReported を鳴らす回は reportDone を重ねない、と使う側に分かるよう説明を書く
3. LICENSES.json と ios/tools/make-sounds.py を今の 10 + 1 個に合わせ、1 回で同じ WAV を作り直せることを確かめる

Ownership: ios/StampCruise/Audio/、ios/tools/make-sounds.py だけ。テストを書かない。新しい音を作らない。ガードに止められたら ask。
受入条件: `make gen` のあと `make check A="app"` が PASS。効果音 9・BGM 2 の 11 個がアプリに入ったことを確かめる。耳での確認は未確認と書く。
完了: コミット（本文に E-067-audio、末尾に Co-Authored-By: 実際のモデル名 <noreply@anthropic.com>）、`git push origin HEAD:refs/heads/epic/E-067-audio`（force なし、PR なし）。epic/E-066-audio は出荷中なので push しない。worker_done に SHA・make check の末尾・未確認の点。
